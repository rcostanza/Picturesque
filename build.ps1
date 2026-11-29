<#
.SYNOPSIS
  Builds Picturesque for Windows, Linux (x86_64) and Android (arm64) from this PC.

.EXAMPLE
  ./build.ps1                     # all three
  ./build.ps1 -Targets Windows    # just one
  ./build.ps1 -Targets Android -Install   # build + install on the first connected adb device

  Output goes to build/<platform>/ (Linux is a single Picturesque.AppImage,
  packaged through WSL). picturesque.example.cfg, and your local picturesque.cfg
  if present, are copied next to each build; adjust paths for that device.
#>
param(
    [ValidateSet("Windows", "Linux", "Android")]
    [string[]]$Targets = @("Windows", "Linux", "Android"),
    [string]$Godot = "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe",
    [string]$TemplatesTpz = "$env:LOCALAPPDATA\Godot\Godot_v4.7.2-stable_export_templates.tpz",
    [string]$JavaHome = "C:\Program Files\Android\Android Studio\jbr",
    [switch]$Install   # install the Android build on the first connected adb device
)
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$version = "4.7.2.stable"
$templatesDir = "$env:APPDATA\Godot\export_templates\$version"

if (-not (Test-Path $Godot)) { throw "Godot not found at $Godot (winget install GodotEngine.GodotEngine)" }

# 1. Export templates
if (-not (Test-Path "$templatesDir\windows_release_x86_64.exe")) {
    if (-not (Test-Path $TemplatesTpz)) {
        Write-Host "Downloading export templates (~1.2 GB)..."
        New-Item -ItemType Directory -Force (Split-Path $TemplatesTpz) | Out-Null
        Invoke-WebRequest "https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz" -OutFile $TemplatesTpz
    }
    Write-Host "Installing export templates to $templatesDir"
    $tmp = Join-Path $env:TEMP "godot-templates-extract"
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($TemplatesTpz, $tmp)
    New-Item -ItemType Directory -Force $templatesDir | Out-Null
    Copy-Item "$tmp\templates\*" $templatesDir -Force
    Remove-Item -Recurse -Force $tmp
}

# 2. Android: Java + debug keystore in Godot's editor settings
if ($Targets -contains "Android") {
    $settings = "$env:APPDATA\Godot\editor_settings-4.7.tres"
    if (-not (Test-Path "$JavaHome\bin\java.exe")) { throw "JDK not found at $JavaHome (pass -JavaHome)" }
    if (Test-Path $settings) {
        $text = Get-Content $settings -Raw
        $javaPath = $JavaHome.Replace("\", "/")
        if ($text -match 'export/android/java_sdk_path = ""') {
            $text = $text.Replace('export/android/java_sdk_path = ""', "export/android/java_sdk_path = `"$javaPath`"")
            Set-Content $settings $text -NoNewline
            Write-Host "Set Godot's Android java_sdk_path to $javaPath"
        }
        $ks = [regex]::Match($text, 'export/android/debug_keystore = "([^"]+)"').Groups[1].Value
        if ($ks -and -not (Test-Path $ks)) {
            Write-Host "Creating Android debug keystore at $ks"
            New-Item -ItemType Directory -Force (Split-Path $ks) | Out-Null
            & "$JavaHome\bin\keytool.exe" -genkeypair -v -keystore $ks -storepass android -alias androiddebugkey `
                -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US" | Out-Null
        }
    } else {
        Write-Warning "No Godot editor settings yet; open the project in the Godot editor once, then re-run."
    }
    $env:JAVA_HOME = $JavaHome
}

# 3. Export
$out = @{ Windows = "build/windows/Picturesque.exe"; Linux = "build/linux/Picturesque.AppImage"; Android = "build/android/Picturesque.apk" }
foreach ($t in $Targets) {
    $dest = Join-Path $root $out[$t]
    $outDir = Split-Path $dest
    New-Item -ItemType Directory -Force $outDir | Out-Null
    # Linux: export the raw binary to a staging dir, then package it as an AppImage below.
    $exportTo = if ($t -eq "Linux") { Join-Path $root "build/linux-stage/Picturesque.x86_64" } else { $dest }
    New-Item -ItemType Directory -Force (Split-Path $exportTo) | Out-Null
    Remove-Item $exportTo -ErrorAction SilentlyContinue
    # Desktop builds are release builds; Android uses the debug keystore (personal use).
    $mode = if ($t -eq "Android") { "--export-debug" } else { "--export-release" }
    Write-Host "`n=== $t ==="
    & $Godot --headless --path $root $mode $t $exportTo 2>&1 | Where-Object { $_ -match "ERROR|WARNING|error:" -and $_ -notmatch "ObjectDB|resources still in use" }
    if (-not (Test-Path $exportTo)) { throw "$t export failed" }

    if ($t -eq "Linux") {
        # appimagetool is Linux-only; run the packaging script through WSL.
        if (-not (Get-Command wsl -ErrorAction SilentlyContinue)) { throw "WSL is required to build the Linux AppImage" }
        $toWsl = { param($p) (wsl wslpath -a ($p.Replace("\", "/"))).Trim() }
        Remove-Item $dest -ErrorAction SilentlyContinue
        wsl bash (& $toWsl "$root\tools\make-appimage.sh") (& $toWsl $exportTo) (& $toWsl "$root\icon.svg") (& $toWsl $dest)
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $dest)) { throw "AppImage packaging failed" }
        Remove-Item -Recurse -Force (Split-Path $exportTo)
    }

    Copy-Item "$root\picturesque.example.cfg" $outDir -Force
    if (Test-Path "$root\picturesque.cfg") { Copy-Item "$root\picturesque.cfg" $outDir -Force }
    "{0}  {1:N1} MB" -f $dest, ((Get-Item $dest).Length / 1MB)
}

# 4. Optional install
if ($Install -and $Targets -contains "Android") {
    $device = adb devices | Select-Object -Skip 1 | Where-Object { $_ -match "`tdevice$" } | Select-Object -First 1
    if (-not $device) { throw "No adb device connected to install on." }
    $serial = ($device -split "`t")[0]
    $model = (adb -s $serial shell getprop ro.product.model).Trim()
    Write-Host "`nInstalling on $serial ($model)..."
    adb -s $serial install -r (Join-Path $root $out["Android"])

    # Seed /sdcard/Picturesque/picturesque.cfg from the example if the device has none.
    $remoteCfg = "/sdcard/Picturesque/picturesque.cfg"
    $exists = (adb -s $serial shell "[ -f $remoteCfg ] && echo yes || echo no").Trim()
    if ($exists -ne "yes") {
        Write-Host "Creating $remoteCfg from picturesque.example.cfg"
        $tmp = Join-Path ([IO.Path]::GetTempPath()) "picturesque.cfg"
        $cfg = (Get-Content "$root\picturesque.example.cfg" -Raw).Replace('esde_home="~/ES-DE"', 'esde_home="/storage/emulated/0/ES-DE"')
        [IO.File]::WriteAllText($tmp, $cfg)   # UTF-8 without BOM
        adb -s $serial shell mkdir -p /sdcard/Picturesque | Out-Null
        adb -s $serial push $tmp $remoteCfg | Out-Null
        Remove-Item $tmp
    } else {
        Write-Host "$remoteCfg already exists; left unchanged."
    }
}
