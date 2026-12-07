param(
    [string]$Arg = ''
)

# CI workflows consume pubspec and pili_release.json together.
$ErrorActionPreference = 'Stop'
$project = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Push-Location $project
try {
    $versionJson = & dart tool/build_version.dart
    if ($LASTEXITCODE -ne 0) { throw 'Version preparation failed.' }
    $version = $versionJson | ConvertFrom-Json
    $name = $version.'pili.name'
    $code = $version.'pili.code'
    $pubspecPath = Join-Path $project 'pubspec.yaml'
    $content = [IO.File]::ReadAllText($pubspecPath)
    $content = [regex]::Replace($content, '(?m)^version:[^\r\n]*', "version: $name+$code")
    [IO.File]::WriteAllText($pubspecPath, $content, [Text.UTF8Encoding]::new($false))
    if ($env:GITHUB_ENV) {
        Add-Content -LiteralPath $env:GITHUB_ENV -Value "version=$name+$code" -Encoding UTF8
    }
    Write-Host ">> versionName=$name versionCode=$code"
}
finally {
    Pop-Location
}
