[CmdletBinding()]
param(
    [string]$Godot = (Join-Path $PSScriptRoot '.tools\Godot_v4.5.1-stable_win64_console.exe'),
    [switch]$Export
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
    if ($PSBoundParameters.ContainsKey('Godot')) {
        $Godot = (Get-Command $Godot -CommandType Application -ErrorAction Stop).Source
    } else {
        $Godot = (Get-Command godot -CommandType Application -ErrorAction Stop).Source
    }
}

function Invoke-ProjectGodot {
    param([string[]]$Arguments)
    $log = & $Godot --headless --path $PSScriptRoot @Arguments 2>&1
    $code = $LASTEXITCODE
    $log | Where-Object { $_ -notmatch '^\[' } | Write-Output
    if ($code -ne 0 -or ($log -match '(^| )ERROR:')) {
        throw "Echec de Godot ($code) $($Arguments -join ' ')"
    }
}

Invoke-ProjectGodot -Arguments @('--import')
foreach ($suite in @('items', 'combat', 'store', 'inventory', 'game')) {
    Write-Output "Test $suite"
    Invoke-ProjectGodot -Arguments @('--script', "res://tests/$suite.gd")
}

if ($Export) {
    $out = Join-Path $PSScriptRoot 'builds'
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    New-Item -ItemType File -Force -Path (Join-Path $out '.gdignore') | Out-Null
    Invoke-ProjectGodot -Arguments @('--export-release', 'Windows Desktop')
    Get-Item -LiteralPath (Join-Path $out 'BladesAndSorceryVII.exe')
}
