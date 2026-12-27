param(
    [Parameter(Mandatory)] [ValidatePattern('^\d+\.\d+\.\d+$')] [string]$Version,
    [Parameter(Mandatory)] [string]$InnoCompiler,
    [string]$Python = 'python',
    [string]$ModelSource
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$revision = '60e35c8d683875ff7ead041d6b9c2ef69237e4e7'
$repository = 'NothingSoftware/opus-mt-tc-big-en-zle-ct2-int8'
$modelDir = Join-Path $root 'build\model'
New-Item -ItemType Directory -Force $modelDir | Out-Null
$manifest = Get-Content -Raw (Join-Path $PSScriptRoot 'model-manifest.json') | ConvertFrom-Json
foreach ($item in $manifest) {
    $target = Join-Path $modelDir $item.file
    if ((Test-Path -LiteralPath $target) -and (Get-FileHash -LiteralPath $target).Hash -eq $item.sha256) {
        continue
    }
    if ($ModelSource) {
        Copy-Item -LiteralPath (Join-Path $ModelSource $item.file) -Destination $target -Force
    } else {
        & curl.exe -fsSL --retry 3 "https://huggingface.co/$repository/resolve/$revision/$($item.file)" -o $target
        if ($LASTEXITCODE -ne 0) { throw "Model download failed for $($item.file)" }
    }
    if ((Get-FileHash -LiteralPath $target).Hash -ne $item.sha256) {
        throw "Model checksum mismatch for $($item.file)"
    }
}

Push-Location $root
try {
    & $Python 'scripts/build_agent.py'
    if ($LASTEXITCODE -ne 0) { throw 'Java reference agent build failed' }
    $pyInstallerArgs = @(
        '-m', 'PyInstaller', '--noconfirm', '--clean', '--onedir', '--windowed',
        '--name', 'CubismRussian', '--workpath', 'build\pyinstaller', '--specpath', 'build',
        '--collect-all', 'ctranslate2', '--collect-all', 'sentencepiece',
        '--copy-metadata', 'pyinstaller', '--copy-metadata', 'numpy', '--copy-metadata', 'PyYAML',
        '--add-data', "$root/localizer/glossary.tsv:.", '--add-data', "$root/localizer/context.tsv:.",
        '--add-data', "$root/localizer/compatibility.json:.", '--add-data', "$root/build/reference-agent.jar:.",
        'localizer/app.py'
    )
    & $Python @pyInstallerArgs
    if ($LASTEXITCODE -ne 0) { throw 'PyInstaller failed' }
    $compatibility = Get-Content -Raw 'localizer\compatibility.json' | ConvertFrom-Json
    $supported = '|' + ($compatibility.verified_versions -join '|') + '|'
    & $InnoCompiler "/DReleaseVersion=$Version" "/DSupportedVersions=$supported" 'installer\setup.iss'
    if ($LASTEXITCODE -ne 0) { throw 'Inno Setup build failed' }
    $name = "Live2D-Cubism-RU-$Version-win-x64.exe"
    $asset = Join-Path 'release' $name
    $hash = (Get-FileHash -LiteralPath $asset).Hash.ToLowerInvariant()
    "$hash  $name" | Set-Content -Encoding ascii 'release\SHA256SUMS.txt'
} finally {
    Pop-Location
}
