#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
APP="$BUILD/JumpCangjie.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RES="$CONTENTS/Resources"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
TARGET="arm64-apple-macos13.0"

echo "==> Cleaning $BUILD"
rm -rf "$BUILD"
mkdir -p "$MACOS" "$RES"

echo "==> Compiling JumpCangjie (arm64, macOS 13+)"
swiftc -O \
	-target "$TARGET" \
	-sdk "$SDK" \
	-framework Cocoa \
	-framework InputMethodKit \
	-framework Carbon \
	"$ROOT/Sources/JumpCangjieDebug.swift" \
	"$ROOT/Sources/CangjieDictionary.swift" \
	"$ROOT/Sources/JumpCangjieInputController.swift" \
	"$ROOT/Sources/main.swift" \
	-o "$MACOS/JumpCangjie"

echo "==> Assembling bundle"
cp "$ROOT/Info.plist" "$CONTENTS/Info.plist"
echo -n 'APPL????' > "$CONTENTS/PkgInfo"
cp "$ROOT/Resources/cj.json" "$RES/cj.json"
cp "$ROOT/Resources/cj.cin" "$RES/cj.cin"
if [[ -f "$ROOT/Resources/icon.tiff" ]]; then
	cp "$ROOT/Resources/icon.tiff" "$RES/icon.tiff"
fi
for lproj in zh-Hant.lproj en.lproj; do
	if [[ -d "$ROOT/Resources/$lproj" ]]; then
		mkdir -p "$RES/$lproj"
		cp "$ROOT/Resources/$lproj/"* "$RES/$lproj/" 2>/dev/null || true
	fi
done

# Ad-hoc codesign so macOS will launch the IMK server
echo "==> Codesigning (ad-hoc)"
codesign --force --deep --sign - "$APP"

echo "==> Built: $APP"
plutil -lint "$CONTENTS/Info.plist"
defaults read "$CONTENTS/Info.plist" tsInputMethodCharacterRepertoireKey
ls -la "$MACOS/JumpCangjie" "$RES/cj.json"
file "$MACOS/JumpCangjie"
