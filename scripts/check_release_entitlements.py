#!/usr/bin/env python3
"""Fail if Release entitlements contain anything beyond the three sandbox keys."""

from __future__ import annotations

import argparse
import plistlib
import subprocess
import sys
from pathlib import Path

ALLOWED = {
    "com.apple.security.app-sandbox",
    "com.apple.security.files.user-selected.read-write",
    "com.apple.security.files.bookmarks.app-scope",
}

FORBIDDEN_SUBSTRINGS = (
    "temporary-exception",
    "network.server",
    "network.client",
    "get-task-allow",
)


def load_plist(data: bytes) -> dict:
    if not data.strip():
        raise SystemExit("entitlements payload is empty")
    return plistlib.loads(data)


def keys_from_file(path: Path) -> set[str]:
    return set(load_plist(path.read_bytes()).keys())


def keys_from_signed_app(app: Path) -> set[str]:
    result = subprocess.run(
        ["codesign", "-d", "--entitlements", ":-", str(app)],
        check=False,
        capture_output=True,
    )
    payload = result.stdout or result.stderr
    if result.returncode != 0 and not payload.strip():
        sys.stderr.write(result.stderr.decode("utf-8", "replace"))
        raise SystemExit(f"codesign failed for {app}")
    # codesign may prefix the plist with a human-readable header.
    start = payload.find(b"<?xml")
    if start == -1:
        start = payload.find(b"<plist")
    if start == -1:
        start = payload.find(b"bplist")
    if start == -1:
        raise SystemExit(f"no entitlements plist in codesign output for {app}:\n{payload!r}")
    return set(load_plist(payload[start:]).keys())


def check(label: str, keys: set[str]) -> None:
    extra = sorted(keys - ALLOWED)
    missing = sorted(ALLOWED - keys)
    forbidden = sorted(
        key for key in keys if any(token in key for token in FORBIDDEN_SUBSTRINGS)
    )
    problems = []
    if extra:
        problems.append(f"unexpected keys: {', '.join(extra)}")
    if missing:
        problems.append(f"missing keys: {', '.join(missing)}")
    if forbidden:
        problems.append(f"forbidden keys: {', '.join(forbidden)}")
    if problems:
        raise SystemExit(f"{label}: " + "; ".join(problems))
    print(f"{label}: only the three sandbox keys ({', '.join(sorted(keys))})")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--source",
        action="append",
        default=[],
        help="Entitlements plist to check (Release source file).",
    )
    parser.add_argument("--app", help="Signed .app bundle whose embedded entitlements are checked.")
    args = parser.parse_args()
    if not args.source and not args.app:
        raise SystemExit("pass --source and/or --app")
    for source in args.source:
        path = Path(source)
        check(str(path), keys_from_file(path))
    if args.app:
        app = Path(args.app)
        if not app.exists():
            raise SystemExit(f"app bundle not found: {app}")
        check(str(app), keys_from_signed_app(app))


if __name__ == "__main__":
    main()
