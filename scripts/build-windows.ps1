param(
    [string]$JavaFxHome = $env:JAVAFX_HOME,
    [string]$AppVersion = "1.0.0",
    [switch]$SkipInstaller
)

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
Set-Location $projectRoot

if ([string]::IsNullOrWhiteSpace($JavaFxHome)) {
    if (Test-Path "C:\javafx-sdk-21.0.12\lib") {
        $JavaFxHome = "C:\javafx-sdk-21.0.12"
    } else {
        throw "Set JAVAFX_HOME to the JavaFX SDK folder before building."
    }
}

$javaFxLib = Join-Path $JavaFxHome "lib"
$buildRoot = Join-Path $projectRoot "build\windows"
$classesDir = Join-Path $buildRoot "classes"
$inputDir = Join-Path $buildRoot "input"
$distDir = Join-Path $projectRoot "dist"
$installerDir = Join-Path $distDir "installer"
$releaseDir = Join-Path $projectRoot "release"
$appName = "TheUnbrokenGladiatorsRise"
$sourceList = Join-Path $buildRoot "sources.txt"
$appJar = Join-Path $inputDir "the-unbroken.jar"
$iconPath = Join-Path $projectRoot "javafx-src\arena\fx\assets\icons\app-icon.ico"

if (-not (Test-Path $javaFxLib)) { throw "JavaFX library folder not found: $javaFxLib" }
if (-not (Test-Path $iconPath)) { throw "Application icon not found: $iconPath" }

Remove-Item -LiteralPath $buildRoot -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $classesDir, $inputDir, $distDir, $installerDir, $releaseDir | Out-Null

