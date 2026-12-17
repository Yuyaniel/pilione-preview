param()

$ErrorActionPreference = 'Stop'
$project = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$buildDir = Join-Path $project 'build'
$apkDir = Join-Path $buildDir 'app\outputs\flutter-apk'
$flutterBuildDir = Join-Path $project '.dart_tool\flutter_build'
$gradleProjectCache = Join-Path $project 'android\.gradle'
$kotlinProjectCache = Join-Path $project 'android\.kotlin'

$gradlew = Join-Path $project 'android\gradlew.bat'
if (Test-Path -LiteralPath $gradlew) {
    & $gradlew --stop *> $null
}

# Keep the newest release and debug APK (with their .sha256) before removing build/.
$keepPaths = @()
if (Test-Path -LiteralPath $apkDir) {
    $apks = Get-ChildItem -LiteralPath $apkDir -Filter 'Pilione-*-arm64.apk' -File -ErrorAction SilentlyContinue
    foreach ($mode in @('release', 'debug')) {
        $latest = $apks |
            Where-Object { $_.Name -match "-$mode-arm64\.apk$" } |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 1
        if ($latest) {
            $keepPaths += $latest.FullName
            $sha = Join-Path $apkDir ($latest.Name + '.sha256')
            if (Test-Path -LiteralPath $sha) { $keepPaths += $sha }
        }
    }
}

$backupDir = Join-Path ([IO.Path]::GetTempPath()) ('pilione-clean-' + [Guid]::NewGuid().ToString('N'))
$keptNames = @()
if ($keepPaths.Count -gt 0) {
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    foreach ($src in $keepPaths) {
        $name = [IO.Path]::GetFileName($src)
        Move-Item -LiteralPath $src -Destination (Join-Path $backupDir $name) -Force
        $keptNames += $name
    }
}

$removed = @()
foreach ($target in @(
    @{ Label = 'build'; Path = $buildDir },
    @{ Label = '.dart_tool\flutter_build'; Path = $flutterBuildDir },
    @{ Label = 'android\.gradle'; Path = $gradleProjectCache },
    @{ Label = 'android\.kotlin'; Path = $kotlinProjectCache }
)) {
    if (Test-Path -LiteralPath $target.Path) {
        Remove-Item -LiteralPath $target.Path -Recurse -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path -LiteralPath $target.Path)) {
            $removed += $target.Label
        } else {
            Write-Warning ("Could not fully remove: " + $target.Label)
        }
    }
}

if ($keptNames.Count -gt 0) {
    New-Item -ItemType Directory -Path $apkDir -Force | Out-Null
    foreach ($name in $keptNames) {
        Move-Item -LiteralPath (Join-Path $backupDir $name) -Destination (Join-Path $apkDir $name) -Force
    }
    Remove-Item -LiteralPath $backupDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host '>> Kept latest APK(s):'
    foreach ($name in $keptNames) { Write-Host ("   " + (Join-Path $apkDir $name)) }
}

Write-Host ('>> Removed: ' + ($(if ($removed.Count -gt 0) { $removed -join ', ' } else { '(nothing)' })))
Write-Host '>> Kept: .dart_tool\package_config.json, .pilione-build-number, pili_release.json, signing files.'
Write-Host '>> The next build will regenerate the removed build outputs and may be slower.'
