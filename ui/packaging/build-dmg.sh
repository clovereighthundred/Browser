#!/bin/bash
set -euo pipefail

packaging_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
package_dir="$(dirname "$packaging_dir")"
repo_dir="$(dirname "$package_dir")"
output_dir="$package_dir/dist"
build_args=(--package-path "$package_dir" --configuration release --product Browser "$@")

swift build "${build_args[@]}"
binary_dir="$(swift build "${build_args[@]}" --show-bin-path)"

mkdir -p "$output_dir"
stage="$(mktemp -d "$output_dir/.package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT

venv="$package_dir/.build/packaging-venv"
if [[ ! -x "$venv/bin/python" ]]; then
    python3.13 -m venv "$venv"
fi
"$venv/bin/python" -m pip install --disable-pip-version-check -r "$repo_dir/backend/requirements.txt" 'pyinstaller>=6.14,<7'
"$venv/bin/python" -m PyInstaller --noconfirm --onedir --windowed --name BrowserBackend \
    --osx-bundle-identifier com.clovereighthundred.browser.backend --paths "$repo_dir" \
    --distpath "$stage/backend" --workpath "$stage/work" --specpath "$stage" \
    --hidden-import uvicorn.loops.asyncio --hidden-import uvicorn.protocols.http.h11_impl \
    --hidden-import uvicorn.lifespan.on "$packaging_dir/backend_main.py"

volume="$stage/volume"
app="$volume/Browser.app"
helper="$app/Contents/Helpers/BrowserBackend.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
install -m 755 "$binary_dir/Browser" "$app/Contents/MacOS/Browser"
install -m 644 "$packaging_dir/Info.plist" "$app/Contents/Info.plist"
install -m 644 "$packaging_dir/Browser.icns" "$app/Contents/Resources/Browser.icns"
ditto "$stage/backend/BrowserBackend.app" "$helper"
if [[ "$(lipo -archs "$helper/Contents/MacOS/BrowserBackend")" != "$(lipo -archs "$binary_dir/Browser")" ]]; then
    printf 'Build Browser and its backend helper for the same architecture.\n' >&2
    exit 1
fi
ln -s /Applications "$volume/Applications"

codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

image="$stage/Browser.dmg"
hdiutil create -volname Browser -srcfolder "$volume" -format UDZO "$image"
hdiutil verify "$image"
mv -f "$image" "$output_dir/Browser.dmg"
printf 'Created %s\n' "$output_dir/Browser.dmg"
