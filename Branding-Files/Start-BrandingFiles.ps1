#Requires -Version 5.1
<#
.SYNOPSIS
    Deploys branding images (wallpaper, lock screen) to Microsoft Intune as Win32 apps.

.DESCRIPTION
    Started from an interactive console it opens a menu: choose the wallpaper and the lock
    screen JPG, deploy them to Intune, check what the tenant holds.

    Each image is its own app: Branding-Wallpaper copies Wallpaper.jpg, Branding-Lockscreen
    copies Lockscreen.jpg, both to %ProgramData%\Branding, where users can read but not
    change them. The detection script of an app carries the SHA256 of its image, written
    by this toolkit - a device with another image counts as not installed and gets the
    new one. The apps are tagged in their notes, so the next run updates them in place
    and assignments stay.

    Needs no IntuneWinAppUtil.exe. Runs on Windows PowerShell 5.1 and PowerShell 7
    (Windows, Linux, macOS). Requires the Microsoft.Graph.Authentication module.

.PARAMETER WallpaperPath
    No menu. JPG to deploy as Wallpaper.jpg (app Branding-Wallpaper).

.PARAMETER LockscreenPath
    No menu. JPG to deploy as Lockscreen.jpg (app Branding-Lockscreen).

.PARAMETER AssignAllDevices
    With -WallpaperPath / -LockscreenPath: also assigns each deployed app as required to
    All devices. Replaces the assignments the app has.

.PARAMETER TenantId
    Tenant to sign in to. Without it the account decides.

.PARAMETER UseDeviceCode
    Sign in with a device code instead of the browser (hosts without a browser, SSH).

.EXAMPLE
    ./Start-BrandingFiles.ps1
.EXAMPLE
    ./Start-BrandingFiles.ps1 -WallpaperPath C:\Images\Wallpaper.jpg -LockscreenPath C:\Images\Lock.jpg
.EXAMPLE
    ./Start-BrandingFiles.ps1 -WallpaperPath C:\Images\Wallpaper.jpg -AssignAllDevices
#>
[CmdletBinding()]
param (
    [string]$WallpaperPath = "",
    [string]$LockscreenPath = "",
    [switch]$AssignAllDevices,
    [string]$TenantId = "",
    [switch]$UseDeviceCode
)

$ErrorActionPreference = "Stop"

$modulesDirectory = Join-Path $PSScriptRoot "pwsh"
foreach ($moduleName in @("Logging", "IntuneWinPackage", "IntuneGraph", "BrandingDeploy", "ConsoleUi")) {
    Import-Module (Join-Path $modulesDirectory "$moduleName.psm1") -Force
}

$scriptName         = "Start-BrandingFiles"
$menuToolkit        = "Intune-Branding-Files"
$templatesDirectory = Join-Path $PSScriptRoot "templates"
$iconPath           = Join-Path $PSScriptRoot "icon.png"
# Where the admin keeps the JPGs: the file picker opens here.
$imagesDirectory    = Join-Path $PSScriptRoot "images"
$packageDirectory   = Join-Path $PSScriptRoot "build"
$logFileDirectory   = Join-Path $PSScriptRoot "logs"
$logFileRetention   = 7
$logFileNamePattern = '^\d{8}\.log$'
$fallbackPublisher  = "IT"
$hashPreviewLength  = 12

# Menu id -> file name on the device. The names are fixed: Set-PersonalizationDefaults and
# lock screen policies point at them.
$imageTargetNames = [ordered]@{
    wallpaper  = "Wallpaper.jpg"
    lockscreen = "Lockscreen.jpg"
}

Initialize-Log -LogFileDirectory $logFileDirectory -LogFileName "$(Get-Date -Format 'yyyyMMdd').log"
Write-Log "==================== Start ====================" -Tag "Start"
Write-Log "$([Environment]::MachineName) | $([Environment]::UserName) | $scriptName" -Tag "Info"
Write-Log "PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition))" -Tag "Debug"

# ---------------------------[ Log Retention ]---------------------------

