$ErrorActionPreference = 'Stop'
$parseErrors = $null
$tokens = $null
[System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $PSScriptRoot '..\Build.ps1'), [ref]$tokens, [ref]$parseErrors) | Out-Null
if ($parseErrors.Count -gt 0) { throw "Syntaxe Build.ps1 invalide : $($parseErrors -join '; ')" }

. (Join-Path $PSScriptRoot '..\network\configure_nakama.ps1')
$directory = Join-Path ([IO.Path]::GetTempPath()) ('nakama-config-test-' + [guid]::NewGuid().ToString('N'))
$config = Join-Path $directory 'config.txt'
$keyFile = Join-Path $directory 'client.txt'
New-Item -ItemType Directory -Path $directory | Out-Null
try {
    if (Initialize-NakamaClientKey -KeyFile $keyFile -ConfigPath $config) { throw 'Clé absente non détectée.' }

    [IO.File]::WriteAllText($config, "# Client key`nNAKAMA_SERVER_KEY='fixture-key'`n")
    if (-not (Initialize-NakamaClientKey -KeyFile $keyFile -ConfigPath $config) -or
            [IO.File]::ReadAllText($keyFile) -ne 'fixture-key') { throw 'Lecture de la configuration incorrecte.' }

    if (-not (Initialize-NakamaClientKey -KeyFile $keyFile -ConfigPath $config -EnvironmentKey 'env-key') -or
            [IO.File]::ReadAllText($keyFile) -ne 'env-key') { throw 'Priorité de la variable incorrecte.' }

    Remove-Item -LiteralPath $config
    if (-not (Initialize-NakamaClientKey -KeyFile $keyFile -ConfigPath $config) -or
            [IO.File]::ReadAllText($keyFile) -ne 'env-key') { throw 'Clé existante non conservée.' }

    [IO.File]::WriteAllText($config, "NAKAMA_SERVER_KEY='invalid`"`n")
    $rejected = $false
    try {
        Initialize-NakamaClientKey -KeyFile $keyFile -ConfigPath $config | Out-Null
    } catch {
        $rejected = $true
    }
    if (-not $rejected -or [IO.File]::ReadAllText($keyFile) -ne 'env-key') {
        throw 'Configuration invalide non rejetée.'
    }

    [IO.File]::WriteAllText($config, "NAKAMA_SERVER_KEY=one`nNAKAMA_SERVER_KEY=two`n")
    $rejected = $false
    try {
        Initialize-NakamaClientKey -KeyFile $keyFile -ConfigPath $config | Out-Null
    } catch {
        $rejected = $true
    }
    if (-not $rejected) { throw 'Clé en double non rejetée.' }

    [IO.File]::WriteAllText($config, "export NAKAMA_SERVER_KEY=`"fixture-key`" # comment`n")
    if (-not (Initialize-NakamaClientKey -KeyFile $keyFile -ConfigPath $config) -or
            [IO.File]::ReadAllText($keyFile) -ne 'fixture-key') { throw 'Lecture du dotenv incorrecte.' }
    Write-Output 'OK - configuration de la clé client Nakama'
} finally {
    if (Test-Path -LiteralPath $config) { Remove-Item -LiteralPath $config }
    if (Test-Path -LiteralPath $keyFile) { Remove-Item -LiteralPath $keyFile }
    Remove-Item -LiteralPath $directory
}
