#!/bin/bash
# Run after flutter build macos --release.
set -euo pipefail
cd "$(dirname "$0")/.."
name="Hello Devswire"
app="build/macos/Build/Products/Release/$name.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
codesign --verify --deep --strict "$app"
out="$PWD/build/distributions"
work=$(mktemp -d "${TMPDIR:-/tmp}/hello-package.XXXXXX")
mkdir -p "$out" "$work/root" "$work/image"
ditto "$app" "$work/root/$name.app"
pkgbuild --analyze --root "$work/root" "$work/components.plist"
# Install to Applications even when Xcode build copies exist elsewhere.
python3 - "$work/components.plist" <<'PY'
import plistlib, sys
path = sys.argv[1]
with open(path, 'rb') as f:
    items = plistlib.load(f)
for item in items:
    item['BundleIsRelocatable'] = False
with open(path, 'wb') as f:
    plistlib.dump(items, f)
PY
pkg="Install $name.pkg"
pkgbuild --root "$work/root" --component-plist "$work/components.plist" \
  --identifier com.devswire.helloApp.installer --version "$version" \
  --install-location /Applications --ownership recommended "$work/image/$pkg"
base="Hello-Devswire-$version"
pkgutil --payload-files "$work/image/$pkg" > "$work/payload.txt"
grep -Fq "$name.app/Contents/MacOS/$name" "$work/payload.txt"
hdiutil create -volname "$name Installer" -srcfolder "$work/image" -fs HFS+ \
  -format UDZO "$work/$base.dmg"
hdiutil verify "$work/$base.dmg"
ditto "$work/image/$pkg" "$out/$base.pkg"
ditto "$work/$base.dmg" "$out/$base.dmg"