function Remove-ExpiredLogFile {
    # File names start with yyyyMMdd, so sorting by name is sorting by date.
    $expiredLogFiles = Get-ChildItem -Path $logFileDirectory -Filter "*.log" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $logFileNamePattern } |
        Sort-Object Name -Descending |
        Select-Object -Skip $logFileRetention

    foreach ($expiredLogFile in $expiredLogFiles) {
        try {
            Remove-Item -LiteralPath $expiredLogFile.FullName -Force -ErrorAction Stop
            Write-Log "Log removed: $($expiredLogFile.Name) (keeping $logFileRetention)" -Tag "Debug"
        }
        catch {
            Write-Log "Log not removed: $($expiredLogFile.Name) - $($_.Exception.Message)" -Tag "Warn"
        }
    }
}

Remove-ExpiredLogFile

if (-not (Test-Path -LiteralPath $imagesDirectory)) {
    New-Item -ItemType Directory -Path $imagesDirectory -Force | Out-Null
}

# ---------------------------[ Session state ]---------------------------

# Menu id (wallpaper / lockscreen) -> chosen image; survives across menu actions.
$script:images     = @{}
$script:tenantText = $null
# Menu id -> state of that image's app in the tenant, once read.
$script:appStates  = @{}

function Get-TenantText {
    # "Name (id)" of the signed-in tenant, read once. A Graph session outlives the script
    # in the same PowerShell process, so this cannot hang on the sign-in of this run.
    $connection = Get-IntuneConnection
    if ($null -eq $connection) { return "not signed in" }
    if (-not $script:tenantText) {
        $script:tenantText = $connection.TenantId
        $tenantName = Get-IntuneTenantName
        if ($tenantName) { $script:tenantText = "$tenantName ($($connection.TenantId))" }
    }
    return $script:tenantText
}

function Connect-IntuneSession {
    # Signs in once per run, on first need. Returns $true when a Graph session exists.
    if ($null -ne (Get-IntuneConnection)) { return $true }
    try {
        Write-Log "Signing in to Microsoft Graph..." -Tag "Run"
        $connection = Connect-IntuneGraph -TenantId $TenantId -UseDeviceCode:$UseDeviceCode
        Write-Log "Signed in: $($connection.Account) | tenant $(Get-TenantText)" -Tag "Ok"
        return $true
    }
    catch {
        Write-Log "Sign-in failed: $($_.Exception.Message)" -Tag "Error"
        return $false
    }
}

# ---------------------------[ Images ]---------------------------

function Get-ImageText {
    # "Wallpaper.png  2.4 MB  SHA256 0A06A3A81852..." or "not selected".
    param([Parameter(Mandatory)][string]$ImageId)

    if (-not $script:images.ContainsKey($ImageId)) { return "not selected" }
    $image    = $script:images[$ImageId]
    $sizeText = "{0:N1} MB" -f ($image.SizeBytes / 1MB)
    return "$(Split-Path -Leaf $image.Path)  $sizeText  SHA256 $($image.Sha256.Substring(0, $hashPreviewLength))..."
}

function Set-BrandingImage {
    # Validates the JPG and keeps it for the deployment. Returns a note for the menu status.
    param([Parameter(Mandatory)][string]$ImageId, [Parameter(Mandatory)][string]$Path)

    $targetName = $imageTargetNames[$ImageId]
    try {
        $script:images[$ImageId] = New-BrandingImage -TargetName $targetName -Path $Path
        Write-Log "$targetName <- $($script:images[$ImageId].Path) | SHA256 $($script:images[$ImageId].Sha256)" -Tag "Ok"
        return "$targetName selected"
    }
    catch {
        Write-Log "${targetName}: $($_.Exception.Message)" -Tag "Error"
        return "$targetName not selected - $($_.Exception.Message)"
    }
}

