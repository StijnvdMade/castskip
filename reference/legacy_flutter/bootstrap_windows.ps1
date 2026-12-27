$ErrorActionPreference = 'Stop'

$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ProjectRoot

$flutter = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutter) {
    throw 'Flutter staat niet in PATH. Installeer Flutter 3.44+ en open daarna een nieuwe PowerShell.'
}

Write-Host "Flutter: $($flutter.Source)"

$wrapperJar = Join-Path $ProjectRoot 'android\gradle\wrapper\gradle-wrapper.jar'
$gradlewBat = Join-Path $ProjectRoot 'android\gradlew.bat'
$gradlew = Join-Path $ProjectRoot 'android\gradlew'

if (-not (Test-Path $wrapperJar) -or -not (Test-Path $gradlewBat) -or -not (Test-Path $gradlew)) {
    Write-Host 'Gradle wrapper ontbreekt; lokaal Flutter-scaffold genereren...'
    $temp = Join-Path $env:TEMP ("castskip_scaffold_" + [guid]::NewGuid().ToString('N'))

    try {
        flutter create --no-pub --platforms=android --org nl.steen --project-name cast_skipper $temp | Out-Host

        Copy-Item (Join-Path $temp 'android\gradlew') $gradlew -Force
        Copy-Item (Join-Path $temp 'android\gradlew.bat') $gradlewBat -Force
        New-Item -ItemType Directory -Force -Path (Split-Path $wrapperJar -Parent) | Out-Null
        Copy-Item (Join-Path $temp 'android\gradle\wrapper\gradle-wrapper.jar') $wrapperJar -Force

        $tempLocal = Join-Path $temp 'android\local.properties'
        if (Test-Path $tempLocal) {
            Copy-Item $tempLocal (Join-Path $ProjectRoot 'android\local.properties') -Force
        }
    }
    finally {
        if (Test-Path $temp) {
            Remove-Item $temp -Recurse -Force
        }
    }
}

Write-Host 'Dependencies ophalen...'
flutter pub get

Write-Host ''
Write-Host 'Klaar. Test op je telefoon met:'
Write-Host '  flutter run'
Write-Host ''
Write-Host 'Release APK bouwen met:'
Write-Host '  flutter build apk --release'
