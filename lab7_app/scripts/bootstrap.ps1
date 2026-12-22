param(
    [switch]$Offline
)

$ErrorActionPreference = "Stop"
$env:PUB_HOSTED_URL = "https://pub.flutter-io.cn"

$root = Split-Path -Parent $PSScriptRoot

Push-Location $root

try {
    Write-Host "Lab7 platform bootstrap" -ForegroundColor Cyan

    if (-not (Test-Path ".\pubspec.yaml")) {
        throw "pubspec.yaml not found"
    }

    if (-not (Test-Path ".\lib\main.dart")) {
        throw "Application source not found"
    }

    if (-not (Test-Path ".\assets\models\vosk-model-small-cn-0.22.zip")) {
        throw "Vosk Chinese model asset not found"
    }

    $missing = @()

    if (-not (Test-Path ".\android\app\src\main\AndroidManifest.xml")) {
        $missing += "android"
    }

    if (-not (Test-Path ".\windows\CMakeLists.txt")) {
        $missing += "windows"
    }

    if ($missing.Count -gt 0) {

        $platforms = $missing -join ","

        Write-Host "Generating platforms: $platforms"

        & flutter create "--platforms=$platforms" `
            --project-name lab7_app `
            --org com.example `
            --no-pub .

        if ($LASTEXITCODE -ne 0) {
            throw "Flutter platform generation failed"
        }

        if ($missing -contains "android") {

            Copy-Item `
                "$PSScriptRoot\templates\AndroidManifest.xml" `
                ".\android\app\src\main\AndroidManifest.xml" `
                -Force

            Copy-Item `
                "$PSScriptRoot\templates\build.gradle.kts" `
                ".\android\app\build.gradle.kts" `
                -Force

            Write-Host "Android permissions and Gradle configuration restored"
        }

    } else {
        Write-Host "Platform projects already exist"
    }

    if ($Offline) {
        & flutter pub get --offline
    } else {
        & flutter pub get
    }

    if ($LASTEXITCODE -ne 0) {
        throw "Dependency initialization failed"
    }

    if (-not (Test-Path ".\android\app\src\main\AndroidManifest.xml")) {
        throw "Android verification failed"
    }

    if (-not (Test-Path ".\windows\CMakeLists.txt")) {
        throw "Windows verification failed"
    }

    Write-Host "Android platform: PASS" -ForegroundColor Green
    Write-Host "Windows platform: PASS" -ForegroundColor Green
    Write-Host "BOOTSTRAP PASS" -ForegroundColor Green

} finally {
    Pop-Location
}