#!/bin/zsh
set -euo pipefail

# Offline smoke: installed dictionary coverage + prefix behaviour.
JSON="${HOME}/Library/Input Methods/JumpCangjie.app/Contents/Resources/cj.json"
if [[ ! -f "$JSON" ]]; then
	echo "Missing installed cj.json at $JSON" >&2
	exit 1
fi

python3 - <<'PY'
import json, sys
from pathlib import Path

p = Path.home() / "Library/Input Methods/JumpCangjie.app/Contents/Resources/cj.json"
d = json.loads(p.read_text(encoding="utf-8"))
assert d.get("a", [None])[0] == "日", d.get("a")
assert d.get("b", [None])[0] == "月", d.get("b")
assert d.get("onf", [None])[0] == "你", d.get("onf")
assert d.get("hqi", [None])[0] == "我", d.get("hqi")
assert d.get("ohvf", [None])[0] == "係", d.get("ohvf")

codes = sorted(d.keys(), key=lambda c: (len(c), c))
LIMIT = 50

def cands(key: str):
	result, seen = [], set()
	for ch in d.get(key, []):
		if ch not in seen:
			seen.add(ch)
			result.append(ch)
	for other in codes:
		if other.startswith(key) and other != key:
			for ch in d[other]:
				if ch not in seen:
					seen.add(ch)
					result.append(ch)
					if len(result) >= LIMIT:
						return result
	return result

a = cands("a")
on = cands("on")
ohv = cands("ohv")
assert len(a) >= 20 and a[0] == "日", a[:10]
assert "你" in on, on[:20]
assert "係" in ohv, ohv
print(f"OK: codes={len(d)} chars={sum(len(v) for v in d.values())}")
print(f"  prefix a → {len(a)} e.g. {''.join(a[:12])}…")
print(f"  prefix on → {len(on)} e.g. {''.join(on[:12])}…")
print(f"  prefix ohv → {''.join(ohv)}")
PY

DEBUG_ON=0
if [[ "${JUMPCANGJIE_DEBUG:-}" == "1" ]] || [[ -f "${HOME}/.config/jumpcangjie/debug" ]]; then
	DEBUG_ON=1
fi

LOG="${HOME}/Library/Logs/JumpCangjie.log"
if [[ "$DEBUG_ON" -eq 0 ]]; then
	echo "JumpCangjie debug logging is disabled (default). Enable with JUMPCANGJIE_DEBUG=1 or ~/.config/jumpcangjie/debug"
else
	echo "JumpCangjie debug logging is enabled"
	if [[ -f "$LOG" ]]; then
		echo "---- recent JumpCangjie.log ----"
		tail -20 "$LOG"
	else
		echo "(debug enabled, but no $LOG yet — type once after selecting Jump倉頡)"
	fi
fi

ps aux | grep -F 'JumpCangjie.app/Contents/MacOS/JumpCangjie' | grep -v grep || echo "(JumpCangjie process not running — open the .app or select the input source)"
