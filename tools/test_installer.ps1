#Requires -Version 5.1

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$KnownGoodGameRoot,

    [string]$PreviousModuleLua
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$publicRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$installer = Join-Path $publicRoot 'Install.ps1'
$uninstaller = Join-Path $publicRoot 'Uninstall.ps1'
$runRoot = Join-Path $publicRoot ('test-runs\installer-suite-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$canonicalLine = 'lua.module = "FL26-BAL-Injury-Suppressor\FL26-BAL-Injury-Suppressor.lua"'
$legacyLine = 'lua.module = ''BAL-Injury-Governor\BAL-Injury-Governor.lua'''

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "ASSERTION FAILED: $Message" }
}

function Get-BackupCount([string]$Fixture) {
    $root = Join-Path $Fixture 'SiderAddons\_mod_backups'
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { return 0 }
    return @(Get-ChildItem -LiteralPath $root -Directory).Count
}

function New-Fixture([string]$Name, [string]$SiderIniText, [string]$LegacyConfigText = $null) {
    $fixture = Join-Path $runRoot $Name
    $siderRoot = Join-Path $fixture 'SiderAddons'
    New-Item -ItemType Directory -Path (Join-Path $siderRoot 'modules') -Force | Out-Null

    $sourceExe = Join-Path $KnownGoodGameRoot 'FL_2026.exe'
    $targetExe = Join-Path $fixture 'FL_2026.exe'
    try {
        New-Item -ItemType HardLink -Path $targetExe -Target $sourceExe | Out-Null
    } catch {
        Copy-Item -LiteralPath $sourceExe -Destination $targetExe
    }

    Copy-Item -LiteralPath (Join-Path $KnownGoodGameRoot 'SiderAddons\sider.exe') -Destination $siderRoot
    Copy-Item -LiteralPath (Join-Path $KnownGoodGameRoot 'SiderAddons\sider.dll') -Destination $siderRoot
    [IO.File]::WriteAllText(
        (Join-Path $siderRoot 'sider.ini'),
        $SiderIniText,
        [Text.UTF8Encoding]::new($false))

    if ($null -ne $LegacyConfigText) {
        $legacyRoot = Join-Path $siderRoot 'modules\BAL-Injury-Governor'
        New-Item -ItemType Directory -Path $legacyRoot -Force | Out-Null
        [IO.File]::WriteAllText(
            (Join-Path $legacyRoot 'BAL-Injury-Governor.ini'),
            $LegacyConfigText,
            [Text.UTF8Encoding]::new($false))
    }
    return $fixture
}

function Invoke-Package([string]$Fixture, [bool]$Remove = $false) {
    $script = if ($Remove) { $uninstaller } else { $installer }
    $previousPreference = $ErrorActionPreference
    try {
        # Expected negative-path tests deliberately produce stderr and a
        # non-zero native exit code; do not turn that stderr into a terminating
        # error in this parent harness.
        $ErrorActionPreference = 'Continue'
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -GameRoot $Fixture -NoElevation 2>&1 | Out-Host
        return $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousPreference
    }
}

New-Item -ItemType Directory -Path $runRoot -Force | Out-Null

$baseSettings = @"
[sider]
exe.name = '\FL_2026.exe'
lua.enabled = 1
luajit.ext.enabled = 1
"@

$legacyConfig = @"
; customized legacy configuration
enabled = 0
pass_percent = 37
show_overlay = 0
"@

# Single-quoted legacy migration must preserve the user's INI exactly.
$migration = New-Fixture 'migration' ($baseSettings + "`r`n" + $legacyLine + "`r`n") $legacyConfig
Assert-True ((Invoke-Package $migration) -eq 0) 'legacy migration failed'
$migrationIni = Join-Path $migration 'SiderAddons\sider.ini'
$migrationText = [IO.File]::ReadAllText($migrationIni)
Assert-True ($migrationText.Contains($canonicalLine)) 'canonical line missing after migration'
Assert-True (-not $migrationText.Contains('BAL-Injury-Governor')) 'legacy line remained active after migration'
$newConfig = Join-Path $migration 'SiderAddons\modules\FL26-BAL-Injury-Suppressor\FL26-BAL-Injury-Suppressor.ini'
Assert-True ([IO.File]::ReadAllText($newConfig) -eq $legacyConfig) 'legacy configuration was not preserved'

