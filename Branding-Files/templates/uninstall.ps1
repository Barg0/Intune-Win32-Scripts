#Requires -Version 5.1
# ---------------------------[ Script Start Timestamp ]---------------------------
$scriptStartTime = Get-Date

# ---------------------------[ Application Name ]---------------------------
# One app per image: the app, and with it the log folder, is named after the image in the
# package (Wallpaper.jpg -> Branding-Wallpaper). A hand-built package with several images
# logs as Branding-Files.
$packageDirectory = Join-Path $PSScriptRoot "Branding"
$packageFiles     = @(Get-ChildItem -LiteralPath $packageDirectory -File -ErrorAction SilentlyContinue)
$applicationName  = "Branding-Files"
if ($packageFiles.Count -eq 1) { $applicationName = "Branding-$($packageFiles[0].BaseName)" }

# ---------------------------[ Logging Setup ]---------------------------
$log           = $true
$logDebug      = $false   # Set to $true for verbose DEBUG logging
$logGet        = $true    # enable/disable all [Get] logs
$logRun        = $true    # enable/disable all [Run] logs
$enableLogFile = $true

# One file per day and kind (20261227-uninstall.log); the newest $logFileRetention are kept.
$logKind            = "uninstall"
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

# ---------------------------[ Script Start ]---------------------------
Write-Log "==================== Start ====================" -Tag "Start"
Write-Log "$env:COMPUTERNAME | $env:USERNAME | $applicationName uninstall" -Tag "Info"
Remove-ExpiredLogFile

# ---------------------------[ Uninstall ]---------------------------
# Removes the images of this package only: the folder is shared with the other branding app.
try {
    if ($packageFiles.Count -eq 0) {
        throw "no files in $packageDirectory, cannot tell which image to remove"
    }

    foreach ($packageFile in $packageFiles) {
        $targetPath   = Join-Path $brandingDirectory $packageFile.Name
        $isFilePresent = Test-Path -LiteralPath $targetPath -PathType Leaf
        if ($isFilePresent) {
            Write-Log "File $targetPath - removing" -Tag "Run"
            Remove-Item -LiteralPath $targetPath -Force -ErrorAction Stop
            Write-Log "File $targetPath - removed" -Tag "Ok"
        }
        else {
            Write-Log "File $targetPath - not present, nothing to remove" -Tag "Info"
        }
    }

    $isDirectoryPresent = Test-Path -LiteralPath $brandingDirectory -PathType Container
    if ($isDirectoryPresent) {
        $remainingItems = @(Get-ChildItem -LiteralPath $brandingDirectory -Force -ErrorAction Stop)
        if ($remainingItems.Count -eq 0) {
            Remove-Item -LiteralPath $brandingDirectory -Force -ErrorAction Stop
            Write-Log "Folder $brandingDirectory - empty, removed" -Tag "Ok"
        }
        else {
            Write-Log "Folder $brandingDirectory - kept, $($remainingItems.Count) other item(s) in it" -Tag "Info"
        }
    }

    Complete-Script -ExitCode 0
}
catch {
    Write-Log "Uninstall failed: $($_.Exception.Message)" -Tag "Error"
    Write-Log "$($_.ScriptStackTrace)" -Tag "Debug"
    Complete-Script -ExitCode 1
}
