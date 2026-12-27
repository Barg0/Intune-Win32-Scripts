#Requires -Version 5.1

# Puts branding images into Intune, one Win32 app per image (Branding-Wallpaper,
# Branding-Lockscreen), and keeps them current.
#
#   Package     templates/install.ps1 + uninstall.ps1 and the image in a Branding folder;
#               install.ps1 copies that folder to %ProgramData%\Branding.
#   Detection   templates/detection.ps1 with file name = SHA256 of the image stamped in,
#               so a device with another image counts as not installed.
#   Tag         JSON in the app's notes: tool, templates (hash of the three templates) and
#               the image with its SHA256. It identifies the app this toolkit owns for
#               that image and tells whether it still matches the local file - then it is
#               updated in place, assignments stay.

Import-Module (Join-Path $PSScriptRoot 'IntuneGraph.psm1')
Import-Module (Join-Path $PSScriptRoot 'IntuneWinPackage.psm1')

$toolName                   = "Intune-Branding-Files"
$appNamePrefix              = "Branding-"
$mobileAppsPath             = "deviceAppManagement/mobileApps"
$win32AppType               = "#microsoft.graph.win32LobApp"
$templateFileNames          = @("install.ps1", "uninstall.ps1", "detection.ps1")
$packageImageFolder         = "Branding"
$brandingFilesBlockPattern  = '(?s)\$brandingFiles = @\{.*?\r?\n\}'
$templateHashLength         = 8
$maxRunTimeMinutes          = 15
$minimumWindowsRelease      = "21H1"
$pollIntervalSeconds        = 3
$uploadStateTimeoutSeconds  = 300
$publishTimeoutSeconds      = 90
$contentVersionAttempts     = 10
$contentVersionDelaySeconds = 15
$blobUploadAttempts         = 6
$blobUploadDelaySeconds     = 5
$blobBlockSizeBytes         = 4MB

# 32-bit Intune agent: sysnative reaches the 64-bit PowerShell.
$systemShell = "%WINDIR%\sysnative\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass"

$allDevicesTarget = @{ "@odata.type" = "#microsoft.graph.allDevicesAssignmentTarget" }

# ---------------------------[ Images ]---------------------------

function Get-FileSha256 {
    param([Parameter(Mandatory)][string]$Path)

    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
}

function Test-JpegFile {
    # A JPG starts with FF D8 FF, whatever its extension says.
    param([Parameter(Mandatory)][string]$Path)

    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $signature = New-Object byte[] 3
        $readCount = $stream.Read($signature, 0, $signature.Length)
    }
    finally { $stream.Dispose() }

    return ($readCount -eq 3) -and ($signature[0] -eq 0xFF) -and ($signature[1] -eq 0xD8) -and ($signature[2] -eq 0xFF)
}

