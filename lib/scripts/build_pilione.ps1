param(
    [string]$FlutterRoot = $env:FLUTTER_ROOT,
    [ValidateSet('release', 'debug', 'profile')]
    [string]$Mode = 'release'
)

$ErrorActionPreference = 'Stop'
$project = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))

# Keep Gradle/Android caches and the Android SDK on C: instead of D:\dev-cache.
if (-not $env:GRADLE_USER_HOME) {
    $env:GRADLE_USER_HOME = Join-Path $env:USERPROFILE '.gradle'
}
if (-not $env:ANDROID_USER_HOME) {
    $env:ANDROID_USER_HOME = Join-Path $env:USERPROFILE '.android'
}
$sdkCandidates = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT, (Join-Path $env:LOCALAPPDATA 'Android\Sdk')) |
    Where-Object { $_ -and (Test-Path -LiteralPath $_) } |
    Select-Object -Unique
if ($sdkCandidates.Count -gt 0) {
    $env:ANDROID_HOME = $sdkCandidates[0]
    $env:ANDROID_SDK_ROOT = $sdkCandidates[0]
}
if (-not $FlutterRoot) {
    $flutterCommand = Get-Command flutter -ErrorAction Stop
    $FlutterRoot = Split-Path (Split-Path $flutterCommand.Source -Parent) -Parent
}
$FlutterRoot = [IO.Path]::GetFullPath($FlutterRoot)
$dart = Join-Path $FlutterRoot 'bin/cache/dart-sdk/bin/dart.exe'
$flutterSnapshot = Join-Path $FlutterRoot 'bin/cache/flutter_tools.snapshot'

Push-Location $project
try {
    if (-not (Test-Path -LiteralPath '.dart_tool/package_config.json')) {
        throw 'Run flutter pub get before building for the first time.'
    }
    $versionJson = & $dart tool/build_version.dart
    if ($LASTEXITCODE -ne 0) { throw 'Version preparation failed.' }
    $version = $versionJson | ConvertFrom-Json
    $name = $version.'pili.name'
    $code = $version.'pili.code'
    Write-Host ">> Building $name+$code ($Mode, arm64)"

    # Regenerate Android registration without requesting Windows plugin symlinks.
    & $dart "--packages=$FlutterRoot/packages/flutter_tools/.dart_tool/package_config.json" tool/prepare_android_plugins.dart $FlutterRoot $project
    if ($LASTEXITCODE -ne 0) { throw 'Android plugin generation failed.' }

    $buildArgs = @('--no-version-check', 'build', 'apk', "--$Mode", '--target-platform', 'android-arm64', '--no-pub', "--build-name=$name", "--build-number=$code", '--dart-define-from-file=pili_release.json')
    & $dart $flutterSnapshot @buildArgs
    if ($LASTEXITCODE -ne 0) { throw 'Flutter APK build failed.' }

    $source = "build/app/outputs/flutter-apk/app-$Mode.apk"
    $destination = "build/app/outputs/flutter-apk/Pilione-$name+$code-$Mode-arm64.apk"
    Copy-Item -LiteralPath $source -Destination $destination
    $sha256 = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText(
        (Join-Path $project "$destination.sha256"),
        "$sha256  $([IO.Path]::GetFileName($destination))$([Environment]::NewLine)",
        [Text.UTF8Encoding]::new($false)
    )
    Write-Host ">> APK: $(Join-Path $project $destination)"
    Write-Host ">> SHA256: $sha256"
}
finally {
    Pop-Location
}
