#Requires -Version 5.1

[CmdletBinding()]
param(
    [string]$GameRoot,
    [switch]$NoElevation
)

$installer = Join-Path $PSScriptRoot 'Install.ps1'
if (-not (Test-Path -LiteralPath $installer -PathType Leaf)) {
    throw "Install.ps1 was not found beside this uninstaller: $installer"
}

$parameters = @{ Uninstall = $true }
if (-not [string]::IsNullOrWhiteSpace($GameRoot)) { $parameters.GameRoot = $GameRoot }
if ($NoElevation) { $parameters.NoElevation = $true }
& $installer @parameters
if ($null -eq $LASTEXITCODE) { exit $(if ($?) { 0 } else { 1 }) }
exit $LASTEXITCODE
