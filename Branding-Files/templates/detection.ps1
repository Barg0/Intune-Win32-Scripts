#Requires -Version 5.1
# ---------------------------[ Config ]---------------------------
# File name = SHA256 of that file, one line per file in the Branding folder of the package.
# Start-BrandingFiles.ps1 writes this block. By hand: install.ps1 logs the hash of every
# file it copies; or run:  Get-FileHash .\Branding\* -Algorithm SHA256
$brandingFiles = @{
    "Wallpaper.jpg" = ""
}

# ---------------------------[ Script Start Timestamp ]---------------------------
$scriptStartTime = Get-Date

# ---------------------------[ Application Name ]---------------------------
# One app per image: the app, and with it the log folder, is named after its image
# (Wallpaper.jpg -> Branding-Wallpaper). Several images log as Branding-Files.
$applicationName = "Branding-Files"
if ($brandingFiles.Count -eq 1) {
    $applicationName = "Branding-$([System.IO.Path]::GetFileNameWithoutExtension(@($brandingFiles.Keys)[0]))"
}

# ---------------------------[ Logging Setup ]---------------------------
$log           = $true
$logDebug      = $false   # Set to $true for verbose DEBUG logging
$logGet        = $true    # enable/disable all [Get] logs
$logRun        = $true    # enable/disable all [Run] logs
$enableLogFile = $true

# One file per day and kind (20261227-detection.log); the newest $logFileRetention are kept.
$logKind            = "detection"
$logFileRetention   = 7
$logFileName        = "$(Get-Date -Format 'yyyyMMdd')-$logKind.log"
$logFileNamePattern = "^\d{8}-$logKind\.log$"
$logFileDirectory   = "$env:ProgramData\IntuneLogs\Applications\$applicationName"
$logFile            = "$logFileDirectory\$logFileName"

if ($enableLogFile -and -not (Test-Path -Path $logFileDirectory)) {
    try {
        $null = New-Item -ItemType Directory -Path $logFileDirectory -Force -ErrorAction Stop
    }
    catch {
        Write-Warning "Failed to create log directory '$logFileDirectory': $($_.Exception.Message)"
    }
}

# ---------------------------[ Logging Function ]---------------------------
function Write-Log {
    [CmdletBinding()]
    param (
        [string]$Message,
        [string]$Tag = "Info"
    )

    if (-not $log) { return }

    if (($Tag -eq "Debug") -and (-not $logDebug)) { return }
    if (($Tag -eq "Get")   -and (-not $logGet))   { return }
    if (($Tag -eq "Run")   -and (-not $logRun))   { return }

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    # Five characters wide so the message column lines up. "Success" and "Warning" still
    # map, so older call sites keep working; an unknown tag renders as error so a typo is loud.
    $tagMap = @{
        "start"   = "start"
        "get"     = "get"
        "run"     = "run"
        "info"    = "info"
        "warn"    = "warn"
        "warning" = "warn"
        "ok"      = "o.k."
        "success" = "o.k."
        "error"   = "error"
        "debug"   = "debug"
        "end"     = "end"
    }

    $key = $Tag.Trim().ToLowerInvariant()
    $shown = $tagMap[$key]
    if ([string]::IsNullOrWhiteSpace($shown)) { $shown = "error" }
    $rawTag = $shown.PadRight(5)

    $color = switch ($shown) {
        "start" { "Cyan" }
        "get"   { "Blue" }
        "run"   { "Magenta" }
        "info"  { "Yellow" }
        "warn"  { "DarkYellow" }
        "o.k."  { "Green" }
        "error" { "Red" }
        "debug" { "DarkGray" }
        "end"   { "Cyan" }
        default { "White" }
    }

    $logMessage = "$timestamp [ $rawTag ] $Message"

    if ($enableLogFile) {
        # A locked log file is transient (someone tailing it): retry briefly, then drop the
        # line - logging must never block the run.
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            try {
                Add-Content -Path $logFile -Value $logMessage -Encoding UTF8 -ErrorAction Stop
                break
            }
            catch {
                if ($attempt -eq 3) { break }
                Start-Sleep -Milliseconds 120
            }
        }
    }

    Write-Host "$timestamp " -NoNewline
    Write-Host "[ " -NoNewline -ForegroundColor White
    Write-Host "$rawTag" -NoNewline -ForegroundColor $color
    Write-Host " ] " -NoNewline -ForegroundColor White
    Write-Host "$Message"
}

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

# ---------------------------[ Exit Function ]---------------------------
function Complete-Script {
    param([int]$ExitCode)

    $scriptEndTime = Get-Date
    $duration      = $scriptEndTime - $scriptStartTime

    Write-Log "Runtime $($duration.ToString('hh\:mm\:ss\.ff'))" -Tag "Info"
    Write-Log "Exit $ExitCode" -Tag "Info"
    Write-Log "==================== End ====================" -Tag "End"

    exit $ExitCode
}

