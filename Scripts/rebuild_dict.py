#!/usr/bin/env python3
"""
Rebuild Resources/cj.json from OpenVanilla cj.cin + Rime cangjie5.base.

Primary order: OpenVanilla (HKSCS-friendly Traditional Cangjie).
Augment: Rime cangjie5.base single-character mappings not already present.

Usage:
  python3 Scripts/rebuild_dict.py
  python3 Scripts/rebuild_dict.py --rime-base /path/to/cangjie5.base.dict.yaml
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import urllib.request
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_CIN = ROOT / "Resources" / "cj.cin"
DEFAULT_JSON = ROOT / "Resources" / "cj.json"
RIME_BASE_URL = (
	"https://raw.githubusercontent.com/rime/rime-cangjie/master/cangjie5.base.dict.yaml"
)


def parse_cin(path: Path) -> dict[str, list[str]]:
	text = path.read_text(encoding="utf-8")
	table: dict[str, list[str]] = defaultdict(list)
	in_chardef = False
	for raw in text.splitlines():
		line = raw.strip()
		if line.startswith("%chardef") and "begin" in line:
			in_chardef = True
			continue
		if line.startswith("%chardef") and "end" in line:
			in_chardef = False
			continue
		if not in_chardef or not line or line.startswith("#"):
			continue
		parts = line.split()
		if len(parts) < 2:
			continue
		code, char = parts[0].lower(), parts[1]
		if not re.fullmatch(r"[a-z]+", code):
			continue
		if char not in table[code]:
			table[code].append(char)
	return dict(table)


def parse_rime_dict(path: Path) -> dict[str, list[str]]:
	text = path.read_text(encoding="utf-8")
	body = text.split("...\n", 1)[-1] if "...\n" in text else text
	table: dict[str, list[str]] = defaultdict(list)
	for raw in body.splitlines():
		line = raw.strip()
		if not line or line.startswith("#"):
			continue
		parts = line.split("\t")
		if len(parts) < 2:
			continue
		char, code = parts[0], parts[1].lower()
		if len(char) != 1:
			continue
		if "'" in code:
			continue
		if not re.fullmatch(r"[a-z]+", code):
			continue
		if char not in table[code]:
			table[code].append(char)
	return dict(table)


def merge_tables(*tables: dict[str, list[str]]) -> dict[str, list[str]]:
	merged: dict[str, list[str]] = defaultdict(list)
	for table in tables:
		for code, chars in table.items():
			for ch in chars:
				if ch not in merged[code]:
					merged[code].append(ch)
	return dict(merged)


def fetch(url: str, dest: Path) -> None:
	print(f"==> Fetching {url}")
	with urllib.request.urlopen(url, timeout=60) as resp:
		dest.write_bytes(resp.read())
	print(f"    saved {dest} ({dest.stat().st_size} bytes)")


def main() -> int:
	parser = argparse.ArgumentParser(description=__doc__)
	parser.add_argument("--cin", type=Path, default=DEFAULT_CIN)
	parser.add_argument("--out", type=Path, default=DEFAULT_JSON)
	parser.add_argument(
		"--rime-base",
		type=Path,
		default=None,
		help="Local cangjie5.base.dict.yaml (downloads if omitted)",
	)
	parser.add_argument(
		"--skip-rime",
		action="store_true",
		help="Build from OpenVanilla cj.cin only",
	)
	args = parser.parse_args()

	if not args.cin.is_file():
		print(f"Missing CIN: {args.cin}", file=sys.stderr)
		return 1

	ov = parse_cin(args.cin)
	print(f"OpenVanilla cj.cin: codes={len(ov)} chars={sum(len(v) for v in ov.values())}")

	tables = [ov]
	if not args.skip_rime:
		rime_path = args.rime_base
		if rime_path is None:
			cache = ROOT / "Resources" / "cangjie5.base.dict.yaml"
			if not cache.is_file():
				fetch(RIME_BASE_URL, cache)
			rime_path = cache
		if not rime_path.is_file():
			print(f"Missing Rime base: {rime_path}", file=sys.stderr)
			return 1
		rime = parse_rime_dict(rime_path)
		print(
			f"Rime cangjie5.base: codes={len(rime)} chars={sum(len(v) for v in rime.values())}"
		)
		tables.append(rime)

	merged = merge_tables(*tables)
	# Stable key order for reproducible JSON
	obj = {k: merged[k] for k in sorted(merged.keys())}
	codes = len(obj)
	chars = sum(len(v) for v in obj.values())
	args.out.write_text(json.dumps(obj, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
	print(f"Wrote {args.out}: codes={codes} chars={chars}")
	for sample in ("a", "b", "l", "on", "onf", "hqi", "ohvf"):
		print(f"  {sample} → {obj.get(sample)}")
	return 0


if __name__ == "__main__":
	raise SystemExit(main())
