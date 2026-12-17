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
$requiredNdkVersion = '28.2.13676358'
$sdkCandidates = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT, (Join-Path $env:LOCALAPPDATA 'Android\Sdk')) |
    Where-Object { $_ -and (Test-Path -LiteralPath $_) } |
    ForEach-Object { [IO.Path]::GetFullPath($_) } |
    Select-Object -Unique
$sdkRoot = $sdkCandidates |
    Where-Object { Test-Path -LiteralPath (Join-Path $_ "ndk/$requiredNdkVersion/source.properties") } |
    Select-Object -First 1
if (-not $sdkRoot) {
    throw "Android SDK with NDK $requiredNdkVersion was not found. Install it in Android SDK Manager or set ANDROID_HOME to the SDK root."
}
$env:ANDROID_HOME = $sdkRoot
$env:ANDROID_SDK_ROOT = $sdkRoot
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

    # The app is arm64-only, but this media_kit package downloads jars for all ABIs.
    # Stage the verified arm64 jar and remove the unused ABI downloads from its cached Gradle file.
    $downloadedArm64Jar = Join-Path (Join-Path $env:USERPROFILE 'Downloads') 'default-arm64-v8a.jar'
    if (-not (Test-Path -LiteralPath $downloadedArm64Jar)) {
        throw "Place default-arm64-v8a.jar in the Downloads folder: $downloadedArm64Jar"
    }
    $arm64Sha256 = (Get-FileHash -LiteralPath $downloadedArm64Jar -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($arm64Sha256 -ne '98df6410375cc7a4be7e6eff56f9ccd88fa52678973cc23bcf7e934ab8c8682d') {
        throw "SHA-256 mismatch for $downloadedArm64Jar; refusing to stage the artifact."
    }
    $packageConfig = Get-Content -LiteralPath '.dart_tool/package_config.json' -Raw | ConvertFrom-Json
    $videoPackage = $packageConfig.packages | Where-Object { $_.name -eq 'media_kit_libs_android_video' } | Select-Object -First 1
    if (-not $videoPackage) { throw 'media_kit_libs_android_video is missing from package_config.json.' }
    $videoPackageRoot = ([Uri]$videoPackage.rootUri).LocalPath
    $videoGradleFile = Join-Path $videoPackageRoot 'android/build.gradle'
    if (-not (Test-Path -LiteralPath $videoGradleFile)) { throw "Package Gradle file not found: $videoGradleFile" }
    $artifactDir = Join-Path $project 'build/media_kit_libs_android_video/20260906'
    New-Item -ItemType Directory -Path $artifactDir -Force | Out-Null
    Copy-Item -LiteralPath $downloadedArm64Jar -Destination (Join-Path $artifactDir 'default-arm64-v8a.jar') -Force

    $videoGradleSource = [IO.File]::ReadAllText($videoGradleFile)
    $unusedAbiPattern = '(?m)^\s*\["url": "https://github\.com/My-Responsitories/libmpv-android-video-build/releases/download/20260906/default-(?:armeabi-v7a|x86_64)\.jar".*\r?\n'
    $unusedAbiEntries = [regex]::Matches($videoGradleSource, $unusedAbiPattern).Count
    if ($unusedAbiEntries -eq 2) {
        $videoGradleSource = [regex]::Replace($videoGradleSource, $unusedAbiPattern, '')
        [IO.File]::WriteAllText($videoGradleFile, $videoGradleSource, [Text.UTF8Encoding]::new($false))
        Write-Host '>> Configured media_kit Android artifacts for arm64-v8a only.'
    } elseif ($unusedAbiEntries -ne 0) {
        throw "Unexpected ABI download entries in $videoGradleFile; no plugin changes were made."
    }
    if ([regex]::Matches($videoGradleSource, '\["url": "https://github\.com/My-Responsitories/libmpv-android-video-build/releases/download/20260906/default-arm64-v8a\.jar"').Count -ne 1) {
        throw "The expected arm64-v8a artifact entry was not found exactly once in $videoGradleFile."
    }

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
