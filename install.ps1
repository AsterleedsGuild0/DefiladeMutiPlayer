param(
    [Parameter(Mandatory)][string]$Game,
    [switch]$Uninstall,
    [string]$LoaderSource
)
$ErrorActionPreference = 'Stop'
$Game = (Resolve-Path -LiteralPath $Game).Path
if (!(Test-Path "$Game/Defilade.exe")) { throw 'Select the folder containing Defilade.exe.' }
if (Get-Process Defilade -ErrorAction SilentlyContinue) { throw 'Close Defilade first.' }
$name = 'libgodotsteam.windows.template_release.x86_64.dll'
$dll = Join-Path $Game $name
$backup = Join-Path $Game 'libgodotsteam.beforedfl.dll'
$root = Join-Path $Game 'dfl'
$plugin = Join-Path $root 'plugins/dynamic_teams'
$config = Join-Path $root 'dynamic_teams.json'
$marker = Join-Path $root '.dynamic-teams-loader'
$hash = '55F0291CB5DB3ACDF8F57B837BF2332F3E26AF5407CF5812D0FA62BDABD56EE7'
$original = '6535AF56D325AF0FFF52DBB5DE3703D110BB430FDEF4E3026D7ECE617270E530'
function Digest($path) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash }
$owned = Test-Path -LiteralPath $marker
if ($owned -and ((Digest $dll) -ne $hash -or (Digest $backup) -ne $original)) {
    throw 'Game or loader DLL changed. Refusing to overwrite it.'
}
if ($Uninstall) {
    if (!$owned) { throw 'Not installed by this script.' }
    if (Test-Path $plugin) { Remove-Item -LiteralPath $plugin -Recurse }
    if (Get-ChildItem "$root/plugins" -Directory) { Write-Host 'Other plugins still need DFL. Keeping loader.'; return }
    $saved = "$root.disabled-$(Get-Date -Format yyyyMMddHHmmss)"
    Move-Item $root $saved
    Move-Item $backup $dll -Force
    Write-Host "Restored original DLL. Settings retained in $saved"
    return
}
if (!$owned) {
    if ((Test-Path $root) -or (Test-Path $backup) -or (Digest $dll) -ne $original) {
        throw 'Unsupported build or existing DFL installation. No changes made.'
    }
    $rev = '1e32ee15feaec4dc143664135f4a7bb984679136'
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
    try {
        if (!$LoaderSource) {
            git clone -q --no-checkout https://github.com/Tr-st-n/T-Defilade-Mods.git $tmp
            if ($LASTEXITCODE) { throw 'Cannot download DFL.' }
            git -C $tmp checkout -q $rev -- packages/core/files
            if ($LASTEXITCODE) { throw 'Cannot extract pinned DFL version.' }
            $LoaderSource = $tmp
        }
        $files = Join-Path $LoaderSource 'packages/core/files'
        if ((Digest "$files/$name") -ne $hash) { throw 'Unexpected loader DLL.' }
        Copy-Item "$files/dfl" $Game -Recurse
        Copy-Item $dll $backup
        try {
            Copy-Item "$files/$name" $dll -Force
            Set-Content $marker $rev
        } catch {
            Copy-Item $backup $dll -Force
            throw
        }
    } finally {
        if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    }
}
& "$PSScriptRoot/register-game.ps1" -Loader $root
New-Item -Type Directory -Force $plugin | Out-Null
Copy-Item "$PSScriptRoot/dynamic_teams/*" $plugin -Force
if (!(Test-Path $config)) { Copy-Item "$PSScriptRoot/dynamic_teams.json" $config }
Write-Host "Installed. Host settings: $config"
