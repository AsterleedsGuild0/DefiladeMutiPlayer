param([Parameter(Mandatory)][string]$Loader)
$ErrorActionPreference = 'Stop'
$path = Join-Path $Loader 'games.json'
$games = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
$builds = [ordered]@{
    '259065065-7501643356-c66472fd7fd0d08f' = 'v0.1.280, build 27745522'
    '259065065-7501791964-eee0f7231a5b1f40' = 'v0.1.281, build 27745943'
}
$changed = $false
foreach ($fingerprint in $builds.Keys) {
    if (!$games.PSObject.Properties[$fingerprint]) {
        $games | Add-Member -NotePropertyName $fingerprint -NotePropertyValue $builds[$fingerprint]
        $changed = $true
    }
}
if ($changed) {
    [IO.File]::WriteAllText($path, ($games | ConvertTo-Json))
}

# Keep tested build names in DFL's log, but allow later Steam updates.
$marker = Join-Path $Loader 'ANY_VERSION'
if (!(Test-Path -LiteralPath $marker)) {
    New-Item -ItemType File -Path $marker | Out-Null
}
