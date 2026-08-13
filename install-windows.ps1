[CmdletBinding()]
param(
    [ValidateSet("Install", "Restore")]
    [string]$Action,
    [string]$Path,
    [switch]$All,
    [switch]$IncludeBeta,
    [string]$BackupRoot,
    [switch]$DryRun,
    [switch]$Yes,
    [switch]$NoPause,
    [switch]$Elevated
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version 2.0

$FontFiles = @(
    "AbletonSans-Light.ttf",
    "AbletonSansSmall-Bold.ttf",
    "AbletonSansSmall-Regular.ttf",
    "AbletonSansSmall-RegularItalic.ttf"
)

$ScriptPath = $PSCommandPath
if ([string]::IsNullOrWhiteSpace($ScriptPath)) {
    throw "Cannot determine the installer script path. Run install-windows.ps1 from a fully extracted folder."
}
$ScriptDir = Split-Path -Parent $ScriptPath
$SourceDir = Join-Path $ScriptDir "fonts"
$HashFile = Join-Path $SourceDir "SHA256SUMS"
if ([string]::IsNullOrWhiteSpace($BackupRoot)) {
    $BackupRoot = Join-Path $env:ProgramData "Ableton Pixel Font\Backups"
}
$BackupRootWasSpecified = $PSBoundParameters.ContainsKey("BackupRoot")

function Write-Info([string]$Message) {
    Write-Host $Message
}

function Stop-Installer([string]$Message) {
    throw $Message
}

function Get-Sha256([string]$FilePath) {
    return (Get-FileHash -LiteralPath $FilePath -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Test-RegularFile([string]$FilePath) {
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { return $false }
    $item = Get-Item -LiteralPath $FilePath -Force
    return (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0)
}

function Read-ExpectedHashes {
    if (-not (Test-RegularFile $HashFile)) {
        Stop-Installer "Missing fonts\SHA256SUMS. Extract the whole ZIP before running the installer."
    }
    $hashes = @{}
    foreach ($line in Get-Content -LiteralPath $HashFile) {
        if ($line -match '^([0-9A-Fa-f]{64})\s+\*?(.+)$') {
            $hashes[$Matches[2]] = $Matches[1].ToLowerInvariant()
        }
    }
    return $hashes
}

function Test-SourceFonts([hashtable]$Expected) {
    if (-not (Test-Path -LiteralPath $SourceDir -PathType Container)) {
        Stop-Installer "Missing fonts directory. Extract the whole ZIP before running the installer."
    }
    foreach ($name in $FontFiles) {
        $fontPath = Join-Path $SourceDir $name
        if (-not (Test-RegularFile $fontPath)) { Stop-Installer "Missing or unsafe source font: $name" }
        if (-not $Expected.ContainsKey($name)) { Stop-Installer "No checksum for $name in fonts\SHA256SUMS" }
        if ((Get-Sha256 $fontPath) -ne $Expected[$name]) { Stop-Installer "Source font checksum failed: $name" }
    }
}

function Resolve-InstallRoot([string]$InputPath) {
    if ([string]::IsNullOrWhiteSpace($InputPath)) { return $null }
    $resolved = [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($InputPath.Trim('"')))
    if (Test-Path -LiteralPath $resolved -PathType Leaf) {
        $file = Get-Item -LiteralPath $resolved
        if ($file.Extension -ieq ".exe" -and $file.Directory.Name -ieq "Program") {
            return $file.Directory.Parent.FullName
        }
        return $null
    }
    if (-not (Test-Path -LiteralPath $resolved -PathType Container)) { return $null }
    $dir = Get-Item -LiteralPath $resolved
    if ($dir.Name -ieq "Fonts" -and $dir.Parent.Name -ieq "Resources") {
        return $dir.Parent.Parent.FullName
    }
    if ($dir.Name -ieq "Program") { return $dir.Parent.FullName }
    return $dir.FullName
}

function Get-InstallationVariant([string]$ProgramDirectory) {
    $configPath = Join-Path $ProgramDirectory "Installation.cfg"
    if (-not (Test-RegularFile $configPath)) { return $null }
    try {
        $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
        $variantProperty = $config.PSObject.Properties["variant"]
        if ($null -ne $variantProperty -and -not [string]::IsNullOrWhiteSpace([string]$variantProperty.Value)) {
            return [string]$variantProperty.Value
        }
    } catch {
        Stop-Installer "Cannot read Ableton installation metadata: $configPath"
    }
    Stop-Installer "Ableton installation metadata has no variant: $configPath"
}

function Get-Target([string]$RootPath) {
    $root = Resolve-InstallRoot $RootPath
    if ([string]::IsNullOrWhiteSpace($root)) { return $null }
    $fontDir = Join-Path $root "Resources\Fonts"
    $programDir = Join-Path $root "Program"
    if (-not (Test-Path -LiteralPath $fontDir -PathType Container)) { return $null }
    $exe = Get-ChildItem -LiteralPath $programDir -Filter "Ableton Live*.exe" -File -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $exe) { return $null }
    foreach ($name in $FontFiles) {
        if (-not (Test-RegularFile (Join-Path $fontDir $name))) { return $null }
    }
    $variant = Get-InstallationVariant $programDir
    $version = $exe.VersionInfo.ProductVersion
    $isBeta = (($variant -ieq "Beta") -or ($root -match '(?i)beta') -or
        ($exe.Name -match '(?i)beta') -or ($version -match '(?i)\d+b\d+'))
    [pscustomobject]@{
        Root = $root
        FontDir = $fontDir
        Exe = $exe.FullName
        Name = (Split-Path -Leaf $root)
        Version = $version
        Variant = $variant
        IsBeta = $isBeta
    }
}

function Get-DiscoveredTargets {
    $roots = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Path)) {
        $roots.Add($Path)
    } else {
        $parents = @(
            (Join-Path $env:ProgramData "Ableton"),
            (if ($env:ProgramFiles) { Join-Path $env:ProgramFiles "Ableton" }),
            (if (${env:ProgramFiles(x86)}) { Join-Path ${env:ProgramFiles(x86)} "Ableton" })
        ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and (Test-Path -LiteralPath $_ -PathType Container) }
        foreach ($parent in $parents) {
            foreach ($dir in Get-ChildItem -LiteralPath $parent -Directory -ErrorAction SilentlyContinue) {
                $roots.Add($dir.FullName)
            }
        }
    }

    $seen = @{}
    $targets = New-Object System.Collections.Generic.List[object]
    foreach ($root in $roots) {
        $target = Get-Target $root
        if ($null -eq $target) { continue }
        $key = $target.Root.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        if ((-not $IncludeBeta) -and $target.IsBeta) {
            if (-not [string]::IsNullOrWhiteSpace($Path)) {
                Stop-Installer "The selected installation is Live Beta. Re-run with -IncludeBeta to modify it explicitly."
            }
            continue
        }
        $seen[$key] = $true
        $targets.Add($target)
    }
    return @($targets | Sort-Object Name, Version)
}

