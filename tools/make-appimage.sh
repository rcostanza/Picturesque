#!/usr/bin/env bash
# Packages an exported Godot Linux binary as an AppImage.
# Run on Linux, or from Windows through WSL (build.ps1 does that).
#
# Usage: tools/make-appimage.sh <exported binary> <icon.svg> <output.AppImage>
set -euo pipefail

bin=$1
icon=$2
out=$3

cache="${XDG_CACHE_HOME:-$HOME/.cache}/picturesque"
tool="$cache/appimagetool-x86_64.AppImage"
if [ ! -x "$tool" ]; then
    echo "Downloading appimagetool..."
    mkdir -p "$cache"
    curl -fsSL -o "$tool.part" \
        https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage
    chmod +x "$tool.part"
    mv "$tool.part" "$tool"
fi

# Stage on a native Linux filesystem so permissions and symlinks are real
# (a Windows drive mounted in WSL has neither).
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="$work/Picturesque.AppDir"
mkdir -p "$app/usr/bin"

install -m 755 "$bin" "$app/usr/bin/Picturesque"
cp "$icon" "$app/picturesque.svg"
ln -s picturesque.svg "$app/.DirIcon"

cat > "$app/picturesque.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Picturesque
Comment=Game launcher
Exec=Picturesque
Icon=picturesque
Categories=Game;
Terminal=false
EOF

cat > "$app/AppRun" <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
exec "$HERE/usr/bin/Picturesque" "$@"
EOF
chmod 755 "$app/AppRun"

# APPIMAGE_EXTRACT_AND_RUN: appimagetool is itself an AppImage; this avoids
# needing FUSE (not available in WSL by default).
ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$tool" --no-appstream "$app" "$work/out.AppImage"
mkdir -p "$(dirname "$out")"
cp "$work/out.AppImage" "$out"
chmod 755 "$out" 2>/dev/null || true