# A configured install must remain idempotent.
$before = Get-BackupCount $migration
Assert-True ((Invoke-Package $migration) -eq 0) 'configured idempotent rerun failed'
Assert-True ((Get-BackupCount $migration) -eq $before) 'idempotent rerun created a backup'

# A recognized pre-release Lua build must upgrade atomically while preserving
# its user configuration. Supply the historical module explicitly so this
# local integration test does not embed obsolete runtime code in the repo.
if (-not [string]::IsNullOrWhiteSpace($PreviousModuleLua)) {
    $previous = (Resolve-Path -LiteralPath $PreviousModuleLua).Path
    $previousHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $previous).Hash
    $installerText = [IO.File]::ReadAllText($installer)
    Assert-True ($installerText.Contains($previousHash)) 'supplied previous Lua hash is not recognized by installer'

    $upgrade = New-Fixture 'recognized-upgrade' ($baseSettings + "`r`n" + $canonicalLine + "`r`n")
    $upgradeTarget = Join-Path $upgrade 'SiderAddons\modules\FL26-BAL-Injury-Suppressor'
    New-Item -ItemType Directory -Path $upgradeTarget -Force | Out-Null
    Copy-Item -LiteralPath $previous -Destination (Join-Path $upgradeTarget 'FL26-BAL-Injury-Suppressor.lua')
    [IO.File]::WriteAllText(
        (Join-Path $upgradeTarget 'FL26-BAL-Injury-Suppressor.ini'),
        $legacyConfig,
        [Text.UTF8Encoding]::new($false))

    Assert-True ((Invoke-Package $upgrade) -eq 0) 'recognized previous build did not upgrade'
    $currentSource = Join-Path $publicRoot 'modules\FL26-BAL-Injury-Suppressor\FL26-BAL-Injury-Suppressor.lua'
    $installedLua = Join-Path $upgradeTarget 'FL26-BAL-Injury-Suppressor.lua'
    Assert-True (
        (Get-FileHash -Algorithm SHA256 -LiteralPath $installedLua).Hash -eq
        (Get-FileHash -Algorithm SHA256 -LiteralPath $currentSource).Hash
    ) 'upgrade did not install the current Lua'
    Assert-True (
        [IO.File]::ReadAllText((Join-Path $upgradeTarget 'FL26-BAL-Injury-Suppressor.ini')) -eq $legacyConfig
    ) 'upgrade did not preserve the configuration'

    $upgradeBackups = @(Get-ChildItem -LiteralPath (Join-Path $upgrade 'SiderAddons\_mod_backups') -Directory)
    Assert-True ($upgradeBackups.Count -eq 1) 'upgrade did not create exactly one backup'
    $backedUpLua = Join-Path $upgradeBackups[0].FullName 'module.before\FL26-BAL-Injury-Suppressor.lua'
    Assert-True ((Get-FileHash -Algorithm SHA256 -LiteralPath $backedUpLua).Hash -eq $previousHash) 'upgrade backup does not contain the previous Lua'

    $before = Get-BackupCount $upgrade
    Assert-True ((Invoke-Package $upgrade) -eq 0) 'upgraded idempotent rerun failed'
    Assert-True ((Get-BackupCount $upgrade) -eq $before) 'upgraded idempotent rerun created a backup'
}

# Unquoted canonical syntax must be recognized by the uninstaller wrapper.
$migrationText = [IO.File]::ReadAllText($migrationIni)
$migrationText = $migrationText.Replace(
    $canonicalLine,
    'lua.module = FL26-BAL-Injury-Suppressor\FL26-BAL-Injury-Suppressor.lua')
