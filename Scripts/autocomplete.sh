#!/bin/bash
set -euo pipefail

# This build phase runs for both standard and autocomplete-enabled builds.
case "${NITRILE_LATEX_BACKEND:-pdflatex}" in
    pdflatex|latexmk) ;;
    *) echo "error: NITRILE_LATEX_BACKEND must be pdflatex or latexmk"; exit 1 ;;
esac

helper="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH/Helpers/texlab"
notices="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/AutocompleteNotices"
if [[ "${NITRILE_AUTOCOMPLETE:-NO}" != YES ]]; then
    # A previous build in this products directory may have opted in.
    rm -f "$helper" "$notices"
    exit 0
fi

version=5.26.0
cache="${HOME}/Library/Caches/dev.nitrile.editor/texlab/$version"
package="$SRCROOT/Autocomplete"
output="$TARGET_TEMP_DIR/TexCompletion"
mkdir -p "$cache" "$output" "$(dirname "$helper")" "$(dirname "$notices")"
work=$(mktemp -d "$output/stage.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mode=debug
if [[ "$CONFIGURATION" == Release ]]; then mode=release; fi
helpers=()
libraries=()
for arch in $ARCHS; do
    case "$arch" in
        arm64) platform=aarch64; digest=af7972ffd230711ba04ada9b69cc32ce9111d9196ba69538062872faefdbee56 ;;
        x86_64) platform=x86_64; digest=6091611f756b28e1a57612b130c196df4b0bb6e22dde5cf5d890578513397daf ;;
        *) echo "error: No pinned TexLab release for $arch"; exit 1 ;;
    esac
    name="texlab-$platform-macos.tar.gz"
    archive="$cache/$name"
    verify() {
        [[ -f "$1" ]] && [[ $(shasum -a 256 < "$1" | awk '{print $1}') == "$digest" ]]
    }
    if ! verify "$archive"; then
        curl -fsSL --retry 3 --proto '=https' --proto-redir '=https' \
            "https://github.com/latex-lsp/texlab/releases/download/v$version/$name" -o "$work/$name"
        verify "$work/$name" || { echo "error: TexLab checksum mismatch"; exit 1; }
        mv "$work/$name" "$archive"
    fi
    tar -xOf "$archive" texlab > "$work/texlab-$arch"
    helpers+=("$work/texlab-$arch")

    args=(--package-path "$package" --scratch-path "$PROJECT_TEMP_DIR/CompletionPackages"
        --disable-automatic-resolution --arch "$arch" -c "$mode")
    xcrun swift build "${args[@]}" --product TexCompletion
    bin=$(xcrun swift build "${args[@]}" --show-bin-path)
    libraries+=("$bin/libTexCompletion.a")
    # Present one module search path to Xcode for single and universal builds.
    for module in "$bin"/Modules/*.swiftmodule; do
        dest="$output/$(basename "$module")"
        mkdir -p "$dest"
        cp "$module" "$dest/$arch-apple-macos.swiftmodule"
    done
    cp "$bin/FNMDefinitions.build/module.modulemap" "$output/module.modulemap"
done
xcrun lipo -create "${libraries[@]}" -output "$output/libTexCompletion.a"
xcrun lipo -create "${helpers[@]}" -output "$work/texlab"
chmod 755 "$work/texlab"
if [[ "$CODE_SIGNING_ALLOWED" != NO ]]; then
    codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$work/texlab"
fi
install -m 755 "$work/texlab" "$helper"
{
    echo "TexLab $version https://github.com/latex-lsp/texlab/tree/v$version"
    cat "$package/TexLab-LICENSE"
    for license in "$PROJECT_TEMP_DIR"/CompletionPackages/checkouts/*/LICENSE*; do
        printf '\n%s\n' "$(basename "$(dirname "$license")")"
        cat "$license"
    done
} > "$notices"
