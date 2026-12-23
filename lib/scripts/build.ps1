param(
    [string]$Arg = ''
)

try {
    $versionName = $null

    $hasGit = $false
    $commitHash = ''
    $versionCodeText = ''
    try {
        $commitHash = (& git rev-parse HEAD 2>$null | Out-String).Trim()
        $hashOk = $LASTEXITCODE -eq 0
        $versionCodeText = (& git rev-list --count HEAD 2>$null | Out-String).Trim()
        $countOk = $LASTEXITCODE -eq 0
        $hasGit = $hashOk -and $countOk -and
            ($commitHash -match '^[0-9a-fA-F]{7,40}$') -and
            ($versionCodeText -match '^\d+$')
    }
    catch {
        $hasGit = $false
    }

    if ($hasGit) {
        $versionCode = [int]$versionCodeText
    }
    else {
        $commitHash = 'nogit'
        $versionCode = [int](Get-Date -Format 'yyyyMMdd')
    }

    $updatedContent = foreach ($line in (Get-Content -Path 'pubspec.yaml' -Encoding UTF8)) {
        if ($line -match '^version:\s*([\d\.]+)') {
            $versionName = $matches[1]
            if ($Arg -eq 'android') {
                $hashLabel = if ($commitHash.Length -ge 9) {
                    $commitHash.Substring(0, 9)
                }
                else {
                    $commitHash
                }
                $versionName += '-' + $hashLabel
            }
            "version: $versionName+$versionCode"
        }
        else {
            $line
        }
    }

    if ($null -eq $versionName) {
        throw 'version not found'
    }

    $updatedContent | Set-Content -Path 'pubspec.yaml' -Encoding UTF8

    $buildTime = [int]([DateTimeOffset]::Now.ToUnixTimeSeconds())

    $data = @{
        'pili.name' = $versionName
        'pili.code' = $versionCode
        'pili.hash' = $commitHash
        'pili.time' = $buildTime
    }

    $data | ConvertTo-Json -Compress | Out-File 'pili_release.json' -Encoding UTF8

    Add-Content -Path $env:GITHUB_ENV -Value "version=$versionName+$versionCode"
}
catch {
    Write-Error "Prebuild Error: $($_.Exception.Message)"
    exit 1
}