function New-BrandingImage {
    # One image of the package: $Path is the admin's file, $TargetName its name on the device.
    param([Parameter(Mandatory)][string]$TargetName, [Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "File not found: $Path" }
    $file = Get-Item -LiteralPath $Path
    if (-not (Test-JpegFile -Path $file.FullName)) { throw "Not a JPG image: $($file.FullName)" }

    return [PSCustomObject]@{
        TargetName = $TargetName
        Path       = $file.FullName
        SizeBytes  = [long]$file.Length
        Sha256     = Get-FileSha256 -Path $file.FullName
    }
}

function Get-BrandingAppName {
    # Wallpaper.jpg -> Branding-Wallpaper. The device scripts derive the same name for their log folder.
    param([Parameter(Mandatory)][string]$TargetName)

    return $appNamePrefix + [System.IO.Path]::GetFileNameWithoutExtension($TargetName)
}

function Get-ImageHashText {
    # "Lockscreen.jpg=<SHA256>;Wallpaper.jpg=<SHA256>": comparable, whatever the order.
    param([AllowEmptyCollection()][object[]]$Images = @())

    return (@($Images | Sort-Object TargetName | ForEach-Object { "$($_.TargetName)=$($_.Sha256)" }) -join ";")
}

# ---------------------------[ Templates, tag, detection ]---------------------------

function Get-TemplateHash {
    # Short hash over the three templates: changes when any of them changes.
    param([Parameter(Mandatory)][string]$TemplatesDirectory)

    $templateHashes = foreach ($templateFileName in $templateFileNames) {
        Get-FileSha256 -Path (Join-Path $TemplatesDirectory $templateFileName)
    }
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try { $hashBytes = $sha256.ComputeHash([System.Text.Encoding]::ASCII.GetBytes(($templateHashes -join ""))) }
    finally { $sha256.Dispose() }
    return (-join ($hashBytes | ForEach-Object { '{0:x2}' -f $_ })).Substring(0, $templateHashLength)
}

function New-AppTag {
    param([Parameter(Mandatory)][object[]]$Images, [Parameter(Mandatory)][string]$TemplateHash)

    $files = [ordered]@{}
    foreach ($image in ($Images | Sort-Object TargetName)) { $files[$image.TargetName] = $image.Sha256 }
    return ([ordered]@{ tool = $toolName; templates = $TemplateHash; files = $files } | ConvertTo-Json -Compress)
}

function ConvertFrom-AppTag {
    # The tag of an app's notes, or $null when the notes are not this toolkit's.
    param([AllowNull()][AllowEmptyString()][string]$Notes)

    if ([string]::IsNullOrWhiteSpace($Notes) -or -not $Notes.TrimStart().StartsWith("{")) { return $null }
    try { $tag = $Notes | ConvertFrom-Json } catch { return $null }
    if ($tag.tool -ne $toolName -or $null -eq $tag.files) { return $null }
    return $tag
}

function Get-DetectionScript {
    # templates/detection.ps1 with the images and their SHA256 stamped into $brandingFiles.
    param([Parameter(Mandatory)][string]$TemplatesDirectory, [Parameter(Mandatory)][object[]]$Images)

    $template = [System.IO.File]::ReadAllText((Join-Path $TemplatesDirectory "detection.ps1"))
    $blockCount = [regex]::Matches($template, $brandingFilesBlockPattern).Count
    if ($blockCount -ne 1) { throw "detection.ps1 must hold exactly one `$brandingFiles = @{ ... } block, found $blockCount." }

    $entryLines = foreach ($image in ($Images | Sort-Object TargetName)) { "    `"$($image.TargetName)`" = `"$($image.Sha256)`"" }
    $block = "`$brandingFiles = @{`r`n" + ($entryLines -join "`r`n") + "`r`n}"
    # A match evaluator, not a replacement string: nothing in the block is read as $1 or $&.
    return [regex]::Replace($template, $brandingFilesBlockPattern, { param($match) $block })
}

function Get-DetectionRule {
    param([Parameter(Mandatory)][string]$TemplatesDirectory, [Parameter(Mandatory)][object[]]$Images)

    $script = Get-DetectionScript -TemplatesDirectory $TemplatesDirectory -Images $Images
    # With BOM: Windows PowerShell 5.1 runs it on the device.
    $encoding = New-Object System.Text.UTF8Encoding($true)
    [byte[]]$scriptBytes = $encoding.GetPreamble() + $encoding.GetBytes($script)
    return @{
        "@odata.type"         = "#microsoft.graph.win32LobAppPowerShellScriptRule"
        ruleType              = "detection"
        scriptContent         = [Convert]::ToBase64String($scriptBytes)
        enforceSignatureCheck = $false
        runAs32Bit            = $false
    }
}

# ---------------------------[ Package ]---------------------------

function New-BrandingPackage {
    # Builds the .intunewin: the two scripts and every image under Branding/<TargetName>.
    param(
        [Parameter(Mandatory)][string]$TemplatesDirectory,
        [Parameter(Mandatory)][object[]]$Images,
        [Parameter(Mandatory)][string]$OutputPath
    )

    $sourceFiles = [ordered]@{
        "install.ps1"   = Join-Path $TemplatesDirectory "install.ps1"
        "uninstall.ps1" = Join-Path $TemplatesDirectory "uninstall.ps1"
    }
    foreach ($image in $Images) { $sourceFiles["$packageImageFolder/$($image.TargetName)"] = $image.Path }

    return New-IntuneWinPackage -SourceFiles $sourceFiles -SetupFile "install.ps1" -OutputPath $OutputPath
}

# ---------------------------[ App in the tenant ]---------------------------

function Get-BrandingApp {
    # The Win32 app in the tenant that carries this toolkit's tag for $TargetName, or $null.
    param([Parameter(Mandatory)][string]$TargetName)

    $filter = [uri]::EscapeDataString("isof('microsoft.graph.win32LobApp')")
    foreach ($app in (Get-IntuneGraphCollection -Path "$($mobileAppsPath)?`$filter=$filter")) {
        $tag = ConvertFrom-AppTag -Notes $app.notes
        if ($null -eq $tag) { continue }

        $images = @($tag.files.PSObject.Properties | ForEach-Object { [PSCustomObject]@{ TargetName = $_.Name; Sha256 = [string]$_.Value } })
        $isAppOfImage = ($images.Count -eq 1) -and ($images[0].TargetName -eq $TargetName)
        if (-not $isAppOfImage) { continue }

        return [PSCustomObject]@{
            Id           = $app.id
            DisplayName  = $app.displayName
            Images       = $images
            TemplateHash = [string]$tag.templates
            # No committed content: left behind by an upload that never finished.
            IsUnfinished = ([string]$app.publishingState -eq "notPublished")
        }
    }
    return $null
}

function Test-BrandingAppCurrent {
    # $true when the app in Intune holds exactly this image, built from these templates.
    param([Parameter(Mandatory)]$App, [Parameter(Mandatory)][object[]]$Images, [Parameter(Mandatory)][string]$TemplateHash)

    $hasSameImages    = (Get-ImageHashText -Images $App.Images) -eq (Get-ImageHashText -Images $Images)
    $hasSameTemplates = $App.TemplateHash -eq $TemplateHash
    return $hasSameImages -and $hasSameTemplates -and (-not $App.IsUnfinished)
}

function New-BrandingAppBody {
    param(
        [Parameter(Mandatory)]$Content,
        [Parameter(Mandatory)]$Image,
        [Parameter(Mandatory)][string]$TemplatesDirectory,
        [Parameter(Mandatory)][string]$Publisher
    )

    $images = @($Image)
    return @{
        "@odata.type"                  = $win32AppType
        displayName                    = Get-BrandingAppName -TargetName $Image.TargetName
        displayVersion                 = (Get-Date -Format "yyyy.MM.dd")
        description                    = "Company branding image %ProgramData%\Branding\$($Image.TargetName). Users can read the file, not change it."
        publisher                      = $Publisher
        developer                      = $Publisher
        owner                          = ""
        notes                          = New-AppTag -Images $images -TemplateHash (Get-TemplateHash -TemplatesDirectory $TemplatesDirectory)
        isFeatured                     = $false
        applicableArchitectures        = "none"
        allowedArchitectures           = "x86,x64,arm64"
        allowAvailableUninstall        = $true
        fileName                       = $Content.FileName
        setupFilePath                  = $Content.SetupFile
        installCommandLine             = "$systemShell -File .\install.ps1"
        uninstallCommandLine           = "$systemShell -File .\uninstall.ps1"
        installExperience              = @{
            deviceRestartBehavior = "suppress"
            runAsAccount          = "system"
            maxRunTimeInMinutes   = $maxRunTimeMinutes
        }
        returnCodes                    = @(
            @{ returnCode = 0; type = "success" },
            @{ returnCode = 1; type = "failed" }
        )
        rules                          = @(Get-DetectionRule -TemplatesDirectory $TemplatesDirectory -Images $images)
        msiInformation                 = $null
        minimumSupportedWindowsRelease = $minimumWindowsRelease
        runAs32Bit                     = $false
    }
}

# ---------------------------[ Content upload ]---------------------------

function Wait-UploadState {
    # Polls the content file until it leaves $PendingState; returns the file resource.
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string]$PendingState,
        [Parameter(Mandatory)][string]$SuccessState
    )

    $deadline = (Get-Date).AddSeconds($uploadStateTimeoutSeconds)
    while ($true) {
        $file = Invoke-IntuneGraphRequest -Path $FilePath
        if ($file.uploadState -eq $SuccessState) { return $file }
        if ($file.uploadState -ne $PendingState) { throw "Upload state '$($file.uploadState)', expected '$SuccessState'." }
        if ((Get-Date) -gt $deadline) { throw "Upload state still '$PendingState' after $uploadStateTimeoutSeconds seconds." }
        Start-Sleep -Seconds $pollIntervalSeconds
    }
}