function Show-Target($Target, [string]$Prefix = "") {
    $kind = if ($Target.IsBeta) { "Beta" } else { "Stable" }
    Write-Host ("{0}{1} | {2} | {3}`n{0}  {4}" -f $Prefix, $Target.Name, $Target.Version, $kind, $Target.Root)
}

function Select-Targets([object[]]$Candidates) {
    if ($Candidates.Count -eq 0) {
        Stop-Installer "No supported Ableton Live installation found. Use -Path with its exact install directory."
    }
    if ((-not [string]::IsNullOrWhiteSpace($Path)) -or $All -or $Candidates.Count -eq 1) {
        if ($All) { return @($Candidates) }
        return @($Candidates[0])
    }
    if ($Yes) { Stop-Installer "Multiple Live installations found. Use -Path or -All with -Yes." }

    Write-Info "Found multiple Ableton Live installations:"
    for ($i = 0; $i -lt $Candidates.Count; $i++) {
        Show-Target $Candidates[$i] ("  {0}) " -f ($i + 1))
    }
    Write-Host "  A) All listed versions"
    $answer = Read-Host ("Choose one [1-{0}/A]" -f $Candidates.Count)
    if ($answer -match '^(?i)a$') { return @($Candidates) }
    $number = 0
    if ([int]::TryParse($answer, [ref]$number) -and $number -ge 1 -and $number -le $Candidates.Count) {
        return @($Candidates[$number - 1])
    }
    Stop-Installer "Invalid selection."
}

function Select-Action {
    if (-not [string]::IsNullOrWhiteSpace($Action)) { return $Action }
    if ($Yes) { return "Install" }
    Write-Host "1) Install/update pixel font"
    Write-Host "2) Restore latest pre-install fonts"
    $answer = Read-Host "Choose [1]"
    if ([string]::IsNullOrWhiteSpace($answer) -or $answer -eq "1") { return "Install" }
    if ($answer -eq "2") { return "Restore" }
    Stop-Installer "Invalid selection."
}

function Test-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Quote-Argument([string]$Value) {
    $escaped = [regex]::Replace($Value, '(\\*)"', '$1$1\"')
    $escaped = [regex]::Replace($escaped, '(\\+)$', '$1$1')
    return '"' + $escaped + '"'
}

