#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_SRC="$ROOT/build/JumpCangjie.app"
DEST_DIR="$HOME/Library/Input Methods"
DEST="$DEST_DIR/JumpCangjie.app"

if [[ ! -d "$APP_SRC" ]]; then
	echo "Missing $APP_SRC — run Scripts/build.sh first" >&2
	exit 1
fi

mkdir -p "$DEST_DIR"

# Stop running IMK server so the new binary is what launches next
pkill -f 'JumpCangjie.app/Contents/MacOS/JumpCangjie' 2>/dev/null || true
sleep 0.5

rm -rf "$DEST"
cp -R "$APP_SRC" "$DEST"
codesign --force --deep --sign - "$DEST"

echo "==> Installed: $DEST"

# Launch once so IMK / LaunchServices notice it
open "$DEST" || true
sleep 1

# Best-effort register via Carbon TIS (helper)
swift - <<'SWIFT' || true
import Carbon
import Foundation

let path = NSString(string: ("\(NSHomeDirectory())/Library/Input Methods/JumpCangjie.app" as NSString).expandingTildeInPath)
let url = URL(fileURLWithPath: path as String) as CFURL
let status = TISRegisterInputSource(url)
print("[JumpCangjie] TISRegisterInputSource status=\(status)")
SWIFT

echo "==> Install done"
