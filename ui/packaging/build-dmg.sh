#!/bin/bash
set -euo pipefail

# Builds a universal (Intel and Apple silicon) disk image by default.
# Pass --arch x86_64 or --arch arm64 for a smaller single-architecture image.
packaging_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
package_dir="$(dirname "$packaging_dir")"
repo_dir="$(dirname "$package_dir")"
output_dir="$package_dir/dist"
build_args=(--package-path "$package_dir" --configuration release --product Browser)
archs=()
while (( $# )); do
    case "$1" in
        --arch) archs+=("${2:?--arch needs x86_64 or arm64}"); shift 2 ;;
        *) build_args+=("$1"); shift ;;
    esac
done
(( ${#archs[@]} )) || archs=(x86_64 arm64)
case "${archs[*]}" in
    x86_64) target_arch=x86_64; image_name=Browser.dmg ;;
    arm64) target_arch=arm64; image_name=Browser-arm64.dmg ;;
    'x86_64 arm64' | 'arm64 x86_64') target_arch=universal2; image_name=Browser-universal.dmg ;;
    *) printf 'Supported architectures are x86_64 and arm64.\n' >&2; exit 1 ;;
esac
signing_identity="${BROWSER_SIGNING_IDENTITY:-}"
notary_profile="${BROWSER_NOTARY_PROFILE:-}"

if [[ -n "$signing_identity" && -z "$notary_profile" || -z "$signing_identity" && -n "$notary_profile" ]]; then
    printf 'Set both BROWSER_SIGNING_IDENTITY and BROWSER_NOTARY_PROFILE for a notarized build.\n' >&2
    exit 1
fi

# SwiftPM needs full Xcode to build both slices at once, so build each and merge them.
binaries=()
for arch in "${archs[@]}"; do
    swift build "${build_args[@]}" --arch "$arch"
    binaries+=("$(swift build "${build_args[@]}" --arch "$arch" --show-bin-path)/Browser")
done

mkdir -p "$output_dir"
stage="$(mktemp -d "$output_dir/.package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
lipo -create "${binaries[@]}" -output "$stage/Browser"

venv="$package_dir/.build/packaging-venv"
if [[ ! -x "$venv/bin/python" ]]; then
    python3.13 -m venv "$venv"
fi
"$venv/bin/python" -m pip install --disable-pip-version-check -r "$repo_dir/backend/requirements.txt" 'pyinstaller>=6.14,<7'
freeze_args=(--target-architecture "$target_arch")
if [[ -n "$signing_identity" ]]; then
    freeze_args+=(--codesign-identity "$signing_identity")
fi
if [[ "$target_arch" != "$(uname -m)" ]]; then
    # pip installs only the host's native extension. Bundle one covering every target instead.
    core_version="$("$venv/bin/python" -c 'from importlib.metadata import version; print(version("pydantic-core"))')"
    extension_name="$("$venv/bin/python" -c 'import sysconfig; print("_pydantic_core" + sysconfig.get_config_var("EXT_SUFFIX"))')"
    extensions=()
    for arch in "${archs[@]}"; do
        "$venv/bin/python" -m pip download --disable-pip-version-check --no-deps --only-binary=:all: \
            --platform "macosx_11_0_$arch" --dest "$stage/wheels/$arch" "pydantic-core==$core_version"
        mkdir -p "$stage/native/$arch"
        unzip -j "$stage/wheels/$arch/"*.whl "pydantic_core/$extension_name" -d "$stage/native/$arch"
        extensions+=("$stage/native/$arch/$extension_name")
    done
    lipo -create "${extensions[@]}" -output "$stage/native/$extension_name"
    freeze_args+=(--exclude-module pydantic_core._pydantic_core
                  --add-binary "$stage/native/$extension_name:pydantic_core")
fi
"$venv/bin/python" -m PyInstaller --noconfirm --onedir --windowed --name BrowserBackend \
    --osx-bundle-identifier com.clovereighthundred.browser.backend --paths "$repo_dir" \
    --distpath "$stage/backend" --workpath "$stage/work" --specpath "$stage" \
    --hidden-import uvicorn.loops.asyncio --hidden-import uvicorn.protocols.http.h11_impl \
    --hidden-import uvicorn.lifespan.on "${freeze_args[@]}" "$packaging_dir/backend_main.py"

volume="$stage/volume"
app="$volume/Browser.app"
helper="$app/Contents/Helpers/BrowserBackend.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
install -m 755 "$stage/Browser" "$app/Contents/MacOS/Browser"
install -m 644 "$packaging_dir/Info.plist" "$app/Contents/Info.plist"
install -m 644 "$packaging_dir/Browser.icns" "$app/Contents/Resources/Browser.icns"
ditto "$stage/backend/BrowserBackend.app" "$helper"
# One single-architecture library is enough to break the backend on the other kind of Mac.
while IFS= read -r -d '' file; do
    lipo -archs "$file" >/dev/null 2>&1 || continue
    if ! lipo "$file" -verify_arch "${archs[@]}"; then
        printf 'Missing an architecture (%s needed): %s\n' "${archs[*]}" "$file" >&2
        exit 1
    fi
done < <(find "$app" -type f -print0)
ln -s /Applications "$volume/Applications"

if [[ -n "$signing_identity" ]]; then
    codesign --force --sign "$signing_identity" --options runtime --timestamp "$app"
else
    codesign --force --sign - "$app"
fi
codesign --verify --deep --strict "$app"

image="$stage/$image_name"
hdiutil create -volname Browser -srcfolder "$volume" -format UDZO "$image"
if [[ -n "$signing_identity" ]]; then
    codesign --sign "$signing_identity" --timestamp "$image"
    receipt="$stage/notarization.json"
    xcrun notarytool submit "$image" --keychain-profile "$notary_profile" --wait --output-format json > "$receipt"
    if [[ "$(plutil -extract status raw -o - "$receipt")" != Accepted ]]; then
        cat "$receipt" >&2
        printf 'Notarization did not accept the disk image. Use notarytool log with the submission ID above.\n' >&2
        exit 1
    fi
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
fi
hdiutil verify "$image"
mv -f "$image" "$output_dir/$image_name"
printf 'Created %s\n' "$output_dir/$image_name"