function Read-ImagePath {
    # The Windows file picker where there is one, a typed path everywhere else; both start
    # in the images folder. Returns $null when the user cancels.
    param([Parameter(Mandatory)][string]$TargetName)

    if ($env:OS -eq "Windows_NT") {
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
            $dialog = New-Object System.Windows.Forms.OpenFileDialog
            $dialog.Title  = "Choose the image for $TargetName"
            $dialog.Filter = "JPG image (*.jpg;*.jpeg)|*.jpg;*.jpeg"
            $dialog.InitialDirectory = $imagesDirectory
            # A topmost owner: without one the picker opens behind the console window.
            $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }
            try {
                if ($dialog.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.FileName }
                return $null
            }
            finally {
                $owner.Dispose()
                $dialog.Dispose()
            }
        }
        catch {
            Write-Log "File picker unavailable ($($_.Exception.Message)) - type the path instead." -Tag "Warn"
        }
    }

    $typedPath = Read-BladeText -Prompt "JPG for $TargetName - file name in the images folder, or a full path (Esc = cancel)"
    if ([string]::IsNullOrWhiteSpace($typedPath)) { return $null }
    $typedPath = $typedPath.Trim().Trim('"').Trim("'")
    if ([System.IO.Path]::IsPathRooted($typedPath)) { return $typedPath }
    return (Join-Path $imagesDirectory $typedPath)
}

function Edit-BrandingImage {
    # Choose, replace or remove one image. Returns a note for the menu status.
    param([Parameter(Mandatory)][string]$ImageId)

    $targetName = $imageTargetNames[$ImageId]
    if ($script:images.ContainsKey($ImageId)) {
        $items = @(
            [PSCustomObject]@{ Id = "choose"; Label = "Choose another file" },
            [PSCustomObject]@{ Id = "remove"; Label = "Remove from the package" }
        )
        $choice = Show-Menu -Toolkit $menuToolkit -Title $targetName -Items $items -StatusLines (Get-MenuStatus) -Heading $targetName -HeadingHint (Get-ImageText -ImageId $ImageId) -AllowBack
        if ($choice -eq "remove") {
            $script:images.Remove($ImageId)
            return "$targetName removed from the package"
        }
        if ($choice -ne "choose") { return "" }
    }

    $path = Read-ImagePath -TargetName $targetName
    if (-not $path) { return "" }
    return Set-BrandingImage -ImageId $ImageId -Path $path
}

# ---------------------------[ Intune ]---------------------------

function Get-AppStateText {
    # What the tenant holds for one image, compared with the chosen file.
    param($App, [Parameter(Mandatory)][string]$ImageId)

    if ($null -eq $App) { return "not in Intune" }
    if ($App.IsUnfinished) { return "in Intune without content (unfinished upload)" }
    if (-not $script:images.ContainsKey($ImageId)) { return "in Intune" }

    $templateHash = Get-TemplateHash -TemplatesDirectory $templatesDirectory
    if (Test-BrandingAppCurrent -App $App -Images @($script:images[$ImageId]) -TemplateHash $templateHash) { return "in Intune, same as selected" }
    return "in Intune, differs from selected"
}

function Get-AppSummaryText {
    # "Wallpaper: in Intune, same as selected | Lockscreen: not in Intune", or "not read".
    if ($script:appStates.Count -eq 0) { return "not read" }
    $parts = foreach ($imageId in $imageTargetNames.Keys) {
        if ($script:appStates.ContainsKey($imageId)) { "$([System.IO.Path]::GetFileNameWithoutExtension($imageTargetNames[$imageId])): $($script:appStates[$imageId])" }
    }
    return ($parts -join " | ")
}

function Update-AppState {
    # Reads the app of one image from the tenant and keeps its state for the menu.
    param([Parameter(Mandatory)][string]$ImageId)

    $app = Get-BrandingApp -TargetName $imageTargetNames[$ImageId]
    $script:appStates[$ImageId] = Get-AppStateText -App $app -ImageId $ImageId
    return $app
}

function Invoke-AppCheck {
    # Read-only. Returns a note for the menu status.
    if (-not (Connect-IntuneSession)) { return "sign-in failed - see log" }
    try {
        foreach ($imageId in $imageTargetNames.Keys) {
            $appName = Get-BrandingAppName -TargetName $imageTargetNames[$imageId]
            $app     = Update-AppState -ImageId $imageId
            if ($null -ne $app) {
                Write-Log "${appName}: id $($app.Id) | templates $($app.TemplateHash) | SHA256 $($app.Images[0].Sha256)" -Tag "Get"
            }
            Write-Log "${appName}: $($script:appStates[$imageId])" -Tag "Info"
        }
        return "tenant checked"
    }
    catch {
        Write-Log "Check failed: $($_.Exception.Message)" -Tag "Error"
        return "check failed - see log"
    }
}

