#requires -Version 7.0
$ErrorActionPreference = 'Stop'
$path = 'dfl/plugins/battle_reports'
$source = Join-Path $PSScriptRoot $path
$version = (Get-Content -LiteralPath "$source/plugin.json" -Raw | ConvertFrom-Json).version
$dest = Join-Path $PSScriptRoot 'archive'
$release = "BattleReports-v$version"
$stage = Join-Path $dest ([guid]::NewGuid().ToString())
try {
    $plugin = New-Item -ItemType Directory -Path "$stage/$path" -Force
    foreach ($file in 'plugin.json','main.gd','capture.gd','battle.gd','wire.gd','events.gd','channel.gd') {
        Copy-Item -LiteralPath "$source/$file" -Destination $plugin.FullName
    }
    node "$PSScriptRoot/pack-viewer.mjs" "$stage/BattleReports.html"
    if ($LASTEXITCODE) { throw 'Cannot build offline viewer' }
    [IO.Compression.ZipFile]::CreateFromDirectory($stage,"$stage.zip")
    Move-Item -LiteralPath "$stage/BattleReports.html" -Destination "$dest/BattleReports.html" -Force
    Move-Item -LiteralPath "$stage.zip" -Destination "$dest/$release.zip" -Force
    Get-FileHash -LiteralPath "$dest/$release.zip" | Format-List
} finally {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
