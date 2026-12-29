#requires -Version 7.0
$ErrorActionPreference = 'Stop'
$rev = '1e32ee15feaec4dc143664135f4a7bb984679136'
$dll = 'libgodotsteam.windows.template_release.x86_64.dll'
$hash = '55F0291CB5DB3ACDF8F57B837BF2332F3E26AF5407CF5812D0FA62BDABD56EE7'
$version = (Get-Content "$PSScriptRoot/dynamic_teams/plugin.json" -Raw | ConvertFrom-Json).version
$zip = Join-Path $PSScriptRoot "DefiladeMultiPlayer-v$version.zip"
$tmp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$stage = "$tmp/package"
try {
    git clone -q --no-checkout https://github.com/Tr-st-n/T-Defilade-Mods.git "$tmp/upstream"
    if ($LASTEXITCODE) { throw 'DFL download failed' }
    git -C "$tmp/upstream" -c core.autocrlf=false checkout -q $rev -- packages/core/files
    if ($LASTEXITCODE) { throw 'DFL checkout failed' }
    $files = "$tmp/upstream/packages/core/files"
    if ((Get-FileHash "$files/$dll").Hash -ne $hash) { throw 'Unexpected DLL' }
    New-Item -ItemType Directory "$stage/dfl/plugins/dynamic_teams" -Force | Out-Null
    Copy-Item "$files/$dll", "$PSScriptRoot/LICENSE" $stage
    Copy-Item "$files/dfl/*", "$PSScriptRoot/dynamic_teams.json" "$stage/dfl"
    & "$PSScriptRoot/register-game.ps1" -Loader "$stage/dfl"
    Copy-Item "$PSScriptRoot/dynamic_teams/*.gd", "$PSScriptRoot/dynamic_teams/plugin.json" "$stage/dfl/plugins/dynamic_teams"
    $readme = Get-Content "$PSScriptRoot/README.md" -Raw
    $readme -replace '(?s)## 构建发布包.*?(?=## 许可)', '' |
        Set-Content "$stage/安装说明.txt" -Encoding utf8BOM
    [IO.Compression.ZipFile]::CreateFromDirectory($stage, "$tmp/output.zip")
    Move-Item "$tmp/output.zip" $zip -Force
    Get-FileHash $zip | Format-List
} finally {
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
}
