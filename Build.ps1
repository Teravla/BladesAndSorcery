[CmdletBinding()]
param(
    [string]$Godot,
    [string]$Python = 'python',
    [switch]$Export,
    [switch]$Help,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$RemainingArguments
)

if ($Help) {
    Write-Output @'
Usage: .\Build.ps1 [-Export] [-Godot <chemin>] [-Python <chemin>]
    .\Build.ps1 -Help

Valide les fichiers XML, importe les ressources et execute les tests Godot, y compris multijoueur.

  -Export           Construit l'executable Windows apres les verifications.
    -Godot <chemin>   Utilise le binaire Godot indique.
  -Python <chemin>  Utilise l'interpreteur Python indique (defaut : python).
    -Help             Affiche cette aide sans executer les verifications.

Prerequis : Python avec le paquet xmlschema.
Godot 4.5.1 est installe dans tools si necessaire sous Windows ou Linux x86-64.
'@
    return
}

if ($RemainingArguments) {
    throw "Arguments inconnus : $($RemainingArguments -join ' ')"
}

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'network\configure_nakama.ps1')
$clientKeyReady = Initialize-NakamaClientKey `
    -KeyFile (Join-Path $PSScriptRoot 'network\nakama_client.txt') `
    -ConfigPath (Join-Path $PSScriptRoot '.env') `
    -EnvironmentKey ([string]$env:NAKAMA_SERVER_KEY)
if ($Export -and -not $clientKeyReady) {
    throw 'Cle client Nakama manquante : configurer NAKAMA_SERVER_KEY dans la variable d''environnement ou .env avant export.'
}
& (Join-Path $PSScriptRoot 'tests\nakama_client_config.ps1')

Write-Output 'Validation XML des modeles (XSD 1.1) et des traductions'
& $Python -m unittest discover -s (Join-Path $PSScriptRoot 'tests') -p 'test_model_schemas.py' `
    -k 'test_all_models_validate' -k 'test_language_xml_well_formed'
if ($LASTEXITCODE -ne 0) {
    throw "Validation XML echouee (code $LASTEXITCODE). Consulter les erreurs ci-dessus et verifier que xmlschema est installe."
}

if ($PSBoundParameters.ContainsKey('Godot')) {
    if (-not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
        $Godot = (Get-Command $Godot -CommandType Application -ErrorAction Stop).Source
    }
} else {
    $platform = [System.Runtime.InteropServices.RuntimeInformation]
    $windows = $platform::IsOSPlatform([System.Runtime.InteropServices.OSPlatform]::Windows)
    $linux = $platform::IsOSPlatform([System.Runtime.InteropServices.OSPlatform]::Linux)
    $tools = Join-Path $PSScriptRoot 'tools'
    $x64 = $platform::OSArchitecture.ToString() -eq 'X64'
    $binary = if ($windows -and $x64) { 'Godot_v4.5.1-stable_win64_console.exe' } elseif ($linux -and $x64) { 'Godot_v4.5.1-stable_linux.x86_64' } else { '' }
    $localGodot = if ($binary) { Join-Path $tools $binary } else { '' }
    $legacyGodot = Join-Path $PSScriptRoot '.tools\Godot_v4.5.1-stable_win64_console.exe'
    if ($localGodot -and (Test-Path -LiteralPath $localGodot -PathType Leaf)) {
        $Godot = $localGodot
    } elseif ($windows -and (Test-Path -LiteralPath $legacyGodot -PathType Leaf)) {
        $Godot = $legacyGodot
    } else {
        $installed = Get-Command godot, godot4 -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($installed) {
            $Godot = $installed.Source
        } else {
            if (-not $binary) {
                throw 'Installation automatique disponible uniquement sous Windows et Linux x86-64. Utiliser -Godot pour indiquer un binaire.'
            }
            $archive = if ($windows) { 'Godot_v4.5.1-stable_win64.exe.zip' } else { 'Godot_v4.5.1-stable_linux.x86_64.zip' }
            $checksum = if ($windows) { 'defccc78669e644861b4247626b01ae362cd9f23975edf19c8bfd2eb1f6a1783' } else { '02ec53d1cc7dbb9cc6355393c61b9ab43d1244751a124f10248a4802830788cd' }
            $url = "https://github.com/godotengine/godot-builds/releases/download/4.5.1-stable/$archive"
            $temporary = Join-Path ([System.IO.Path]::GetTempPath()) ('godot-install-' + [guid]::NewGuid().ToString('N'))
            try {
                New-Item -ItemType Directory -Path $temporary | Out-Null
                $zip = Join-Path $temporary $archive
                Write-Output "Telechargement de Godot 4.5.1 : $url"
                Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -TimeoutSec 300
                if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $checksum) {
                    throw 'Archive Godot invalide : empreinte SHA-256 incorrecte.'
                }
                Expand-Archive -LiteralPath $zip -DestinationPath $temporary
                New-Item -ItemType Directory -Force -Path $tools | Out-Null
                $ignore = Join-Path $tools '.gdignore'
                if (-not (Test-Path -LiteralPath $ignore)) { New-Item -ItemType File -Path $ignore | Out-Null }
                $binaries = if ($windows) { @('Godot_v4.5.1-stable_win64.exe', $binary) } else { @($binary) }
                foreach ($name in $binaries) {
                    $source = Join-Path $temporary $name
                    $destination = Join-Path $tools $name
                    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Archive Godot invalide : $name absent." }
                    if (-not (Test-Path -LiteralPath $destination)) { Copy-Item -LiteralPath $source -Destination $destination }
                }
                if ($linux) {
                    & chmod +x $localGodot
                    if ($LASTEXITCODE -ne 0) { throw 'Impossible de rendre Godot executable.' }
                }
                $Godot = $localGodot
            } finally {
                if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Recurse -Force }
            }
        }
    }
}