function Restart-AsAdministrator {
    $arguments = New-Object System.Collections.Generic.List[string]
    $arguments.Add("-NoProfile")
    $arguments.Add("-ExecutionPolicy")
    $arguments.Add("Bypass")
    $arguments.Add("-File")
    $arguments.Add((Quote-Argument $ScriptPath))
    if (-not [string]::IsNullOrWhiteSpace($Action)) { $arguments.Add("-Action"); $arguments.Add($Action) }
    if (-not [string]::IsNullOrWhiteSpace($Path)) { $arguments.Add("-Path"); $arguments.Add((Quote-Argument $Path)) }
    if ($All) { $arguments.Add("-All") }
    if ($IncludeBeta) { $arguments.Add("-IncludeBeta") }
    if ($BackupRootWasSpecified) { $arguments.Add("-BackupRoot"); $arguments.Add((Quote-Argument $BackupRoot)) }
    if ($Yes) { $arguments.Add("-Yes") }
    if ($NoPause) { $arguments.Add("-NoPause") }
    $arguments.Add("-Elevated")
    $process = Start-Process -FilePath "powershell.exe" -Verb RunAs -Wait -PassThru -ArgumentList ($arguments -join " ")
    exit $process.ExitCode
}

function Assert-LiveClosed {
    $running = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "Ableton Live*.exe" }
    if ($null -ne $running) {
        Stop-Installer "Ableton Live is running. Quit every Live version completely, then run this installer again."
    }
}

function Get-TargetKey([string]$RootPath) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($RootPath.ToLowerInvariant())
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace("-", "").ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Get-FontHashLines([string]$Directory) {
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($name in $FontFiles) {
        $lines.Add(("{0}  {1}" -f (Get-Sha256 (Join-Path $Directory $name)), $name))
    }
    return @($lines)
}