[IO.File]::WriteAllText($migrationIni, $migrationText, [Text.UTF8Encoding]::new($false))
Assert-True ((Invoke-Package $migration $true) -eq 0) 'unquoted canonical uninstall failed'
Assert-True (-not ([IO.File]::ReadAllText($migrationIni).Contains('FL26-BAL-Injury-Suppressor'))) 'canonical line remained after uninstall'

# Re-enable the retained, user-configured target.
Assert-True ((Invoke-Package $migration) -eq 0) 'configured dormant re-enable failed'

# Install must reject canonical + legacy conflict before creating a backup.
$savedMigrationText = [IO.File]::ReadAllText($migrationIni)
[IO.File]::AppendAllText($migrationIni, "`r`n$legacyLine`r`n", [Text.UTF8Encoding]::new($false))
$before = Get-BackupCount $migration
Assert-True ((Invoke-Package $migration) -ne 0) 'conflicting install unexpectedly succeeded'
Assert-True ((Get-BackupCount $migration) -eq $before) 'conflicting install created a backup'
[IO.File]::WriteAllText($migrationIni, $savedMigrationText, [Text.UTF8Encoding]::new($false))

# Uninstall must recover and remove duplicate known entries.
[IO.File]::AppendAllText($migrationIni, "`r`n$canonicalLine`r`n", [Text.UTF8Encoding]::new($false))
Assert-True ((Invoke-Package $migration $true) -eq 0) 'duplicate-entry uninstall failed'
Assert-True (-not ([IO.File]::ReadAllText($migrationIni).Contains('FL26-BAL-Injury-Suppressor'))) 'duplicate entries remained after uninstall'

# A canonical-looking line outside [sider] must not count as active.
$sectionFixture = New-Fixture 'section-scope' ($baseSettings + "`r`n[other]`r`n$canonicalLine`r`n")
Assert-True ((Invoke-Package $sectionFixture) -eq 0) 'section-scoped fresh install failed'
$sectionIni = Join-Path $sectionFixture 'SiderAddons\sider.ini'
$sectionText = [IO.File]::ReadAllText($sectionIni)
$occurrences = ([regex]::Matches($sectionText, [regex]::Escape('FL26-BAL-Injury-Suppressor'))).Count
Assert-True ($occurrences -eq 4) 'expected one active and one ignored canonical path occurrence'
$before = Get-BackupCount $sectionFixture
Assert-True ((Invoke-Package $sectionFixture) -eq 0) 'section-scoped idempotent rerun failed'
Assert-True ((Get-BackupCount $sectionFixture) -eq $before) 'section-scoped idempotent rerun created a backup'

# Uninstall must still work after Sider settings/components drift.
$sectionText = [IO.File]::ReadAllText($sectionIni).Replace('lua.enabled = 1', 'lua.enabled = 0')
[IO.File]::WriteAllText($sectionIni, $sectionText, [Text.UTF8Encoding]::new($false))
Remove-Item -LiteralPath (Join-Path $sectionFixture 'SiderAddons\sider.dll') -Force
Assert-True ((Invoke-Package $sectionFixture $true) -eq 0) 'drifted-setup uninstall failed'

# An unknown executable must fail before the installer creates a backup or
# writes a module folder. Removing this fixture's hard link does not affect the
# known-good source executable.
$unsupported = New-Fixture 'unsupported-executable' $baseSettings
$unsupportedExe = Join-Path $unsupported 'FL_2026.exe'
Remove-Item -LiteralPath $unsupportedExe -Force
[IO.File]::WriteAllBytes($unsupportedExe, [byte[]](0x46, 0x4C, 0x32, 0x36))
Assert-True ((Invoke-Package $unsupported) -ne 0) 'unsupported executable unexpectedly installed'
Assert-True ((Get-BackupCount $unsupported) -eq 0) 'unsupported executable created a backup'
Assert-True (-not (Test-Path -LiteralPath (Join-Path $unsupported 'SiderAddons\modules\FL26-BAL-Injury-Suppressor'))) 'unsupported executable created a module folder'

Write-Host "Installer integration suite passed: $runRoot" -ForegroundColor Green