function New-ContentVersion {
    # Intune answers 412 while an earlier revision of the app is still publishing.
    param([Parameter(Mandatory)][string]$VersionsPath)

    for ($attempt = 1; $attempt -le $contentVersionAttempts; $attempt++) {
        try {
            return (Invoke-IntuneGraphRequest -Method POST -Path $VersionsPath -Body @{}).id
        }
        catch {
            $isBusy = "$($_.Exception.Message)" -match "412|PreconditionFailed|Precondition Failed|ConditionNotMet"
            if (-not $isBusy -or $attempt -eq $contentVersionAttempts) { throw }
            Write-Log "Intune still publishing the previous revision - retry $attempt/$contentVersionAttempts in $contentVersionDelaySeconds s." -Tag "Info"
            Start-Sleep -Seconds $contentVersionDelaySeconds
        }
    }
}

function Send-BlobRequest {
    # PUT against the Azure storage URL; transient DNS / network errors are retried.
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)]$Body,
        [Parameter(Mandatory)][string]$ContentType,
        [hashtable]$Headers = @{}
    )

    for ($attempt = 1; $attempt -le $blobUploadAttempts; $attempt++) {
        try {
            Invoke-WebRequest -Uri $Uri -Method Put -Headers $Headers -Body $Body -ContentType $ContentType -UseBasicParsing -ErrorAction Stop | Out-Null
            return
        }
        catch {
            # Azure names the offending header or parameter in the response body.
            $reason = "$($_.Exception.Message) $([string]$_.ErrorDetails.Message)".Trim()
            if ($attempt -eq $blobUploadAttempts) { throw "Storage upload failed: $reason" }
            Write-Log "Storage upload failed ($reason) - retry $attempt/$blobUploadAttempts." -Tag "Warn"
            Start-Sleep -Seconds $blobUploadDelaySeconds
        }
    }
}