function Get-FontSetHash([string]$Directory) {
    $text = ((Get-FontHashLines $Directory) -join "`n") + "`n"
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($text)
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace("-", "").ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Get-SourceMatchCount($Target, [hashtable]$Expected) {
    $count = 0
    foreach ($name in $FontFiles) {
        if ((Get-Sha256 (Join-Path $Target.FontDir $name)) -eq $Expected[$name]) { $count++ }
    }
    return $count
}

function Get-ExistingSnapshot([string]$TargetDirectory, [string]$ContentHash) {
    if (-not (Test-Path -LiteralPath $TargetDirectory -PathType Container)) { return $null }
    foreach ($dir in Get-ChildItem -LiteralPath $TargetDirectory -Directory -ErrorAction SilentlyContinue) {
        $complete = Join-Path $dir.FullName ".complete"
        $hashPath = Join-Path $dir.FullName "content-hash.txt"
        if ((Test-Path -LiteralPath $complete -PathType Leaf) -and (Test-Path -LiteralPath $hashPath -PathType Leaf)) {
            if ((Get-Content -LiteralPath $hashPath -Raw).Trim() -eq $ContentHash) { return $dir.FullName }
        }
    }
    return $null
}

function Set-LastSnapshot([string]$TargetDirectory, [string]$Snapshot) {
    $pointerPath = Join-Path $TargetDirectory "last-snapshot.txt"
    $tempPath = Join-Path $TargetDirectory (".last-snapshot-{0}.tmp" -f $PID)
    (Split-Path -Leaf $Snapshot) | Set-Content -LiteralPath $tempPath -Encoding ASCII
    Move-Item -LiteralPath $tempPath -Destination $pointerPath -Force
}

function New-FontSnapshot($Target) {
    $key = Get-TargetKey $Target.Root
    $targetDir = Join-Path $BackupRoot $key
    $contentHash = Get-FontSetHash $Target.FontDir
    $existing = Get-ExistingSnapshot $targetDir $contentHash
    if ($null -ne $existing) {
        Write-Info "Reusing backup: $existing"
        Set-LastSnapshot $targetDir $existing
        return $existing
    }

    $timestamp = [DateTime]::UtcNow.ToString("yyyyMMddTHHmmssZ")
    $final = Join-Path $targetDir ("{0}-{1}" -f $timestamp, $contentHash.Substring(0, 12))
    $temp = Join-Path $targetDir (".tmp-{0}-{1}" -f $timestamp, $PID)
    New-Item -ItemType Directory -Path $temp -Force | Out-Null
    try {
        foreach ($name in $FontFiles) {
            Copy-Item -LiteralPath (Join-Path $Target.FontDir $name) -Destination (Join-Path $temp $name)
        }
        (Get-FontHashLines $temp) | Set-Content -LiteralPath (Join-Path $temp "SHA256SUMS") -Encoding ASCII
        $contentHash | Set-Content -LiteralPath (Join-Path $temp "content-hash.txt") -Encoding ASCII
        @(
            "created_utc=$timestamp",
            "target_path=$($Target.Root)",
            "app_version=$($Target.Version)"
        ) | Set-Content -LiteralPath (Join-Path $temp "metadata.txt") -Encoding UTF8
        New-Item -ItemType File -Path (Join-Path $temp ".complete") | Out-Null
        Move-Item -LiteralPath $temp -Destination $final
        Set-LastSnapshot $targetDir $final
    } catch {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
        throw
    }
    Write-Info "Backed up pre-install fonts: $final"
    return $final
}

function Get-LatestSnapshot($Target) {
    $targetDir = Join-Path $BackupRoot (Get-TargetKey $Target.Root)
    if (-not (Test-Path -LiteralPath $targetDir -PathType Container)) { return $null }
    $pointerPath = Join-Path $targetDir "last-snapshot.txt"
    if (Test-RegularFile $pointerPath) {
        $pointer = (Get-Content -LiteralPath $pointerPath -Raw).Trim()
        if (-not [string]::IsNullOrWhiteSpace($pointer) -and $pointer -eq (Split-Path -Leaf $pointer)) {
            $pointedSnapshot = Join-Path $targetDir $pointer
            if ((Test-Path -LiteralPath $pointedSnapshot -PathType Container) -and
                (Test-Path -LiteralPath (Join-Path $pointedSnapshot ".complete") -PathType Leaf) -and
                (Test-Path -LiteralPath (Join-Path $pointedSnapshot "SHA256SUMS") -PathType Leaf)) {
                return $pointedSnapshot
            }
        }
    }
    $dirs = Get-ChildItem -LiteralPath $targetDir -Directory -ErrorAction SilentlyContinue |
        Where-Object { (Test-Path -LiteralPath (Join-Path $_.FullName ".complete")) -and (Test-Path -LiteralPath (Join-Path $_.FullName "SHA256SUMS")) } |
        Sort-Object Name -Descending
    if ($null -eq $dirs -or @($dirs).Count -eq 0) { return $null }
    return @($dirs)[0].FullName
}

function Test-Snapshot([string]$Snapshot) {
    $hashes = @{}
    foreach ($line in Get-Content -LiteralPath (Join-Path $Snapshot "SHA256SUMS")) {
        if ($line -match '^([0-9A-Fa-f]{64})\s+\*?(.+)$') { $hashes[$Matches[2]] = $Matches[1].ToLowerInvariant() }
    }
    foreach ($name in $FontFiles) {
        $fontPath = Join-Path $Snapshot $name
        if (-not (Test-RegularFile $fontPath)) { Stop-Installer "Incomplete backup: $Snapshot" }
        if (-not $hashes.ContainsKey($name)) { Stop-Installer "Incomplete backup checksum list: $Snapshot" }
        if ((Get-Sha256 $fontPath) -ne $hashes[$name]) { Stop-Installer "Backup checksum failed: $fontPath" }
    }
}

function Test-FontSetsMatch([string]$ExpectedDirectory, [string]$ActualDirectory) {
    foreach ($name in $FontFiles) {
        if ((Get-Sha256 (Join-Path $ExpectedDirectory $name)) -ne (Get-Sha256 (Join-Path $ActualDirectory $name))) { return $false }
    }
    return $true
}

function Copy-FontSet([string]$From, $Target) {
    foreach ($name in $FontFiles) {
        $destination = Join-Path $Target.FontDir $name
        $temp = Join-Path $Target.FontDir (".ableton-pixel-font-{0}-{1}.tmp" -f $name, $PID)
        $acl = Get-Acl -LiteralPath $destination
        Copy-Item -LiteralPath (Join-Path $From $name) -Destination $temp -Force
        Set-Acl -LiteralPath $temp -AclObject $acl
        Move-Item -LiteralPath $temp -Destination $destination -Force
    }
}

function Invoke-FontTransaction([string]$From, $Target) {
    $rollback = Join-Path $env:TEMP ("ableton-pixel-font-rollback-{0}-{1}" -f $PID, [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $rollback | Out-Null
    foreach ($name in $FontFiles) { Copy-Item -LiteralPath (Join-Path $Target.FontDir $name) -Destination (Join-Path $rollback $name) }
    try {
        Copy-FontSet $From $Target
        if (-not (Test-FontSetsMatch $From $Target.FontDir)) { Stop-Installer "Installed font verification failed." }
    } catch {
        Write-Warning "Installation failed; restoring the state from before this run."
        try { Copy-FontSet $rollback $Target } catch { Write-Warning "Automatic rollback also failed: $($_.Exception.Message)" }
        throw
    } finally {
        if (Test-Path -LiteralPath $rollback) { Remove-Item -LiteralPath $rollback -Recurse -Force }
    }
}

function Acquire-TargetLock($Target) {
    $lockDir = Join-Path $BackupRoot (Get-TargetKey $Target.Root)
    New-Item -ItemType Directory -Path $lockDir -Force | Out-Null
    $lockPath = Join-Path $lockDir ".installer.lock"
    try {
        return [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    } catch {
        Stop-Installer "Another installer is already modifying this Live installation."
    }
}

function Install-One($Target, [hashtable]$Expected) {
    $matches = Get-SourceMatchCount $Target $Expected
    if ($matches -eq $FontFiles.Count) {
        Write-Info "Already installed: $($Target.Root)"
        return
    }
    if ($matches -ne 0) { Stop-Installer "Mixed font state in $($Target.Root) ($matches/4 package fonts). Restore/update Live before installing." }
    if ($DryRun) {
        Write-Info "DRY RUN: would back up and install into $($Target.Root)"
        return
    }
    $lock = Acquire-TargetLock $Target
    try {
        # Another installer may have completed while this process waited for the lock.
        $matches = Get-SourceMatchCount $Target $Expected
        if ($matches -eq $FontFiles.Count) {
            Write-Info "Already installed: $($Target.Root)"
            return
        }
        if ($matches -ne 0) { Stop-Installer "Mixed font state in $($Target.Root) ($matches/4 package fonts). Restore/update Live before installing." }
        $snapshot = New-FontSnapshot $Target
        Test-Snapshot $snapshot
        Invoke-FontTransaction $SourceDir $Target
        Write-Info "Installed and verified: $($Target.Root)"
    } finally {
        if ($null -ne $lock) { $lock.Dispose() }
    }
}

function Restore-One($Target) {
    if ($DryRun) {
        $snapshot = Get-LatestSnapshot $Target
        if ([string]::IsNullOrWhiteSpace($snapshot)) { Stop-Installer "No pre-install font backup found for $($Target.Root)" }
        Test-Snapshot $snapshot
        if (Test-FontSetsMatch $snapshot $Target.FontDir) {
            Write-Info "Pre-install fonts are already restored: $($Target.Root)"
            return
        }
        Write-Info "DRY RUN: would restore $snapshot into $($Target.Root)"
        return
    }
    $lock = Acquire-TargetLock $Target
    try {
        $snapshot = Get-LatestSnapshot $Target
        if ([string]::IsNullOrWhiteSpace($snapshot)) { Stop-Installer "No pre-install font backup found for $($Target.Root)" }
        Test-Snapshot $snapshot
        if (Test-FontSetsMatch $snapshot $Target.FontDir) {
            Write-Info "Pre-install fonts are already restored: $($Target.Root)"
            return
        }
        Invoke-FontTransaction $snapshot $Target
        Write-Info "Restored pre-install fonts: $($Target.Root)"
    } finally {
        if ($null -ne $lock) { $lock.Dispose() }
    }
}

$exitCode = 0
try {
    $ExpectedHashes = Read-ExpectedHashes
    Test-SourceFonts $ExpectedHashes
    if (-not $DryRun -and -not (Test-Administrator)) {
        if ($Elevated) { Stop-Installer "Administrator permission was not granted." }
        Write-Info "Administrator permission is required to modify Ableton Live."
        Restart-AsAdministrator
    }

    $Candidates = @(Get-DiscoveredTargets)
    $Targets = @(Select-Targets $Candidates)
    $Action = Select-Action

    Write-Info ""
    Write-Info "Action: $Action"
    Write-Info "Target(s):"
    foreach ($target in $Targets) { Show-Target $target "  - " }
    if (-not $DryRun -and -not $Yes) {
        $answer = Read-Host "Continue? [y/N]"
        if ($answer -notmatch '^(?i)y$') { Stop-Installer "Cancelled." }
    }

    Assert-LiveClosed
    foreach ($target in $Targets) {
        if ($Action -eq "Restore") { Restore-One $target } else { Install-One $target $ExpectedHashes }
    }
    Write-Info ""
    Write-Info "Done. Ableton Live was not launched automatically."
} catch {
    Write-Host ("ERROR: {0}" -f $_.Exception.Message) -ForegroundColor Red
    $exitCode = 1
}

if (-not $NoPause -and [Environment]::UserInteractive) {
    Write-Host ""
    [void](Read-Host "Press Enter to close")
}
exit $exitCode
