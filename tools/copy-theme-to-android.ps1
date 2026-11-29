<#
.SYNOPSIS
  Copies an ES-DE theme (Canvas by default) out of ES-DE's protected app folder
  on an Android device into <esde_home>/themes/, where Picturesque can read it.

.DESCRIPTION
  ES-DE for Android keeps themes in Android/data/org.es_de.frontend/files/themes,
  which other apps (Picturesque) cannot read on Android 11+. adb can, so this
  copies the theme on the device itself (fast), or via this PC if needed.
  ES-DE keeps using its own copy; re-run after updating the theme in ES-DE.

.EXAMPLE
  ./copy-theme-to-android.ps1                       # the only connected device
  ./copy-theme-to-android.ps1 -Serial 192.168.1.50:5555
  ./copy-theme-to-android.ps1 -Theme canvas-es-de -Force
#>
param(
    [string]$Serial = "",
    [string]$Theme = "canvas-es-de",
    [string]$EsdeHome = "",   # auto: /storage/emulated/0/ES-DE (wherever settings/es_settings.xml is)
    [switch]$Force            # copy even if the destination looks up to date
)
$ErrorActionPreference = "Stop"

# --- pick the device ---------------------------------------------------------
$devices = @(adb devices | Select-Object -Skip 1 | Where-Object { $_ -match "\tdevice$" } | ForEach-Object { ($_ -split "\t")[0] })
if ($Serial -eq "") {
    if ($devices.Count -eq 0) { throw "No adb device connected." }
    if ($devices.Count -gt 1) { throw "Several devices connected ($($devices -join ', ')). Pick one with -Serial." }
    $Serial = $devices[0]
} elseif ($devices -notcontains $Serial) {
    throw "Device $Serial is not connected. Connected: $($devices -join ', ')"
}
$model = (adb -s $Serial shell getprop ro.product.model).Trim()
Write-Host "Device: $Serial ($model)"

function Sh([string]$cmd) { (adb -s $Serial shell $cmd 2>&1 | Out-String).Trim() }

# --- locate ES-DE folders --------------------------------------------------------
if ($EsdeHome -eq "") {
    foreach ($cand in @("/storage/emulated/0/ES-DE", "/sdcard/ES-DE")) {
        if ((Sh "[ -f '$cand/settings/es_settings.xml' ] && echo yes") -eq "yes") { $EsdeHome = $cand; break }
    }
    if ($EsdeHome -eq "") { throw "Could not find ES-DE's data folder; pass -EsdeHome." }
}
$src = "/storage/emulated/0/Android/data/org.es_de.frontend/files/themes/$Theme"
$destDir = "$EsdeHome/themes"
$dest = "$destDir/$Theme"
if ((Sh "[ -d '$src' ] && echo yes") -ne "yes") { throw "Theme not found on device: $src" }
Write-Host "From: $src"
Write-Host "To:   $dest"

function Stats([string]$path) {
    # "<file count> <size in KB>"
    Sh "if [ -d '$path' ]; then echo `$(find '$path' -type f | wc -l) `$(du -sk '$path' | cut -f1); fi"
}
$srcStats = Stats $src
if (-not $Force -and (Stats $dest) -eq $srcStats) {
    Write-Host "Already up to date ($($srcStats.Split(' ')[0]) files). Use -Force to copy anyway."
    exit 0
}

# --- copy: on-device first, PC round-trip as fallback -----------------------------
$tmp = "$dest.copying"
Sh "mkdir -p '$destDir'; rm -rf '$tmp'" | Out-Null
Write-Host "Copying on the device..."
$out = Sh "cp -r '$src' '$tmp' && echo COPY_OK"
if ($out -notmatch "COPY_OK" -or (Stats $tmp) -ne $srcStats) {
    Write-Host "On-device copy failed ($($out.Split("`n")[-1])); copying through this PC instead..."
    Sh "rm -rf '$tmp'" | Out-Null
    $local = Join-Path $env:TEMP "picturesque-theme-$([guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory -Force $local | Out-Null
    try {
        adb -s $Serial pull $src $local | Select-Object -Last 1
        adb -s $Serial push (Join-Path $local $Theme) $tmp | Select-Object -Last 1
    } finally {
        Remove-Item -Recurse -Force $local -ErrorAction SilentlyContinue
    }
    if ((Stats $tmp) -ne $srcStats) { throw "Copy incomplete: source $srcStats vs copy $(Stats $tmp) (files, KB)" }
}

# Swap in the new copy only once it is complete.
Sh "rm -rf '$dest' && mv '$tmp' '$dest'" | Out-Null
$n, $kb = (Stats $dest).Split(" ")
Write-Host ("Done: {0} files, {1:N0} MB in {2}" -f $n, ($kb / 1024), $dest)
Write-Host "Picturesque finds it automatically when esde_home = $EsdeHome."
