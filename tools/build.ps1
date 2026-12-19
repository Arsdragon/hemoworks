#Requires -Version 5.1
<#
.SYNOPSIS
    Builds the Windows release of HEMOWORKS into build/windows/HEMOWORKS.exe.

.DESCRIPTION
    Imports project assets, exports the "Windows Desktop" preset from
    export_presets.cfg and prints the resulting executable size.
    Exits with a non-zero code when any step fails.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools/build.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools/build.ps1 -DebugBuild
#>
param(
    # Built from $env:USERPROFILE so the script stays ASCII-only and works without a BOM.
    [string]$Godot = (Join-Path $env:USERPROFILE "tools\godot\Godot_v4.7.2-stable_win64_console.exe"),
    [string]$Preset = "Windows Desktop",
    [string]$OutExe = "build/windows/HEMOWORKS.exe",
    [switch]$DebugBuild
)

$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
$outPath = Join-Path $root $OutExe
$outDir = Split-Path -Parent $outPath

function Fail([string]$Message) {
    Write-Host ""
    Write-Host "BUILD FAILED: $Message" -ForegroundColor Red
    exit 1
}

if (-not (Test-Path -LiteralPath $Godot)) {
    Fail "Godot executable not found: $Godot"
}

Push-Location $root
try {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null

    Write-Host "[1/3] Importing project assets..."
    & $Godot --headless --path . --import
    if ($LASTEXITCODE -ne 0) {
        Fail "asset import failed with exit code $LASTEXITCODE"
    }

    $exportMode = if ($DebugBuild) { "--export-debug" } else { "--export-release" }
    Write-Host "[2/3] Exporting preset '$Preset' ($exportMode)..."
    & $Godot --headless --path . $exportMode $Preset $OutExe
    if ($LASTEXITCODE -ne 0) {
        Fail "export failed with exit code $LASTEXITCODE"
    }
    if (-not (Test-Path -LiteralPath $outPath)) {
        Fail "export reported success but $OutExe was not created"
    }

    $file = Get-Item -LiteralPath $outPath
    $sizeMb = [math]::Round($file.Length / 1MB, 2)
    Write-Host "[3/3] Built $OutExe"
    Write-Host ("      Size: {0:N0} bytes ({1} MB)" -f $file.Length, $sizeMb)
    Write-Host "      Full path: $($file.FullName)"
}
catch {
    Fail $_.Exception.Message
}
finally {
    Pop-Location
}
