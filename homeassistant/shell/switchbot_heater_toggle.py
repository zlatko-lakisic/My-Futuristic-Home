#!/usr/bin/env python3
"""Send SwitchBot IR 'Toggle Power' for the office heater remote.

Reads token/secret from HA config_entries (switchbotremote). Prints only
status/message. Exit 0 on SwitchBot statusCode 100.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import ssl
import sys
import time
import uuid
import urllib.error
import urllib.request
from pathlib import Path

DEVICE_ID = "01-202601112158-64409497"
COMMAND = "Toggle Power"
CONFIG_ENTRIES = Path("/config/.storage/core.config_entries")


def _load_creds() -> tuple[str, str, str]:
    data = json.loads(CONFIG_ENTRIES.read_text(encoding="utf-8"))
    for entry in data.get("data", {}).get("entries", []):
        if entry.get("domain") != "switchbotremote":
            continue
        d = entry.get("data") or {}
        token = d.get("token")
        secret = d.get("secret")
        host = d.get("host") or "https://api.switch-bot.com"
        if token and secret:
            return str(token), str(secret), str(host).rstrip("/")
    raise RuntimeError("switchbotremote credentials not found in config_entries")


def _headers(token: str, secret: str) -> dict[str, str]:
    timestamp = str(int(round(time.time() * 1000)))
    nonce = str(uuid.uuid4())
    sign = base64.b64encode(
        hmac.new(
            secret.encode(),
            f"{token}{timestamp}{nonce}".encode(),
            hashlib.sha256,
        ).digest()
    ).decode()
    return {
        "Authorization": token,
        "t": timestamp,
        "sign": sign,
        "nonce": nonce,
        "Content-Type": "application/json",
    }


def main() -> int:
    try:
        token, secret, host = _load_creds()
    except Exception as exc:
        print(f"creds_error: {exc}", file=sys.stderr)
        return 2

    body = {
        "commandType": "customize",
        "command": COMMAND,
        "parameter": "default",
    }
    req = urllib.request.Request(
        f"{host}/v1.1/devices/{DEVICE_ID}/commands",
        data=json.dumps(body).encode(),
        headers=_headers(token, secret),
        method="POST",
    )
    try:
        with urllib.request.urlopen(
            req, context=ssl.create_default_context(), timeout=30
        ) as resp:
            payload = json.loads(resp.read().decode())
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode(errors="replace")[:300]
        print(f"http_{exc.code}: {detail}", file=sys.stderr)
        return 1
    except Exception as exc:
        print(f"request_error: {exc}", file=sys.stderr)
        return 1

    status = payload.get("statusCode")
    message = payload.get("message")
    print(f"status={status} message={message}")
    return 0 if status == 100 else 1


if __name__ == "__main__":
    raise SystemExit(main())
