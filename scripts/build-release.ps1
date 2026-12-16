param(
    [ValidatePattern('^\d+\.\d+\.\d+([\-+][0-9A-Za-z.-]+)?$')]
    [string]$Version,
    [string]$ReleaseNotes = ""
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$desktopRoot = Join-Path $repoRoot 'desktop'
$tauriRoot = Join-Path $desktopRoot 'src-tauri'
$templatePath = Join-Path $tauriRoot 'tauri.release.conf.template.json'
$releaseConfigPath = Join-Path $tauriRoot 'tauri.release.conf.json'
$vstResourceRoot = Join-Path $tauriRoot 'resources\vst-host'

$config = Get-Content -Raw (Join-Path $tauriRoot 'tauri.conf.json') | ConvertFrom-Json
if (-not $Version) { $Version = $config.version }
elseif ($Version -ne $config.version) { throw "tauri.conf.json says $($config.version), not $Version." }
$releaseDir = Join-Path $repoRoot "release\$Version"

$keyFile = Join-Path $env:USERPROFILE '.tauri\ace-flash-studio.key'
$whereTheKeyIs = @'
Create the ACE Flash Studio updater key on this release machine:
  %USERPROFILE%\.tauri\ace-flash-studio.key
  %USERPROFILE%\.tauri\ace-flash-studio.key.pub
  %USERPROFILE%\.tauri\ace-flash-studio.key.password
Keep the private key and password off GitHub. Set TAURI_SIGNING_PRIVATE_KEY,
TAURI_SIGNING_PRIVATE_KEY_PASSWORD and TAURI_UPDATER_PUBKEY in CI when signing there.
'@
if ([string]::IsNullOrWhiteSpace($env:TAURI_SIGNING_PRIVATE_KEY) -and (Test-Path $keyFile)) {
    $env:TAURI_SIGNING_PRIVATE_KEY = (Get-Content -Raw $keyFile).Trim()
}
if ([string]::IsNullOrWhiteSpace($env:TAURI_UPDATER_PUBKEY) -and (Test-Path "$keyFile.pub")) {
    $env:TAURI_UPDATER_PUBKEY = (Get-Content -Raw "$keyFile.pub").Trim()
}
if ([string]::IsNullOrWhiteSpace($env:TAURI_SIGNING_PRIVATE_KEY_PASSWORD) -and (Test-Path "$keyFile.password")) {
    $env:TAURI_SIGNING_PRIVATE_KEY_PASSWORD = (Get-Content -Raw "$keyFile.password").Trim()
}
foreach ($name in 'TAURI_SIGNING_PRIVATE_KEY', 'TAURI_UPDATER_PUBKEY', 'TAURI_SIGNING_PRIVATE_KEY_PASSWORD') {
    if ([string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($name))) {
        throw "$name is empty. $whereTheKeyIs"
    }
}

Push-Location $repoRoot
try {
    $ErrorActionPreference = 'Continue'

    # Keep the optional HOT-Step VST host available without bundling any YuE2 engine.
    $trainSource = Get-Content -Raw (Join-Path $repoRoot 'engines\music-train-source.json') | ConvertFrom-Json
    $vstStampPath = Join-Path $vstResourceRoot 'runtime.json'
    $vstStamp = if (Test-Path $vstStampPath) { Get-Content -Raw $vstStampPath | ConvertFrom-Json } else { $null }
    if (-not ($vstStamp -and $vstStamp.commit -eq $trainSource.commit -and (Test-Path (Join-Path $vstResourceRoot 'vst-host.exe')))) {
        & (Join-Path $PSScriptRoot 'build-vst-host.ps1') -OutputDirectory $vstResourceRoot
        if (-not $?) { throw 'The HOT-Step VST host build failed.' }
        if ($LASTEXITCODE -ne 0) { throw "The HOT-Step VST host build failed with exit code $LASTEXITCODE." }
    }

    node (Join-Path $PSScriptRoot 'stage-mixlens.mjs')
    if ($LASTEXITCODE -ne 0) { throw 'MixLens staging failed.' }

    cargo test --workspace
    if ($LASTEXITCODE -ne 0) { throw "cargo test failed with exit code $LASTEXITCODE." }
    npm --prefix (Join-Path $repoRoot 'app') run test
    if ($LASTEXITCODE -ne 0) { throw "The interface tests failed with exit code $LASTEXITCODE." }

    $releaseConfig = Get-Content -Raw $templatePath
    $releaseConfig = $releaseConfig.Replace('__TAURI_UPDATER_PUBKEY__', $env:TAURI_UPDATER_PUBKEY)
    $releaseConfig = $releaseConfig.Replace('__RELEASE_VERSION__', $Version)
    [System.IO.File]::WriteAllText($releaseConfigPath, $releaseConfig, (New-Object System.Text.UTF8Encoding($false)))

    Push-Location $desktopRoot
    try {
        npm exec tauri build -- --config $releaseConfigPath --bundles nsis
        if ($LASTEXITCODE -ne 0) { throw "tauri build failed with exit code $LASTEXITCODE." }
    }
    finally {
        Pop-Location
    }

    $ErrorActionPreference = 'Stop'
    New-Item -ItemType Directory -Force -Path $releaseDir | Out-Null
    $targetRelease = node (Join-Path $PSScriptRoot 'release-target-dir.mjs')
    if ($LASTEXITCODE -ne 0) { throw 'Could not locate desktop Cargo output.' }
    $productName = $config.productName
    $nsisInstaller = Get-Item -LiteralPath (Join-Path $targetRelease "bundle\nsis\$($productName)_$($Version)_x64-setup.exe") -ErrorAction SilentlyContinue
    if (-not $nsisInstaller) { throw "The NSIS installer for $Version is missing." }
    $signaturePath = "$($nsisInstaller.FullName).sig"
    if (-not (Test-Path $signaturePath)) { throw "The updater signature is missing: $signaturePath" }
    $signature = (Get-Content -Raw $signaturePath).Trim()

    $assetName = $nsisInstaller.Name -replace ' ', '.'
    Copy-Item $nsisInstaller.FullName (Join-Path $releaseDir $assetName) -Force
    Copy-Item $signaturePath (Join-Path $releaseDir "$assetName.sig") -Force

    $binaryName = $config.mainBinaryName
    $portableRoot = Join-Path $releaseDir "ACE-Flash-Studio-$Version-portable"
    if (Test-Path $portableRoot) { Remove-Item -Recurse -Force $portableRoot }
    New-Item -ItemType Directory -Force -Path $portableRoot | Out-Null
    Copy-Item (Join-Path $targetRelease "$binaryName.exe") (Join-Path $portableRoot "$binaryName.exe") -Force
    New-Item -ItemType Directory -Force -Path (Join-Path $portableRoot 'resources') | Out-Null
    Copy-Item $vstResourceRoot (Join-Path $portableRoot 'resources\vst-host') -Recurse -Force
    Copy-Item (Join-Path $tauriRoot 'resources\analysis-tools-win32') (Join-Path $portableRoot 'resources\analysis-tools') -Recurse -Force
    New-Item -ItemType File -Path (Join-Path $portableRoot 'portable.flag') -Force | Out-Null
    $portableZip = Join-Path $releaseDir "ACE-Flash-Studio-$Version-portable-windows-x64.zip"
    if (Test-Path $portableZip) { Remove-Item -Force $portableZip }
    Compress-Archive -Path "$portableRoot\*" -DestinationPath $portableZip -Force

    $latest = [ordered]@{
        version = $Version
        notes = $ReleaseNotes
        pub_date = (Get-Date).ToUniversalTime().ToString('o')
        platforms = [ordered]@{
            'windows-x86_64' = [ordered]@{
                signature = $signature
                url = "https://github.com/therealbroproduct-del/YuE2-Studio/releases/download/v$Version/$assetName"
            }
        }
    }
    $latest.platforms['windows-x86_64-nsis'] = $latest.platforms['windows-x86_64']
    [System.IO.File]::WriteAllText(
        (Join-Path $releaseDir 'latest.json'),
        ($latest | ConvertTo-Json -Depth 8),
        (New-Object System.Text.UTF8Encoding($false))
    )
    Get-ChildItem $releaseDir -File | Select-Object Name, Length | Format-Table | Out-Host
}
catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
}
finally {
    Remove-Item -LiteralPath $releaseConfigPath -Force -ErrorAction SilentlyContinue
    Pop-Location
}
