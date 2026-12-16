[CmdletBinding()]
param(
    [string]$Godot = (Join-Path $PSScriptRoot '.tools\Godot_v4.5.1-stable_win64_console.exe'),
    [switch]$Export,
    [switch]$Online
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

if ($Export) {
    $out = Join-Path $PSScriptRoot 'builds'
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    New-Item -ItemType File -Force -Path (Join-Path $out '.gdignore') | Out-Null
    Invoke-ProjectGodot -Arguments @('--export-release', 'Windows Desktop')
    Get-Item -LiteralPath (Join-Path $out 'BladesAndSorceryVII.exe')
}
