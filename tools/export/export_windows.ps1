# Cria o pacote Windows assinado. A chave fica fora do projeto e nunca entra no ZIP.
param(
    [string]$Godot = $env:FARIAS_GODOT,
    [string]$Chave = $env:FARIAS_LEAGUE_KEY,
    [switch]$GerarZip
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $Chave) {
    $Chave = Join-Path (Split-Path -Parent $root) 'Assinatura-FariasLeague\farias-league.key'
}
if (-not (Test-Path -LiteralPath $Chave -PathType Leaf)) {
    throw "Falta a chave de assinatura em $Chave. Restaure o backup ou informe -Chave."
}
$Chave = (Resolve-Path -LiteralPath $Chave).Path
if ($Chave.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Mantenha a chave privada fora da pasta do projeto.'
}
if (-not $Godot) {
    $console = 'Godot_v4.8-stable_win64_console.exe'
    $Godot = @(
        "$env:USERPROFILE\Downloads\$console"
        "C:\Godot\Godot_v4.8-stable_win64.exe\$console"
        "C:\Godot\$console"
    ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}
if (-not $Godot -or -not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
    throw 'Informe -Godot com o caminho do executável de console da Godot 4.8.'
}
$Godot = (Resolve-Path -LiteralPath $Godot).Path
$version = (Get-Content -LiteralPath "$root\version.json" -Raw -Encoding UTF8 | ConvertFrom-Json).version
if ($version -notmatch '^\d{1,5}\.\d{1,5}\.\d{1,5}$') { throw 'Confira a versão em version.json.' }
$build = Join-Path $root 'build'
$out = Join-Path $build 'FariasLeague'
if (Get-Process -Name FariasLeague -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq "$out\FariasLeague.exe" }) {
    throw 'Feche o jogo antes de atualizar esta pasta.'
}

# A importação ocorre em uma cópia para não incluir builds anteriores nem mudar o projeto do editor.
$temp = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path
$work = Join-Path $temp ('FariasLeague-' + [guid]::NewGuid().ToString('N'))
$src = Join-Path $work 'src'
$stage = Join-Path $work 'FariasLeague'
New-Item -ItemType Directory -Path $work | Out-Null
try {
    New-Item -ItemType Directory -Path $src, "$stage\skins" -Force | Out-Null
    foreach ($file in 'assets', 'scenes', 'scripts', 'skins', 'project.godot', 'export_presets.cfg', 'version.json') {
        Copy-Item -LiteralPath (Join-Path $root $file) -Destination $src -Recurse
    }
    New-Item -ItemType Directory -Path "$src\tools\export" -Force | Out-Null
    Copy-Item -LiteralPath "$root\tools\.gdignore" -Destination "$src\tools"
    Copy-Item -LiteralPath "$PSScriptRoot\sign_update.gd" -Destination "$src\tools\export"
    & $Godot --headless --path $src --import
    if ($LASTEXITCODE -ne 0) { throw 'A importação falhou.' }
    & $Godot --headless --path $src --export-release 'Windows Desktop' "$stage\FariasLeague.exe"
    $pck = Join-Path $stage 'FariasLeague.pck'
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath "$stage\FariasLeague.exe") -or !(Test-Path -LiteralPath $pck)) {
        throw 'A exportação falhou. Confira os modelos de exportação da Godot 4.8.'
    }
    & $Godot --headless --path $src --script res://tools/export/sign_update.gd -- $pck $Chave "$stage\atualizacao.json"
    if ($LASTEXITCODE -ne 0) { throw 'A assinatura falhou.' }
    $manifest = Get-Content -LiteralPath "$stage\atualizacao.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    $info = $manifest.payload | ConvertFrom-Json
    if ($info.version -ne $version -or (Get-FileHash -LiteralPath $pck).Hash -ne $info.pck.sha256) {
        throw 'O manifesto não corresponde ao jogo exportado.'
    }
    foreach ($skin in $info.skins) {
        Copy-Item -LiteralPath (Join-Path "$src\skins" $skin.name) -Destination "$stage\skins"
    }
    Copy-Item -LiteralPath "$root\README.md" -Destination $stage
    if ($GerarZip) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::CreateFromDirectory($stage, "$work\jogo.zip", [IO.Compression.CompressionLevel]::Optimal, $true)
    }

    # Só publique depois de assinar. Preserve skins locais que não fazem parte do pacote.
    New-Item -ItemType Directory -Path "$out\skins" -Force | Out-Null
    Get-ChildItem -LiteralPath "$stage\skins" -File | Copy-Item -Destination "$out\skins" -Force
    foreach ($file in 'FariasLeague.exe', 'FariasLeague.pck', 'README.md', 'atualizacao.json') {
        Copy-Item -LiteralPath (Join-Path $stage $file) -Destination $out -Force
    }
    Write-Host "Jogo assinado em $out"
    if ($GerarZip) {
        $zip = Join-Path $build "FariasLeague-$version-Windows.zip"
        Copy-Item -LiteralPath "$work\jogo.zip" -Destination $zip -Force
        Write-Host "ZIP portátil em $zip"
    }
} finally {
    $actual = (Resolve-Path -LiteralPath $work).Path
    if ($actual -eq $work -and (Split-Path -Parent $actual).TrimEnd('\') -eq $temp.TrimEnd('\') -and
        -not ((Get-Item -LiteralPath $actual).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
