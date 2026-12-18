[CmdletBinding()]
param(
    [string]$Godot = (Join-Path $PSScriptRoot '.tools\Godot_v4.5.1-stable_win64_console.exe'),
    [switch]$Export,
    [switch]$Sign,
    [switch]$TestSign,
    [string]$Thumbprint = $env:BAS7_SIGN_THUMBPRINT,
    [switch]$Online,
    [switch]$Nakama
)

$ErrorActionPreference = 'Stop'
if ($TestSign -and $Sign) { throw 'Choisir -Sign ou -TestSign.' }
$signedExport = $Sign -or $TestSign -or ($Export -and $Thumbprint)
if ($signedExport) {
    $Export = $true
    if (-not $TestSign) {
        $Thumbprint = "$Thumbprint" -replace '\s', ''
        if ($Thumbprint -notmatch '^[0-9a-f]{40}$') {
            throw 'Signature impossible : renseigner BAS7_SIGN_THUMBPRINT ou -Thumbprint (certificat de signature de code).'
        }
        $cert = Get-ChildItem Cert:\CurrentUser\My,Cert:\LocalMachine\My -CodeSigningCert |
            Where-Object { $_.Thumbprint -eq $Thumbprint -and $_.HasPrivateKey } | Select-Object -First 1
        if (-not $cert -or $cert.Subject -eq $cert.Issuer -or -not $cert.Verify()) {
            throw 'Certificat absent, sans cle privee ou non approuve. Aucun export de distribution.'
        }
    }
    $sdk = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    $signTool = Get-ChildItem -Path "$sdk\*\x64\signtool.exe" -File -ErrorAction SilentlyContinue |
        Sort-Object { [version]$_.Directory.Parent.Name } -Descending |
        Select-Object -First 1 -ExpandProperty FullName
    if (-not $signTool) { throw 'Installer SignTool avec le SDK Windows 10 ou 11.' }
}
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

# Only the Nakama client key belongs in the game. Never export the server config.
$clientKey = $env:NAKAMA_SERVER_KEY
$config = Join-Path $PSScriptRoot '.env'
$keyFile = Join-Path $PSScriptRoot 'network/nakama_client.txt'
if (-not $clientKey -and (Test-Path -LiteralPath $config)) {
    foreach ($line in Get-Content -LiteralPath $config) {
        if ($line -match '^\s*server_key:\s*["'']?([a-zA-Z0-9._+/=-]+)["'']?\s*$') {
            $clientKey = $Matches[1]
            break
        }
    }
}
if ($clientKey) {
    [IO.File]::WriteAllText($keyFile, $clientKey.Trim(), [Text.UTF8Encoding]::new($false))
} elseif (($Export -or $Nakama) -and -not (Test-Path -LiteralPath $keyFile)) {
    throw 'Configurer NAKAMA_SERVER_KEY avant le test ou export.'
}

Invoke-ProjectGodot -Arguments @('--import')
foreach ($suite in @('items', 'combat', 'store', 'inventory', 'game', 'coop', 'accounts', 'server_rules')) {
    Write-Output "Test $suite"
    Invoke-ProjectGodot -Arguments @('--script', "res://tests/$suite.gd")
}

if ($Online) {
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
}

if ($Nakama) {
    Invoke-ProjectGodot -Arguments @('--script', 'res://tests/nakama.gd')
}

if ($Export) {
    $out = Join-Path $PSScriptRoot 'builds'
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    New-Item -ItemType File -Force -Path (Join-Path $out '.gdignore') | Out-Null
    if (-not $signedExport) {
        Invoke-ProjectGodot -Arguments @('--export-release', 'Windows Desktop')
        Get-Item -LiteralPath (Join-Path $out 'BladesAndSorceryVII.exe')
        return
    }

    # Godot 4.5 : le PCK doit rester separe du fichier PE signe.
    $name = if ($TestSign) { 'BladesAndSorceryVII-test-autosigne' } else { 'BladesAndSorceryVII-Windows' }
    $stage = Join-Path $PSScriptRoot ('.godot\signature-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage | Out-Null
    $exe = Join-Path $stage 'BladesAndSorceryVII.exe'
    $pck = Join-Path $stage 'BladesAndSorceryVII.pck'
    $testCertificate = $null
    try {
        Invoke-ProjectGodot -Arguments @('--export-release', 'Windows Distribution', $exe)
        if (-not (Test-Path -LiteralPath $pck -PathType Leaf)) { throw 'PCK manquant.' }
        if ($TestSign) {
            $testCertificate = New-SelfSignedCertificate -Subject 'CN=Blades and Sorcery VII - TEST ONLY' `
                -Type CodeSigningCert -CertStoreLocation Cert:\CurrentUser\My -KeyExportPolicy NonExportable `
                -NotAfter (Get-Date).AddDays(7) -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256
            $cert = $testCertificate
        }
        $storeArgs = @()
        if ($cert.PSParentPath -like '*LocalMachine\My') { $storeArgs += '/sm' }
        & $signTool sign @storeArgs /sha1 $cert.Thumbprint /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 $exe
        if ($LASTEXITCODE -ne 0) { throw 'Echec de signature ou horodatage.' }
        $signature = Get-AuthenticodeSignature -LiteralPath $exe
        if ($signature.SignerCertificate.Thumbprint -ne $cert.Thumbprint -or -not $signature.TimeStamperCertificate) {
            throw 'Signataire incorrect ou horodatage absent.'
        }
        if ($TestSign) {
            Write-Warning 'TEST UNIQUEMENT : certificat autosigne non reconnu par Smart App Control.'
        } else {
            & $signTool verify /pa /tw $exe
            if ($LASTEXITCODE -ne 0 -or $signature.Status -ne 'Valid') { throw 'Signature non valide.' }
        }
        $zip = Join-Path $out "$name.zip"
        Compress-Archive -LiteralPath $exe,$pck -DestinationPath (Join-Path $stage "$name.zip")
        Move-Item -LiteralPath (Join-Path $stage "$name.zip") -Destination $zip -Force
        Get-FileHash -LiteralPath $zip -Algorithm SHA256
    } finally {
        if ($testCertificate) {
            Remove-Item -LiteralPath ("Cert:\CurrentUser\My\" + $testCertificate.Thumbprint) -DeleteKey -Force
        }
        Remove-Item -LiteralPath $exe,$pck,(Join-Path $stage "$name.zip") -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $stage -ErrorAction SilentlyContinue
    }
}