$sources = @()
$sources += Get-ChildItem -Recurse -Filter *.java "src" | ForEach-Object { $_.FullName }
$sources += Get-ChildItem -Recurse -Filter *.java "javafx-src" | ForEach-Object { $_.FullName }
$sourceArguments = $sources | ForEach-Object { '"' + ($_.Replace('\', '/')) + '"' }
# javac treats a UTF-8 BOM in an argument file as part of the first filename.
# Windows PowerShell's Set-Content -Encoding UTF8 adds that BOM, so write the
# argument file explicitly as UTF-8 without one (works in Windows PowerShell 5).
[System.IO.File]::WriteAllLines($sourceList, [string[]]$sourceArguments, [System.Text.UTF8Encoding]::new($false))

& javac --module-path $javaFxLib --add-modules javafx.controls,javafx.media `
    -encoding UTF-8 -d $classesDir "@$sourceList"
if ($LASTEXITCODE -ne 0) { throw "Java compilation failed." }

Copy-Item -LiteralPath "javafx-src\arena\fx\fx-style.css" `
    -Destination (Join-Path $classesDir "arena\fx\fx-style.css")

# Package only assets used by the game. Source previews, chroma-key images,
# uncropped originals, and edit backups stay in the project but not in releases.
$runtimeAssets = @(
    "avatars\players\player-murmillo.png",
    "avatars\players\player-retiarius.png",
    "avatars\players\player-dimachaerus.png",
    "avatars\players\player-thraex.png",
    "avatars\enemies\enemy-arena-recruit.png",
    "avatars\enemies\enemy-nervous-shieldbearer.png",
    "avatars\enemies\enemy-dust-runner.png",
    "avatars\enemies\enemy-arena-brawler.png",
    "avatars\enemies\enemy-desert-spearman.png",
    "avatars\enemies\enemy-hookblade-duelist.png",
    "avatars\enemies\enemy-iron-netter.png",
    "avatars\enemies\enemy-the-hollow-helm.png",
    "avatars\enemies\enemy-shield-bitten-veteran.png",
    "avatars\rivals\rival-titus-the-butcher.png",
    "avatars\rivals\rival-cassius-the-giant.png",
    "avatars\rivals\rival-the-red-wolf.png",
    "avatars\rivals\rival-viper-of-the-sands.png",
    "avatars\champions\champion-aurelius-the-unbroken.png",
    "backgrounds\arena-classic-day.png",
    "backgrounds\ludus-training-yard.png",
    "icons\app-icon.png",
    "audio\effects\crowd-cheer.mp3",
    "audio\effects\defeat.mp3",
    "audio\effects\poison.mp3",
    "audio\effects\victory.mp3",
    "audio\effects\weapon-impact.mp3",
    "audio\music\arena-epic-drums.mp3",
    "audio\music\champion-great-arena.mp3",
    "audio\music\ludus-dark-gladiator.mp3"
)
$assetSourceRoot = Join-Path $projectRoot "javafx-src\arena\fx\assets"
$assetTargetRoot = Join-Path $classesDir "arena\fx\assets"
foreach ($relativeAsset in $runtimeAssets) {
    $sourceAsset = Join-Path $assetSourceRoot $relativeAsset
    $targetAsset = Join-Path $assetTargetRoot $relativeAsset
    if (-not (Test-Path $sourceAsset)) { throw "Runtime asset not found: $relativeAsset" }
    New-Item -ItemType Directory -Force (Split-Path -Parent $targetAsset) | Out-Null
    Copy-Item -LiteralPath $sourceAsset -Destination $targetAsset
}

& jar --create --file $appJar --main-class arena.fx.FxMain -C $classesDir .
if ($LASTEXITCODE -ne 0) { throw "Application JAR creation failed." }

$existingImage = Join-Path $distDir "TheUnbrokenGladiatorsRise"
Remove-Item -LiteralPath $existingImage -Recurse -Force -ErrorAction SilentlyContinue

& jpackage `
    --type app-image `
    --name "TheUnbrokenGladiatorsRise" `
    --app-version $AppVersion `
    --vendor "The Unbroken" `
    --description "A gladiator's rise from the Ludus to freedom." `
    --input $inputDir `
    --main-jar "the-unbroken.jar" `
    --main-class "arena.fx.FxMain" `
    --module-path $javaFxLib `
    --add-modules "javafx.controls,javafx.media,java.desktop" `
    --icon $iconPath `
    --dest $distDir
if ($LASTEXITCODE -ne 0) { throw "Windows application packaging failed." }

# The JavaFX SDK keeps its Windows graphics/media native libraries in bin;
# jpackage does not copy them automatically when the modular JARs come from lib.
$javaFxBin = Join-Path $JavaFxHome "bin"
$runtimeBin = Join-Path $existingImage "runtime\bin"
if (-not (Test-Path $javaFxBin)) { throw "JavaFX native library folder not found: $javaFxBin" }
Copy-Item -Path (Join-Path $javaFxBin "*.dll") -Destination $runtimeBin -Force

Write-Host "Self-contained Windows app-image created: $existingImage"
Write-Host "Launch with: $existingImage\$appName.exe"

if ($SkipInstaller) {
    Write-Host "Installer generation skipped by request."
    return
}

$wixBin = $null
if ($env:WIX -and (Test-Path (Join-Path $env:WIX "bin\candle.exe")) -and (Test-Path (Join-Path $env:WIX "bin\light.exe"))) {
    $wixBin = Join-Path $env:WIX "bin"
} else {
    $candle = Get-Command "candle.exe" -ErrorAction SilentlyContinue
    $light = Get-Command "light.exe" -ErrorAction SilentlyContinue
    if ($candle -and $light) { $wixBin = Split-Path -Parent $candle.Source }
}

if (-not $wixBin) {
    $commonWixFolders = @(
        "${env:ProgramFiles(x86)}\WiX Toolset v3.11\bin",
        "${env:ProgramFiles}\WiX Toolset v3.11\bin",
        "${env:ProgramFiles(x86)}\WiX Toolset v3.14\bin",
        "${env:ProgramFiles}\WiX Toolset v3.14\bin"
    )
    foreach ($candidate in $commonWixFolders) {
        if ((Test-Path (Join-Path $candidate "candle.exe")) -and (Test-Path (Join-Path $candidate "light.exe"))) {
            $wixBin = $candidate
            break
        }
    }
}

if (-not $wixBin) {
    Write-Warning "The app-image is ready, but the EXE installer was skipped because WiX Toolset 3.x was not found. Install WiX Toolset 3.14.1 (including candle.exe and light.exe), then run this script again. The existing app-image will be rebuilt first."
    return
}

$env:PATH = "$wixBin;$env:PATH"
$installerOutput = Join-Path $installerDir "$appName-$AppVersion.exe"
$setupOutput = Join-Path $releaseDir "$appName-$AppVersion-Setup.exe"
Remove-Item -LiteralPath $installerOutput -Force -ErrorAction SilentlyContinue

& jpackage `
    --type exe `
    --name $appName `
    --app-version $AppVersion `
    --vendor "The Unbroken" `
    --description "A gladiator's rise from the Ludus to freedom." `
    --app-image $existingImage `
    --icon $iconPath `
    --dest $installerDir `
    --win-menu `
    --win-menu-group "The Unbroken" `
    --win-shortcut `
    --win-per-user-install `
    --win-upgrade-uuid "8e60d83e-3cf8-4a34-bfb3-10e0e2d0d853"
if ($LASTEXITCODE -ne 0) {
    throw "Windows EXE installer creation failed. The tested app-image is still available at: $existingImage"
}

if (-not (Test-Path $installerOutput)) { throw "jpackage completed but installer was not found: $installerOutput" }
Move-Item -LiteralPath $installerOutput -Destination $setupOutput -Force
Write-Host "Windows installer created: $setupOutput"
