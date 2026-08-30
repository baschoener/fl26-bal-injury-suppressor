#Requires -Version 5.1

[CmdletBinding()]
param(
    [string]$GameRoot,
    [switch]$Uninstall,
    [switch]$NoElevation
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$releaseVersion = '0.9.0-beta'
$displayName = 'Football Life 26 BAL Injury Suppressor'
$shortName = 'FL26 BAL Injury Suppressor'
$supportedGameHash = '9EE0C30651E5E3C37E3D308FB8224F5FEA135CD8E929DEE2CDDCA6E041836281'
$testedSiderVersion = '7.3.3.0'
$moduleFolderName = 'FL26-BAL-Injury-Suppressor'
$moduleLuaName = 'FL26-BAL-Injury-Suppressor.lua'
$moduleIniName = 'FL26-BAL-Injury-Suppressor.ini'
$moduleLine = 'lua.module = "FL26-BAL-Injury-Suppressor\FL26-BAL-Injury-Suppressor.lua"'
$canonicalModulePath = 'fl26-bal-injury-suppressor\fl26-bal-injury-suppressor.lua'
$legacyModulePaths = @(
    'bal-injury-governor\bal-injury-governor.lua',
    'bal-injury-governor.lua'
)
$knownPreviousLuaHashes = @(
    # Unpublished 0.9.0-beta release candidate: Sider 7.3.3 rejected its
    # pcall-based initializer before either hook was written.
    'FB69EEF54FD6F2B6231914C0DBBFDFF74EC5E2A6AF52369A5FF2486497EE3E59'
)
$sourceHashes = @{
    $moduleLuaName = '9C43EA6A8358F826D40912DA2D230AAEFBD55153D12C9F9CC82ADFC1D5F1D512'
    $moduleIniName = '7439DAF683551CDA33033F79C55C073FF417CB3686AA0ED434D05714C7D83CD0'
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function ConvertTo-NormalizedRoot([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    try {
        return [IO.Path]::GetFullPath($Path.Trim().Trim('"')).TrimEnd('\')
    } catch {
        return $null
    }
}

function Get-UninstallExecutable([string]$Command) {
    if ([string]::IsNullOrWhiteSpace($Command)) { return $null }
    $trimmed = $Command.Trim()
    if ($trimmed -match '^"([^"]+\.exe)"') { return $Matches[1] }
    if ($trimmed -match '^(.+?\.exe)(?:\s|$)') { return $Matches[1] }
    return $null
}

function Get-DetectedRoots {
    $results = New-Object System.Collections.ArrayList
    $pf86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    $pf64 = [Environment]::GetEnvironmentVariable('ProgramFiles')
    foreach ($base in @($pf86, $pf64)) {
        if (-not [string]::IsNullOrWhiteSpace($base)) {
            [void]$results.Add((Join-Path $base 'SP Football Life 2026'))
        }
    }

    $registryGlobs = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($glob in $registryGlobs) {
        foreach ($entry in @(Get-ItemProperty -Path $glob -ErrorAction SilentlyContinue)) {
            $displayProperty = $entry.PSObject.Properties['DisplayName']
            if (-not $displayProperty -or
                [string]$displayProperty.Value -notmatch '(?i)^Football Life 2026$|SP Football Life 2026') {
                continue
            }
            $locationProperty = $entry.PSObject.Properties['InstallLocation']
            if ($locationProperty -and
                -not [string]::IsNullOrWhiteSpace([string]$locationProperty.Value)) {
                [void]$results.Add([string]$locationProperty.Value)
                continue
            }
            $uninstallProperty = $entry.PSObject.Properties['UninstallString']
            $uninstaller = if ($uninstallProperty) {
                Get-UninstallExecutable ([string]$uninstallProperty.Value)
            } else {
                $null
            }
            if ($uninstaller) {
                [void]$results.Add([IO.Path]::GetDirectoryName($uninstaller))
            }
        }
    }
    return $results
}

function Test-RootShape([string]$Root) {
    return (Test-Path -LiteralPath (Join-Path $Root 'FL_2026.exe') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $Root 'SiderAddons\sider.ini') -PathType Leaf)
}

function Resolve-FootballLifeRoot([string]$RequestedRoot, [bool]$RequireSupportedHash) {
    if (-not [string]::IsNullOrWhiteSpace($RequestedRoot)) {
        $resolved = ConvertTo-NormalizedRoot $RequestedRoot
        if (-not $resolved -or -not (Test-RootShape $resolved)) {
            throw "The supplied -GameRoot is not a Football Life 26 installation: $RequestedRoot"
        }
        if ($RequireSupportedHash) {
            $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $resolved 'FL_2026.exe')).Hash
            if ($actual -ne $supportedGameHash) {
                throw "Unsupported FL_2026.exe at $resolved. Expected $supportedGameHash, found $actual"
            }
        }
        return $resolved
    }

    $unique = @{}
    foreach ($candidate in @(Get-DetectedRoots)) {
        $normalized = ConvertTo-NormalizedRoot ([string]$candidate)
        if (-not $normalized -or -not (Test-RootShape $normalized)) { continue }
        $key = $normalized.ToLowerInvariant()
        if ($unique.ContainsKey($key)) { continue }
        if ($RequireSupportedHash) {
            $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $normalized 'FL_2026.exe')).Hash
            if ($actual -ne $supportedGameHash) { continue }
        }
        $unique[$key] = $normalized
    }

    $matches = @($unique.Values)
    if ($matches.Count -eq 1) { return $matches[0] }
    if ($matches.Count -eq 0) {
        throw "No compatible Football Life 26 installation was found. Re-run with -GameRoot `"D:\path\to\SP Football Life 2026`"."
    }
    throw "More than one compatible installation was found: $($matches -join '; '). Re-run with an explicit -GameRoot."
}

function Get-TextFile([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $offset = 0
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $encoding = [Text.UTF8Encoding]::new($true)
        $offset = 3
    } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        $encoding = [Text.UnicodeEncoding]::new($false, $true)
        $offset = 2
    } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) {
        $encoding = [Text.UnicodeEncoding]::new($true, $true)
        $offset = 2
    } else {
        try {
            $strictUtf8 = [Text.UTF8Encoding]::new($false, $true)
            $text = $strictUtf8.GetString($bytes)
            return [pscustomobject]@{ Text = $text; Encoding = [Text.UTF8Encoding]::new($false) }
        } catch {
            $encoding = [Text.Encoding]::Default
        }
    }
    $decoded = $encoding.GetString($bytes, $offset, $bytes.Length - $offset)
    return [pscustomobject]@{ Text = $decoded; Encoding = $encoding }
}

function Get-Lines([string]$Text) {
    return [regex]::Split($Text, "`r`n|`n|`r")
}

function Normalize-ModulePath([string]$Path) {
    $normalized = $Path.Trim().Replace('/', '\').ToLowerInvariant()
    while ($normalized.StartsWith('.\')) { $normalized = $normalized.Substring(2) }
    return $normalized.TrimStart('\')
}

function Get-ActiveLuaModules([string]$Text) {
    $result = New-Object System.Collections.ArrayList
    $lines = @(Get-Lines $Text)
    $inSiderSection = $false
    $modulePattern = '^\s*lua\.module\s*=\s*(?:"([^"]+)"|''([^'']+)''|([^;#]+?))\s*(?:[;#].*)?$'
    for ($index = 0; $index -lt $lines.Count; $index++) {
        $line = $lines[$index]
        if ($line -match '^\s*\[([^\]]+)\]\s*(?:[;#].*)?$') {
            $inSiderSection = $Matches[1].Trim() -ieq 'sider'
            continue
        }
        if (-not $inSiderSection) { continue }
        if ($line -match '^\s*[;#]') { continue }
        if ($line -match $modulePattern) {
            $value = if (-not [string]::IsNullOrWhiteSpace($Matches[1])) {
                $Matches[1]
            } elseif (-not [string]::IsNullOrWhiteSpace($Matches[2])) {
                $Matches[2]
            } else {
                $Matches[3]
            }
            [void]$result.Add([pscustomobject]@{
                LineIndex = $index
                LineNumber = $index + 1
                Path = Normalize-ModulePath $value
                Raw = $line
            })
        }
    }
    return $result
}

function Get-ActiveAssignments([string]$Text, [string]$Name) {
    $result = New-Object System.Collections.ArrayList
    $pattern = '^\s*' + [regex]::Escape($Name) +
        '\s*=\s*(?:"([^"]*)"|''([^'']*)''|([^;#]*?))\s*(?:[;#].*)?$'
    $lines = @(Get-Lines $Text)
    $inSiderSection = $false
    for ($index = 0; $index -lt $lines.Count; $index++) {
        $line = $lines[$index]
        if ($line -match '^\s*\[([^\]]+)\]\s*(?:[;#].*)?$') {
            $inSiderSection = $Matches[1].Trim() -ieq 'sider'
            continue
        }
        if (-not $inSiderSection) { continue }
        if ($line -match '^\s*[;#]') { continue }
        if ($line -match $pattern) {
            $value = if (-not [string]::IsNullOrEmpty([string]$Matches[1])) {
                $Matches[1]
            } elseif (-not [string]::IsNullOrEmpty([string]$Matches[2])) {
                $Matches[2]
            } else {
                [string]$Matches[3]
            }
            [void]$result.Add([pscustomobject]@{
                LineIndex = $index
                LineNumber = $index + 1
                Value = $value.Trim()
                Raw = $line
            })
        }
    }
    return $result
}

function Assert-SiderSetup([string]$Root, [bool]$RequireSupportedHash) {
    $gameExe = Join-Path $Root 'FL_2026.exe'
    $siderRoot = Join-Path $Root 'SiderAddons'
    $siderIni = Join-Path $siderRoot 'sider.ini'
    foreach ($path in @($gameExe, $siderIni)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required file missing: $path" }
    }

    $gameHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $gameExe).Hash
    if ($RequireSupportedHash -and $gameHash -ne $supportedGameHash) {
        throw "Unsupported FL_2026.exe. Expected $supportedGameHash, found $gameHash"
    }
    if ($RequireSupportedHash) {
        foreach ($path in @(
            (Join-Path $siderRoot 'sider.exe'),
            (Join-Path $siderRoot 'sider.dll')
        )) {
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
                throw "Required file missing: $path"
            }
        }
        if (-not (Test-Path -LiteralPath (Join-Path $siderRoot 'modules') -PathType Container)) {
            throw "Sider modules directory is missing: $(Join-Path $siderRoot 'modules')"
        }
        foreach ($name in @('sider.exe', 'sider.dll')) {
            $version = (Get-Item -LiteralPath (Join-Path $siderRoot $name)).VersionInfo.FileVersion
            if ($version -ne $testedSiderVersion) {
                throw "$name version $version is not the tested Sider version $testedSiderVersion"
            }
        }
    }

    $file = Get-TextFile $siderIni
    if ($RequireSupportedHash) {
        if ($file.Text -notmatch '(?im)^\s*\[sider\]\s*(?:[;#].*)?$') {
            throw 'sider.ini has no active [sider] section.'
        }
        $exeSettings = @(Get-ActiveAssignments $file.Text 'exe.name')
        $luaSettings = @(Get-ActiveAssignments $file.Text 'lua.enabled')
        $jitSettings = @(Get-ActiveAssignments $file.Text 'luajit.ext.enabled')
        if ($exeSettings.Count -ne 1 -or $exeSettings[0].Value.Replace('/', '\').TrimStart('\') -ine 'FL_2026.exe') {
            throw 'sider.ini must contain exactly one active exe.name setting for FL_2026.exe.'
        }
        if ($luaSettings.Count -ne 1 -or $luaSettings[0].Value -ne '1') {
            throw 'sider.ini must contain exactly one active lua.enabled = 1 setting.'
        }
        if ($jitSettings.Count -ne 1 -or $jitSettings[0].Value -ne '1') {
            throw 'sider.ini must contain exactly one active luajit.ext.enabled = 1 setting.'
        }
    }
    return [pscustomobject]@{
        GameExe = $gameExe
        GameHash = $gameHash
        SiderRoot = $siderRoot
        SiderIni = $siderIni
        IniFile = $file
    }
}

function Assert-PackageFiles {
    $sourceDir = Join-Path $PSScriptRoot "modules\$moduleFolderName"
    foreach ($name in $sourceHashes.Keys) {
        $source = Join-Path $sourceDir $name
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Package file missing: $source" }
        $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $source).Hash
        if ($actual -ne $sourceHashes[$name]) {
            throw "Package integrity check failed for $name. Expected $($sourceHashes[$name]), found $actual"
        }
    }
    return $sourceDir
}

function Get-TargetState([string]$Target) {
    if (-not (Test-Path -LiteralPath $Target)) { return 'absent' }
    if (-not (Test-Path -LiteralPath $Target -PathType Container)) { return 'conflict' }
    $items = @(Get-ChildItem -LiteralPath $Target -Force)
    if ($items.Count -ne $sourceHashes.Count) { return 'conflict' }
    $luaFile = Join-Path $Target $moduleLuaName
    $iniFile = Join-Path $Target $moduleIniName
    if (-not (Test-Path -LiteralPath $luaFile -PathType Leaf) -or
        -not (Test-Path -LiteralPath $iniFile -PathType Leaf)) { return 'conflict' }
    $luaHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $luaFile).Hash
    if ($luaHash -ne $sourceHashes[$moduleLuaName]) {
        if ($knownPreviousLuaHashes -contains $luaHash) { return 'upgrade' }
        return 'conflict'
    }
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $iniFile).Hash -eq $sourceHashes[$moduleIniName]) {
        return 'exact'
    }
    return 'configured'
}

function Get-ModuleState([string]$Text, [bool]$AllowKnownDuplicates = $false) {
    $modules = @(Get-ActiveLuaModules $Text)
    $canonical = @($modules | Where-Object { $_.Path -eq $canonicalModulePath })
    $legacy = @($modules | Where-Object { $legacyModulePaths -contains $_.Path })
    if (-not $AllowKnownDuplicates -and
        ($canonical.Count -gt 1 -or $legacy.Count -gt 1 -or ($canonical.Count -and $legacy.Count))) {
        $lines = @($canonical + $legacy | ForEach-Object { $_.LineNumber }) -join ', '
        throw "Conflicting or duplicate Injury Suppressor module entries at sider.ini line(s): $lines"
    }
    foreach ($entry in $modules) {
        if ($entry.Path -ne $canonicalModulePath -and
            -not ($legacyModulePaths -contains $entry.Path) -and
            $entry.Path -match 'injur') {
            Write-Warning "Another active injury-related module was found at line $($entry.LineNumber): $($entry.Raw). The runtime signature guard may reject this combination."
        }
    }
    return [pscustomobject]@{
        Modules = $modules
        Canonical = $canonical
        Legacy = $legacy
    }
}

function Get-LegacyConfigPath([string]$ModulesRoot, [pscustomobject]$State) {
    if ($State.Legacy.Count -ne 1) { return $null }
    $relative = switch ($State.Legacy[0].Path) {
        'bal-injury-governor\bal-injury-governor.lua' {
            'BAL-Injury-Governor\BAL-Injury-Governor.ini'
            break
        }
        'bal-injury-governor.lua' {
            'BAL-Injury-Governor.ini'
            break
        }
        default { return $null }
    }
    $candidate = [IO.Path]::GetFullPath((Join-Path $ModulesRoot $relative))
    if (-not $candidate.StartsWith($ModulesRoot.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Legacy configuration path escaped the Sider modules directory.'
    }
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    return $null
}

function Set-ModuleEntry([string]$Text, [pscustomobject]$State, [bool]$Remove) {
    $newline = if ($Text.Contains("`r`n")) { "`r`n" } elseif ($Text.Contains("`n")) { "`n" } else { "`r`n" }
    $lines = @(Get-Lines $Text)
    $list = New-Object 'System.Collections.Generic.List[string]'
    foreach ($line in $lines) { [void]$list.Add([string]$line) }

    if ($Remove) {
        $entries = @($State.Canonical) + @($State.Legacy)
        foreach ($entry in @($entries | Sort-Object -Property LineIndex -Descending)) {
            $list.RemoveAt($entry.LineIndex)
        }
        return [string]::Join($newline, $list)
    }

    if ($State.Legacy.Count -eq 1) {
        $index = $State.Legacy[0].LineIndex
        $indent = [regex]::Match($list[$index], '^\s*').Value
        $list[$index] = $indent + $moduleLine
        return [string]::Join($newline, $list)
    }

    if ($State.Canonical.Count -eq 1) { return $Text }

    $anchorIndex = -1
    if ($State.Modules.Count -gt 0) {
        $anchorIndex = ($State.Modules | Measure-Object -Property LineIndex -Maximum).Maximum
    } else {
        $anchors = @(Get-ActiveAssignments $Text 'luajit.ext.enabled' | Where-Object { $_.Value -eq '1' })
        if ($anchors.Count -ne 1) { throw 'Could not find a unique module or luajit.ext.enabled anchor in sider.ini.' }
        $anchorIndex = $anchors[0].LineIndex
    }
    $indent = [regex]::Match($list[$anchorIndex], '^\s*').Value
    $list.Insert($anchorIndex + 1, $indent + $moduleLine)
    return [string]::Join($newline, $list)
}

function Write-SiderIni([string]$Path, [string]$Text, [Text.Encoding]$Encoding) {
    $directory = [IO.Path]::GetDirectoryName($Path)
    $temp = Join-Path $directory ("sider.ini.fl26-bis-$PID.tmp")
    try {
        [IO.File]::WriteAllText($temp, $Text, $Encoding)
        try {
            [IO.File]::Replace($temp, $Path, $null)
        } catch {
            [IO.File]::Copy($temp, $Path, $true)
        }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
    }
}

$requireSupportedHash = -not $Uninstall
if (-not $Uninstall) { $sourceDir = Assert-PackageFiles }
$resolvedGameRoot = Resolve-FootballLifeRoot $GameRoot $requireSupportedHash
$setup = Assert-SiderSetup $resolvedGameRoot $requireSupportedHash
$modulesRoot = [IO.Path]::GetFullPath((Join-Path $setup.SiderRoot 'modules')).TrimEnd('\')
$target = [IO.Path]::GetFullPath((Join-Path $modulesRoot $moduleFolderName))
if ([IO.Path]::GetDirectoryName($target) -ine $modulesRoot) { throw 'Module target escaped the Sider modules directory.' }

$moduleState = Get-ModuleState $setup.IniFile.Text $Uninstall
$targetState = Get-TargetState $target
if (-not $Uninstall -and $targetState -eq 'conflict') {
    throw "The target module folder exists but does not exactly match this package: $target"
}
if (-not $Uninstall -and $moduleState.Canonical.Count -eq 1 -and
    $targetState -in @('exact', 'configured')) {
    Write-Host "$displayName $releaseVersion is already installed." -ForegroundColor Green
    exit 0
}
if ($Uninstall -and $moduleState.Canonical.Count -eq 0 -and $moduleState.Legacy.Count -eq 0) {
    Write-Host "$shortName is not enabled in sider.ini. No changes were needed." -ForegroundColor Green
    exit 0
}

if (-not (Test-IsAdministrator) -and -not $NoElevation) {
    $arguments = @(
        '-NoProfile',
        '-ExecutionPolicy', 'Bypass',
        '-File', ('"{0}"' -f $PSCommandPath),
        '-GameRoot', ('"{0}"' -f $resolvedGameRoot)
    )
    if ($Uninstall) { $arguments += '-Uninstall' }
    Write-Host 'Requesting administrator permission for the Football Life Sider change...'
    $child = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -Verb RunAs -ArgumentList $arguments -Wait -PassThru
    exit $child.ExitCode
}

$running = Get-Process -Name 'FL_2026', 'sider', 'cheatengine*' -ErrorAction SilentlyContinue
if ($running) {
    $names = ($running | Select-Object -ExpandProperty ProcessName -Unique) -join ', '
    throw "Close Football Life, Sider, and Cheat Engine before continuing. Running: $names"
}

# Re-read and revalidate immediately before mutation (including after UAC).
$setup = Assert-SiderSetup $resolvedGameRoot $requireSupportedHash
$moduleState = Get-ModuleState $setup.IniFile.Text $Uninstall
$targetState = Get-TargetState $target
if (-not $Uninstall -and $targetState -eq 'conflict') { throw "Target folder conflict: $target" }
$legacyConfig = if (-not $Uninstall) {
    Get-LegacyConfigPath $modulesRoot $moduleState
} else {
    $null
}

$backupRoot = Join-Path $setup.SiderRoot '_mod_backups'
if (-not (Test-Path -LiteralPath $backupRoot)) { New-Item -ItemType Directory -Path $backupRoot | Out-Null }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backup = Join-Path $backupRoot ("FL26-BAL-Injury-Suppressor-$stamp-$PID")
New-Item -ItemType Directory -Path $backup | Out-Null
$backupIni = Join-Path $backup 'sider.ini.before'
Copy-Item -LiteralPath $setup.SiderIni -Destination $backupIni
$manifest = [ordered]@{
    package = $displayName
    version = $releaseVersion
    action = $(if ($Uninstall) { 'uninstall' } elseif ($targetState -eq 'upgrade') { 'upgrade' } else { 'install' })
    timestamp = (Get-Date).ToString('o')
    gameRoot = $resolvedGameRoot
    gameExeSha256 = $setup.GameHash
    siderIniSha256Before = (Get-FileHash -Algorithm SHA256 -LiteralPath $setup.SiderIni).Hash
    canonicalLineBefore = $moduleState.Canonical.Count
    legacyLineBefore = $moduleState.Legacy.Count
    targetStateBefore = $targetState
}
[IO.File]::WriteAllText(
    (Join-Path $backup 'manifest.json'),
    ($manifest | ConvertTo-Json -Depth 3),
    [Text.UTF8Encoding]::new($false))

$backupModule = $null
if ($targetState -eq 'upgrade') {
    $backupModule = Join-Path $backup 'module.before'
    New-Item -ItemType Directory -Path $backupModule | Out-Null
    Copy-Item -LiteralPath (Join-Path $target $moduleLuaName) -Destination $backupModule
    Copy-Item -LiteralPath (Join-Path $target $moduleIniName) -Destination $backupModule
}

$createdTarget = $false
$updatedTarget = $false
$stage = Join-Path $modulesRoot (".$moduleFolderName.installing-$PID")
$upgradeStage = Join-Path $target (".$moduleLuaName.updating-$PID")
try {
    if ($Uninstall) {
        $patchedIni = Set-ModuleEntry $setup.IniFile.Text $moduleState $true
        Write-SiderIni $setup.SiderIni $patchedIni $setup.IniFile.Encoding
        $after = Get-TextFile $setup.SiderIni
        $afterState = Get-ModuleState $after.Text $true
        if ($afterState.Canonical.Count -ne 0 -or $afterState.Legacy.Count -ne 0) {
            throw 'Uninstall verification failed: an Injury Suppressor module line is still active.'
        }
        Write-Host "$displayName disabled successfully." -ForegroundColor Green
        Write-Host "Backup: $backup"
        Write-Host 'Dormant module files were retained; only the active sider.ini entry was removed.'
        exit 0
    }

    if ($targetState -eq 'absent') {
        if (Test-Path -LiteralPath $stage) { throw "Staging path already exists: $stage" }
        New-Item -ItemType Directory -Path $stage | Out-Null
        foreach ($name in $sourceHashes.Keys) {
            Copy-Item -LiteralPath (Join-Path $sourceDir $name) -Destination (Join-Path $stage $name)
            $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $stage $name)).Hash
            if ($actual -ne $sourceHashes[$name]) { throw "Staged file verification failed: $name" }
        }
        if ($legacyConfig) {
            Copy-Item -LiteralPath $legacyConfig -Destination (Join-Path $stage $moduleIniName) -Force
            Write-Host "Preserved legacy configuration from: $legacyConfig"
        }
        Move-Item -LiteralPath $stage -Destination $target
        $createdTarget = $true
    } elseif ($targetState -eq 'upgrade') {
        if (Test-Path -LiteralPath $upgradeStage) { throw "Upgrade staging path already exists: $upgradeStage" }
        Copy-Item -LiteralPath (Join-Path $sourceDir $moduleLuaName) -Destination $upgradeStage
        $stagedHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $upgradeStage).Hash
        if ($stagedHash -ne $sourceHashes[$moduleLuaName]) {
            throw "Upgrade staging verification failed: $moduleLuaName"
        }
        $updatedTarget = $true
        $replaceBackup = Join-Path $backupModule ($moduleLuaName + '.replace-backup')
        [IO.File]::Replace($upgradeStage, (Join-Path $target $moduleLuaName), $replaceBackup)
        if ((Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $target $moduleLuaName)).Hash -ne
                $sourceHashes[$moduleLuaName]) {
            throw "Upgraded file verification failed: $moduleLuaName"
        }
        Write-Host 'Upgraded the recognized release candidate and preserved its configuration.'
    }

    $patchedIni = Set-ModuleEntry $setup.IniFile.Text $moduleState $false
    Write-SiderIni $setup.SiderIni $patchedIni $setup.IniFile.Encoding
    $after = Get-TextFile $setup.SiderIni
    $afterState = Get-ModuleState $after.Text $false
    if ($afterState.Canonical.Count -ne 1 -or $afterState.Legacy.Count -ne 0) {
        throw 'Post-install sider.ini verification failed.'
    }
    if ((Get-TargetState $target) -notin @('exact', 'configured')) {
        throw 'Post-install module-file verification failed.'
    }

    Write-Host "$displayName $releaseVersion installed successfully." -ForegroundColor Green
    Write-Host "Game root: $resolvedGameRoot"
    Write-Host "Module: $target"
    Write-Host "Backup: $backup"
    Write-Host 'Fully restart Football Life. Cheat Engine is not required.'
} catch {
    $originalError = $_.Exception.Message
    $rollbackProblems = New-Object System.Collections.ArrayList
    $iniRestored = $false
    if (Test-Path -LiteralPath $backupIni -PathType Leaf) {
        try {
            [IO.File]::Copy($backupIni, $setup.SiderIni, $true)
            $iniRestored = $true
        } catch {
            [void]$rollbackProblems.Add("sider.ini restore failed: $($_.Exception.Message)")
        }
    }
    if ($createdTarget -and (Test-Path -LiteralPath $target -PathType Container)) {
        try {
            $resolvedTarget = (Resolve-Path -LiteralPath $target).Path
            if ([IO.Path]::GetDirectoryName($resolvedTarget) -ieq $modulesRoot -and
                [IO.Path]::GetFileName($resolvedTarget) -ieq $moduleFolderName) {
                Remove-Item -LiteralPath $resolvedTarget -Recurse -Force
            }
        } catch {
            [void]$rollbackProblems.Add("new target cleanup failed: $($_.Exception.Message)")
        }
    }
    if ($updatedTarget -and $backupModule) {
        try {
            $backupLua = Join-Path $backupModule $moduleLuaName
            if (-not (Test-Path -LiteralPath $backupLua -PathType Leaf)) {
                throw "Upgrade backup missing: $backupLua"
            }
            [IO.File]::Copy($backupLua, (Join-Path $target $moduleLuaName), $true)
        } catch {
            [void]$rollbackProblems.Add("upgraded module restore failed: $($_.Exception.Message)")
        }
    }
    if (Test-Path -LiteralPath $stage -PathType Container) {
        try {
            $resolvedStage = (Resolve-Path -LiteralPath $stage).Path
            if ([IO.Path]::GetDirectoryName($resolvedStage) -ieq $modulesRoot -and
                [IO.Path]::GetFileName($resolvedStage) -like ".$moduleFolderName.installing-*") {
                Remove-Item -LiteralPath $resolvedStage -Recurse -Force
            }
        } catch {
            [void]$rollbackProblems.Add("staging cleanup failed: $($_.Exception.Message)")
        }
    }
    if (Test-Path -LiteralPath $upgradeStage -PathType Leaf) {
        try {
            $resolvedUpgradeStage = (Resolve-Path -LiteralPath $upgradeStage).Path
            if ([IO.Path]::GetDirectoryName($resolvedUpgradeStage) -ieq $target -and
                [IO.Path]::GetFileName($resolvedUpgradeStage) -like ".$moduleLuaName.updating-*") {
                Remove-Item -LiteralPath $resolvedUpgradeStage -Force
            }
        } catch {
            [void]$rollbackProblems.Add("upgrade staging cleanup failed: $($_.Exception.Message)")
        }
    }
    $restoreStatus = if ($iniRestored) {
        "sider.ini restored from $backupIni."
    } else {
        'sider.ini restoration could not be verified.'
    }
    $rollbackStatus = if ($rollbackProblems.Count -gt 0) {
        ' Rollback warning(s): ' + ($rollbackProblems -join '; ')
    } else {
        ''
    }
    $action = if ($Uninstall) { 'Uninstall' } else { 'Installation' }
    throw "$action did not complete. $restoreStatus Original error: $originalError$rollbackStatus"
}

exit 0