function Send-BlobContent {
    # Images are megabytes: uploaded in blocks, then committed as one blob.
    # shortcut: no SAS renewal - a few images upload well inside the lifetime of the URL; renew it should packages ever reach hundreds of MB.
    param([Parameter(Mandatory)][string]$StorageUri, [Parameter(Mandatory)][byte[]]$Bytes)

    $blockIds = New-Object System.Collections.Generic.List[string]
    for ($offset = 0; $offset -lt $Bytes.Length; $offset += $blobBlockSizeBytes) {
        $blockLength = [Math]::Min($blobBlockSizeBytes, $Bytes.Length - $offset)
        $blockBytes  = New-Object byte[] $blockLength
        [System.Buffer]::BlockCopy($Bytes, $offset, $blockBytes, 0, $blockLength)

        # Azure wants every block id of a blob to have the same length.
        $blockId = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes(('{0:D4}' -f $blockIds.Count)))
        Send-BlobRequest -Uri "$StorageUri&comp=block&blockid=$blockId" -Body $blockBytes -ContentType "application/octet-stream" -Headers @{ "x-ms-blob-type" = "BlockBlob" }
        $blockIds.Add($blockId)
    }

    $blockList = "<?xml version=`"1.0`" encoding=`"utf-8`"?><BlockList>" + (-join ($blockIds | ForEach-Object { "<Latest>$_</Latest>" })) + "</BlockList>"
    Send-BlobRequest -Uri "$StorageUri&comp=blocklist" -Body $blockList -ContentType "application/xml"
}