function Publish-SelectedImage {
    # One app per chosen image: builds its package and creates or updates the app.
    # Returns the publish results (Id, Name, IsNew) of the apps that made it; failures are logged.
    if ($script:images.Count -eq 0) {
        Write-Log "Nothing to deploy: choose a wallpaper or a lock screen image first." -Tag "Error"
        return
    }
    if (-not (Connect-IntuneSession)) { return }

    $publisher = Get-IntuneTenantName
    if (-not $publisher) { $publisher = $fallbackPublisher }

    foreach ($imageId in @($imageTargetNames.Keys | Where-Object { $script:images.ContainsKey($_) })) {
        Write-Host ""
        try {
            Publish-BrandingApp -Image $script:images[$imageId] -TemplatesDirectory $templatesDirectory -PackageDirectory $packageDirectory -Publisher $publisher -IconPath $iconPath
            [void](Update-AppState -ImageId $imageId)
        }
        catch {
            Write-Log "$(Get-BrandingAppName -TargetName $imageTargetNames[$imageId]): deployment failed - $($_.Exception.Message)" -Tag "Error"
        }
    }
}

function Set-RequiredForAllDevices {
    # Returns how many of the apps were assigned.
    param([Parameter(Mandatory)][object[]]$Apps)

    $assignedCount = 0
    foreach ($app in $Apps) {
        try {
            Set-AllDevicesAssignment -AppId $app.Id -AppName $app.Name
            $assignedCount++
        }
        catch {
            Write-Log "$($app.Name): assignment failed - $($_.Exception.Message)" -Tag "Error"
        }
    }
    return $assignedCount
}