function Invoke-ProjectGodot {
    param([string[]]$Arguments)
    $previousEncoding = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        $log = & $Godot --headless --path $PSScriptRoot @Arguments 2>&1
        $code = $LASTEXITCODE
    } finally {
        [Console]::OutputEncoding = $previousEncoding
    }
    $log | Where-Object { $_ -notmatch '^\[' } | Write-Output
    if ($code -ne 0 -or ($log -match '(^| )ERROR:')) {
        throw "Echec de Godot ($code) $($Arguments -join ' ')"
    }
}

Invoke-ProjectGodot -Arguments @('--import')
foreach ($suite in @('items', 'combat', 'store', 'inventory', 'game', 'multiplayer_only', 'coop', 'accounts', 'server_rules',
        'v3_models', 'v3_combat', 'expedition_v3', 'v3_ui', 'nakama_v3_relay', 'nakama_client_key',
        'character_uids', 'dungeons', 'nakama_storage_format', 'itch_auth')) {
    Write-Output "Test $suite"
    Invoke-ProjectGodot -Arguments @('--script', "res://tests/$suite.gd")
}

$probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
$probe.Start()
$port = $probe.LocalEndpoint.Port
$probe.Stop()
$data = Join-Path $PSScriptRoot ('.godot\test-online-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $data -ErrorAction Stop | Out-Null
$stdout = Join-Path $data 'server.stdout.log'
$stderr = Join-Path $data 'server.stderr.log'
$arguments = @('--headless', '--path', "`"$PSScriptRoot`"", '--script', 'res://network/server.gd',
    '--', "--port=$port", "`"--data=$data`"")
$server = Start-Process -FilePath $Godot -ArgumentList $arguments -PassThru -NoNewWindow `
    -RedirectStandardOutput $stdout -RedirectStandardError $stderr
try {
    $ready = $false
    for ($attempt = 0; $attempt -lt 100 -and -not $ready; $attempt++) {
        if ($server.HasExited) { throw "Le serveur de test s’est arrêté avant de démarrer." }
        $client = [System.Net.Sockets.TcpClient]::new()
        try {
            $client.Connect([System.Net.IPAddress]::Loopback, $port)
            $ready = $true
        } catch [System.Management.Automation.MethodInvocationException] {
            if ($_.Exception.InnerException -isnot [System.Net.Sockets.SocketException]) { throw }
            Start-Sleep -Milliseconds 100
        } finally {
            $client.Dispose()
        }
    }
    if (-not $ready) { throw 'Le serveur de test ne répond pas.' }
    Write-Output 'Test online'
    Invoke-ProjectGodot -Arguments @('--script', 'res://tests/online.gd', '--', "--url=ws://127.0.0.1:$port")
} finally {
    if (-not $server.HasExited) { Stop-Process -Id $server.Id }
    $server.WaitForExit()
    if (Test-Path -LiteralPath $stderr) {
        $errors = Get-Content -LiteralPath $stderr
        if ($errors) { $errors | Write-Output }
        if ($errors -match '(^| )ERROR:') { throw 'Echec du serveur de test.' }
    }
    if ((Get-Content -LiteralPath $stdout) -match '(^| )ERROR:') {
        Get-Content -LiteralPath $stdout | Write-Output
        throw 'Echec du serveur de test.'
    }
}

if ($Export) {
    $out = Join-Path $PSScriptRoot 'builds'
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    New-Item -ItemType File -Force -Path (Join-Path $out '.gdignore') | Out-Null
    Invoke-ProjectGodot -Arguments @('--export-release', 'Windows Desktop')
    Get-Item -LiteralPath (Join-Path $out 'BladesAndSorceryVII.exe')
}