function Send-AppContent {
    # Uploads the encrypted package as a new content version and commits it.
    param([Parameter(Mandatory)][string]$AppId, [Parameter(Mandatory)]$Content)

    $versionsPath = "$mobileAppsPath/$AppId/microsoft.graph.win32LobApp/contentVersions"
    $versionId    = New-ContentVersion -VersionsPath $versionsPath

    $fileBody = @{
        "@odata.type" = "#microsoft.graph.mobileAppContentFile"
        name          = $Content.FileName
        size          = $Content.UnencryptedSize
        sizeEncrypted = [long]$Content.EncryptedBytes.Length
        manifest      = $null
        isDependency  = $false
    }
    $file     = Invoke-IntuneGraphRequest -Method POST -Path "$versionsPath/$versionId/files" -Body $fileBody
    $filePath = "$versionsPath/$versionId/files/$($file.id)"
    $file     = Wait-UploadState -FilePath $filePath -PendingState "azureStorageUriRequestPending" -SuccessState "azureStorageUriRequestSuccess"

    Send-BlobContent -StorageUri $file.azureStorageUri -Bytes $Content.EncryptedBytes

    $encryptionInfo = @{ "@odata.type" = "#microsoft.graph.fileEncryptionInfo" }
    foreach ($key in $Content.EncryptionInfo.Keys) { $encryptionInfo[$key] = $Content.EncryptionInfo[$key] }
    Invoke-IntuneGraphRequest -Method POST -Path "$filePath/commit" -Body @{ fileEncryptionInfo = $encryptionInfo } | Out-Null
    Wait-UploadState -FilePath $filePath -PendingState "commitFilePending" -SuccessState "commitFileSuccess" | Out-Null

    Invoke-IntuneGraphRequest -Method PATCH -Path "$mobileAppsPath/$AppId" -Body @{ "@odata.type" = $win32AppType; committedContentVersion = $versionId } | Out-Null
}

function Wait-AppPublished {
    # Later PATCHes (icon) are lost while Intune still processes the new content.
    param([Parameter(Mandatory)][string]$AppId, [Parameter(Mandatory)][string]$AppName)

    $deadline = (Get-Date).AddSeconds($publishTimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        $app = Invoke-IntuneGraphRequest -Path "$mobileAppsPath/$($AppId)?`$select=id,publishingState"
        if ($app.publishingState -eq "published") { return }
        Start-Sleep -Seconds $pollIntervalSeconds
    }
    Write-Log "${AppName}: still not published after $publishTimeoutSeconds s - continuing." -Tag "Warn"
}

# ---------------------------[ Assignments ]---------------------------

function Restore-AppAssignment {
    # An update never changes assignments. This proves it after every update, and puts
    # back what is gone should Intune ever drop one.
    param([Parameter(Mandatory)][string]$AppId, [Parameter(Mandatory)][string]$AppName, [object[]]$AssignmentsBefore = @())

    if ($AssignmentsBefore.Count -eq 0) { return }
    $assignmentIdsNow = @(Get-IntuneGraphCollection -Path "$mobileAppsPath/$AppId/assignments" | ForEach-Object { $_.id })
    $lostAssignments  = @($AssignmentsBefore | Where-Object { $assignmentIdsNow -notcontains $_.id })
    if ($lostAssignments.Count -eq 0) {
        Write-Log "${AppName}: $($AssignmentsBefore.Count) assignment(s) kept." -Tag "Get"
        return
    }

    Write-Log "${AppName}: $($lostAssignments.Count) of $($AssignmentsBefore.Count) assignment(s) gone after the update - restoring..." -Tag "Warn"
    $assignments = @($AssignmentsBefore | ForEach-Object {
            @{ "@odata.type" = "#microsoft.graph.mobileAppAssignment"; intent = $_.intent; target = $_.target; settings = $_.settings }
        })
    Invoke-IntuneGraphRequest -Method POST -Path "$mobileAppsPath/$AppId/assign" -Body @{ mobileAppAssignments = $assignments } | Out-Null
    Write-Log "${AppName}: assignments restored." -Tag "Ok"
}

function Set-AllDevicesAssignment {
    # Required for All devices, without toasts. Replaces the assignments the app has.
    param([Parameter(Mandatory)][string]$AppId, [Parameter(Mandatory)][string]$AppName)

    $assignment = @{
        "@odata.type" = "#microsoft.graph.mobileAppAssignment"
        intent        = "required"
        target        = $allDevicesTarget
        settings      = @{ "@odata.type" = "#microsoft.graph.win32LobAppAssignmentSettings"; notifications = "hideAll" }
    }
    Invoke-IntuneGraphRequest -Method POST -Path "$mobileAppsPath/$AppId/assign" -Body @{ mobileAppAssignments = @($assignment) } | Out-Null
    Write-Log "${AppName}: assigned as required to All devices." -Tag "Ok"
}