function Invoke-MenuDeployment {
    # Deploys, then asks whether every device gets the apps. Returns a note for the menu status.
    $selectedCount = $script:images.Count
    $results       = @(Publish-SelectedImage)
    Wait-MenuReturn
    if ($results.Count -eq 0) { return "not deployed - see log" }

    $appNames     = (@($results | ForEach-Object { $_.Name }) -join ", ")
    $deployedText = "$($results.Count) of $selectedCount app(s) deployed"
    $items = @(
        [PSCustomObject]@{ Id = "all-devices"; Label = "Yes - required for All devices" },
        [PSCustomObject]@{ Id = "keep"; Label = "No - leave the assignments as they are" }
    )
    $choice = Show-Menu -Toolkit $menuToolkit -Title "Assign" -Items $items -StatusLines (Get-MenuStatus) `
        -Heading "Apply $appNames to all devices?" -HeadingHint "Yes replaces every assignment of these apps with: required, All devices."
    if ($choice -ne "all-devices") { return "$deployedText, assignments unchanged" }

    $assignedCount = Set-RequiredForAllDevices -Apps $results
    Wait-MenuReturn
    return "$deployedText, $assignedCount required for All devices"
}

function Invoke-SignIn {
    # Returns a note for the menu status.
    if (Connect-IntuneSession) { return "signed in" }
    return "sign-in failed - see log"
}

function Invoke-SignOut {
    # Ends the Graph session. Returns a note for the menu status.
    $connection = Get-IntuneConnection
    Disconnect-IntuneGraph
    # What was read belongs to the tenant just left.
    $script:tenantText = $null
    $script:appStates  = @{}
    Write-Log "Signed out: $($connection.Account)" -Tag "Ok"
    return "signed out"
}

# ---------------------------[ Menu ]---------------------------

function Get-MenuStatus {
    param([string]$Note)

    $intuneText = "not signed in"
    $connection = Get-IntuneConnection
    if ($null -ne $connection) { $intuneText = "$($connection.Account)" }

    $status = [ordered]@{
        desktop = Get-ImageText -ImageId "wallpaper"
        lock    = Get-ImageText -ImageId "lockscreen"
        intune  = $intuneText
        tenant  = Get-TenantText
        apps    = Get-AppSummaryText
    }
    if ($Note) { $status["note"] = $Note }
    return $status
}

function Wait-MenuReturn {
    # Keeps the log lines of an action on screen until the user is done reading them.
    Write-Host ""
    [void](Read-BladeText -Prompt "Enter = back to the menu")
}

function New-MenuSection {
    # A heading row for Show-Menu (empty Label = blank line); never selectable.
    param([AllowEmptyString()][string]$Label)
    return [PSCustomObject]@{ Id = ""; Label = $Label; Separator = $true }
}

function Start-MainMenu {
    # Menu loop; returns when the user leaves.
    $note = ""
    while ($true) {
        $menuItems = @(
            (New-MenuSection -Label "Images"),
            [PSCustomObject]@{ Id = "image:wallpaper"; Label = "Wallpaper    (app Branding-Wallpaper)"; Detail = (Get-ImageText -ImageId "wallpaper") },
            [PSCustomObject]@{ Id = "image:lockscreen"; Label = "Lock screen  (app Branding-Lockscreen)"; Detail = (Get-ImageText -ImageId "lockscreen") },
            (New-MenuSection -Label ""),
            (New-MenuSection -Label "Intune")
        )
        if ($script:images.Count -gt 0) {
            $menuItems += [PSCustomObject]@{ Id = "deploy"; Label = "Deploy to Intune - one app per image, create or update ($($script:images.Count))" }
        }
        $menuItems += [PSCustomObject]@{ Id = "check"; Label = "Check the apps in Intune (read-only)" }
        $menuItems += New-MenuSection -Label ""
        $menuItems += New-MenuSection -Label "Tenant"
        if ($null -eq (Get-IntuneConnection)) { $menuItems += [PSCustomObject]@{ Id = "sign-in"; Label = "Sign in" } }
        else { $menuItems += [PSCustomObject]@{ Id = "sign-out"; Label = "Sign out" } }
        $menuItems += New-MenuSection -Label ""
        $menuItems += [PSCustomObject]@{ Id = "exit"; Label = "Exit" }

        $choice = Show-Menu -Toolkit $menuToolkit -Title "Main" -Items $menuItems -StatusLines (Get-MenuStatus -Note $note) -Heading "What do you want to do?"
        switch ($choice) {
            { $_ -like "image:*" } { $note = Edit-BrandingImage -ImageId $choice.Substring("image:".Length) }
            "deploy"               { $note = Invoke-MenuDeployment }
            "check"                { $note = Invoke-AppCheck; Wait-MenuReturn }
            "sign-in"              { $note = Invoke-SignIn; Wait-MenuReturn }
            "sign-out"             { $note = Invoke-SignOut; Wait-MenuReturn }
            default                { return }
        }
    }
}

# ---------------------------[ Main ]---------------------------

$parameterPaths = [ordered]@{
    wallpaper  = $WallpaperPath
    lockscreen = $LockscreenPath
}
$isUnattended = ($WallpaperPath -ne "") -or ($LockscreenPath -ne "")

if (-not $isUnattended) {
    if (-not (Test-InteractiveConsole)) {
        Write-Log "No interactive console and nothing to do: pass -WallpaperPath or -LockscreenPath." -Tag "Error"
        Complete-Script -ExitCode 1
    }
    Start-MainMenu
    Write-Log "Menu closed." -Tag "Info"
    Complete-Script -ExitCode 0
}

foreach ($imageId in $parameterPaths.Keys) {
    if ($parameterPaths[$imageId] -eq "") { continue }
    [void](Set-BrandingImage -ImageId $imageId -Path $parameterPaths[$imageId])
    if (-not $script:images.ContainsKey($imageId)) { Complete-Script -ExitCode 1 }
}

$results = @(Publish-SelectedImage)
if ($results.Count -lt $script:images.Count) { Complete-Script -ExitCode 1 }

if ($AssignAllDevices) {
    $assignedCount = Set-RequiredForAllDevices -Apps $results
    if ($assignedCount -lt $results.Count) { Complete-Script -ExitCode 1 }
}

Complete-Script -ExitCode 0