# ---------------------------[ Constants ]---------------------------
$brandingDirectory = Join-Path $env:ProgramData "Branding"

# Well-known SIDs, because the group names are localized.
$administratorsSid = "S-1-5-32-544"
$systemSid         = "S-1-5-18"
$usersSid          = "S-1-5-32-545"

$brandingDirectoryAccess = @(
    @{ Sid = $administratorsSid; Rights = "FullControl" }
    @{ Sid = $systemSid;         Rights = "FullControl" }
    @{ Sid = $usersSid;          Rights = "ReadAndExecute" }
)

# ---------------------------[ Detection Checks ]---------------------------
function Get-FileSha256 {
    param ([string]$Path)

    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
}

function ConvertTo-AccessEntry {
    # One comparable text per access rule. Windows adds Synchronize to every allow rule, so
    # it is set on both sides of the comparison.
    param (
        [string]$Sid,
        [System.Security.AccessControl.FileSystemRights]$Rights
    )

    $synchronize = [System.Security.AccessControl.FileSystemRights]::Synchronize
    return "$Sid|$([int]($Rights -bor $synchronize))"
}

function Test-DirectoryAccess {
    $acl = Get-Acl -LiteralPath $brandingDirectory -ErrorAction Stop

    $ownerSid       = $acl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value
    $isOwnerTrusted = @($administratorsSid, $systemSid) -contains $ownerSid
    if (-not $isOwnerTrusted) { return $false }

    $isInheritanceBlocked = $acl.AreAccessRulesProtected
    if (-not $isInheritanceBlocked) { return $false }

    $inheritToAll = [System.Security.AccessControl.InheritanceFlags]"ContainerInherit, ObjectInherit"

    $actualEntries = foreach ($rule in $acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])) {
        $isPlainAllowRule = ($rule.AccessControlType -eq "Allow") -and ($rule.InheritanceFlags -eq $inheritToAll)
        if ($isPlainAllowRule) {
            ConvertTo-AccessEntry -Sid $rule.IdentityReference.Value -Rights $rule.FileSystemRights
        }
        else {
            "unexpected|$($rule.IdentityReference.Value)"
        }
    }
    $expectedEntries = foreach ($entry in $brandingDirectoryAccess) {
        ConvertTo-AccessEntry -Sid $entry.Sid -Rights $entry.Rights
    }

    return (($actualEntries | Sort-Object) -join ";") -eq (($expectedEntries | Sort-Object) -join ";")
}

function Get-DetectionFinding {
    $isDirectoryPresent = Test-Path -LiteralPath $brandingDirectory -PathType Container
    if (-not $isDirectoryPresent) {
        return "folder missing"
    }

    if (-not (Test-DirectoryAccess)) {
        "folder permissions differ"
    }

    foreach ($fileName in ($brandingFiles.Keys | Sort-Object)) {
        $filePath       = Join-Path $brandingDirectory $fileName
        $expectedSha256 = "$($brandingFiles[$fileName])".Trim()

        if ([string]::IsNullOrEmpty($expectedSha256)) {
            "$fileName has no SHA256 configured"
            continue
        }

        $isFilePresent = Test-Path -LiteralPath $filePath -PathType Leaf
        if (-not $isFilePresent) {
            "$fileName missing"
            continue
        }

        $currentSha256 = Get-FileSha256 -Path $filePath
        if ($currentSha256 -ne $expectedSha256) {
            "$fileName differs (SHA256 $currentSha256)"
        }
    }
}

# ---------------------------[ Script Start ]---------------------------
Write-Log "==================== Start ====================" -Tag "Start"
Write-Log "$env:COMPUTERNAME | $env:USERNAME | $applicationName detection" -Tag "Info"
Remove-ExpiredLogFile

# ---------------------------[ Detection ]---------------------------
# Intune reads exit 0 plus any output as "installed", anything else as "not installed".
try {
    $findings = @(Get-DetectionFinding)
    if ($findings.Count -eq 0) {
        Write-Log "Installed: $($brandingFiles.Count) file(s) in $brandingDirectory match, folder permissions as configured" -Tag "Ok"
        Complete-Script -ExitCode 0
    }

    Write-Log "Not installed: $($findings -join '; ')" -Tag "Warn"
    Complete-Script -ExitCode 1
}
catch {
    Write-Log "Detection failed: $($_.Exception.Message)" -Tag "Error"
    Write-Log "$($_.ScriptStackTrace)" -Tag "Debug"
    Complete-Script -ExitCode 1
}
