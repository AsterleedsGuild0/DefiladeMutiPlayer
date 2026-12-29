param([Parameter(Mandatory)][string]$Loader)
$ErrorActionPreference = 'Stop'
$path = Join-Path $Loader 'games.json'
$games = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
$fingerprint = '259065065-7501643356-c66472fd7fd0d08f'
if (!$games.PSObject.Properties[$fingerprint]) {
    $games | Add-Member -NotePropertyName $fingerprint -NotePropertyValue 'v0.1.280, build 27745522'
    [IO.File]::WriteAllText($path, ($games | ConvertTo-Json))
}