# ---------------------------[ Publish ]---------------------------

function Publish-BrandingApp {
    # Creates the Intune app of $Image, or updates the one this toolkit already uploaded
    # for it in place - assignments are never touched on an update. Returns Id, Name, IsNew.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Image,
        [Parameter(Mandatory)][string]$TemplatesDirectory,
        [Parameter(Mandatory)][string]$PackageDirectory,
        [Parameter(Mandatory)][string]$Publisher,
        [string]$IconPath = ""
    )

    $appName     = Get-BrandingAppName -TargetName $Image.TargetName
    $packagePath = Join-Path $PackageDirectory "$appName.intunewin"
    $content     = New-BrandingPackage -TemplatesDirectory $TemplatesDirectory -Images @($Image) -OutputPath $packagePath
    Write-Log "${appName}: package built, $packagePath ($([Math]::Round($content.EncryptedBytes.Length / 1MB, 1)) MB)" -Tag "Ok"

    $body = New-BrandingAppBody -Content $content -Image $Image -TemplatesDirectory $TemplatesDirectory -Publisher $Publisher
    $iconContent = $null
    if ($IconPath -and (Test-Path -LiteralPath $IconPath -PathType Leaf)) {
        $iconContent = @{ "@odata.type" = "microsoft.graph.mimeContent"; type = "image/png"; value = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($IconPath)) }
        $body["largeIcon"] = $iconContent
    }

    $existing = Get-BrandingApp -TargetName $Image.TargetName
    if ($null -ne $existing -and $existing.IsUnfinished) {
        # Intune accepts neither new content nor new properties for such an app, and it
        # cannot have assignments - so it is replaced, not updated.
        Write-Log "${appName}: the app in Intune has no content (an earlier upload never finished) - removing it and creating it again." -Tag "Warn"
        Invoke-IntuneGraphRequest -Method DELETE -Path "$mobileAppsPath/$($existing.Id)" | Out-Null
        $existing = $null
    }

    $isNew = ($null -eq $existing)
    if ($isNew) {
        Write-Log "${appName}: creating the app..." -Tag "Run"
        $appId = (Invoke-IntuneGraphRequest -Method POST -Path $mobileAppsPath -Body $body).id
        try {
            Send-AppContent -AppId $appId -Content $content
        }
        catch {
            # An app without content can neither be assigned nor updated; do not leave it behind.
            Write-Log "${appName}: content upload failed - removing the app created a moment ago." -Tag "Warn"
            Invoke-IntuneGraphRequest -Method DELETE -Path "$mobileAppsPath/$appId" | Out-Null
            throw
        }
    }
    else {
        # Content first, properties once Intune has published it.
        Write-Log "${appName}: updating the app in place..." -Tag "Run"
        $appId = $existing.Id
        $assignmentsBefore = @(Get-IntuneGraphCollection -Path "$mobileAppsPath/$appId/assignments")
        Send-AppContent -AppId $appId -Content $content
    }
    Wait-AppPublished -AppId $appId -AppName $appName

    if (-not $isNew) {
        Invoke-IntuneGraphRequest -Method PATCH -Path "$mobileAppsPath/$appId" -Body $body | Out-Null
        Restore-AppAssignment -AppId $appId -AppName $appName -AssignmentsBefore $assignmentsBefore
    }
    elseif ($iconContent) {
        # Intune drops the icon while it processes new content; set it again.
        Invoke-IntuneGraphRequest -Method PATCH -Path "$mobileAppsPath/$appId" -Body @{ "@odata.type" = $win32AppType; largeIcon = $iconContent } | Out-Null
    }

    $verb = "updated"
    if ($isNew) { $verb = "created" }
    Write-Log "${appName}: $verb in Intune, $($Image.TargetName) SHA256 $($Image.Sha256)" -Tag "Ok"
    return [PSCustomObject]@{ Id = $appId; Name = $appName; IsNew = $isNew }
}

Export-ModuleMember -Function New-BrandingImage, Get-BrandingAppName, Get-ImageHashText, Get-TemplateHash, Get-DetectionScript, New-BrandingPackage, Get-BrandingApp, Test-BrandingAppCurrent, Publish-BrandingApp, Set-AllDevicesAssignment
