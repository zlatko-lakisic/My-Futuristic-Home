#!/usr/bin/env python3
"""Pull CrowdSec decisions JSON from the Traefik LAN export into HA www."""
from __future__ import annotations

import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

SRC = "http://192.168.89.6:6281/crowdsec-decisions.json"
OUT = Path("/config/www/edge-security/decisions.json")
TIMEOUT = 30


def main() -> int:
    OUT.parent.mkdir(parents=True, exist_ok=True)
    try:
        with urllib.request.urlopen(SRC, timeout=TIMEOUT) as resp:
            raw = resp.read()
    except (urllib.error.URLError, TimeoutError) as exc:
        print(f"ERROR fetch failed: {exc}")
        return 1

    try:
        data = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        print(f"ERROR bad json: {exc}")
        return 1

    if not isinstance(data, dict) or not isinstance(data.get("decisions"), list):
        print("ERROR unexpected payload shape")
        return 1

    tmp = OUT.with_suffix(".json.tmp")
    tmp.write_bytes(json.dumps(data, separators=(",", ":"), ensure_ascii=False).encode("utf-8"))
    tmp.replace(OUT)
    print(f"OK total={data.get('total', len(data['decisions']))} path={OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
