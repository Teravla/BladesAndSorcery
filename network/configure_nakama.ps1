function Initialize-NakamaClientKey {
    param(
        [Parameter(Mandatory)][string]$KeyFile,
        [Parameter(Mandatory)][string]$ConfigPath,
        [AllowEmptyString()][string]$EnvironmentKey = ''
    )

    $key = $EnvironmentKey.Trim()
    if (-not $key -and (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
        $entries = @(Get-Content -LiteralPath $ConfigPath -Encoding UTF8 |
            Where-Object { $_ -cmatch '^\s*(?:export\s+)?NAKAMA_SERVER_KEY\s*=' })
        if ($entries.Count -gt 1) {
            throw 'Plusieurs entrées NAKAMA_SERVER_KEY dans .env.'
        }
        if ($entries.Count -eq 1) {
            if ($entries[0] -cnotmatch '^\s*(?:export\s+)?NAKAMA_SERVER_KEY=(?:"([a-zA-Z0-9._+/=-]+)"|''([a-zA-Z0-9._+/=-]+)''|([a-zA-Z0-9._+/=-]+))(?:\s+#.*|\s*)$') {
                throw 'Entrée NAKAMA_SERVER_KEY invalide dans .env.'
            }
            $key = if ($Matches[1]) { $Matches[1] } elseif ($Matches[2]) { $Matches[2] } else { $Matches[3] }
        }
    }

    if ($key) {
        if ($key -notmatch '^[a-zA-Z0-9._+/=-]+$') {
            throw 'NAKAMA_SERVER_KEY contient des caractères non pris en charge.'
        }
        [IO.File]::WriteAllText($KeyFile, $key, [Text.UTF8Encoding]::new($false))
        return $true
    }
    if (Test-Path -LiteralPath $KeyFile -PathType Leaf) {
        return -not [string]::IsNullOrWhiteSpace([IO.File]::ReadAllText($KeyFile))
    }
    return $false
}
