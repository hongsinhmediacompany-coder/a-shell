#!/usr/bin/env python3
"""Phase 4 demo: print a clean JSON object on stdout for Shortcuts to capture."""

from __future__ import annotations

import json
import os
import platform
import sys
from datetime import datetime, timezone


def main() -> int:
    payload = {
        "ok": True,
        "task": "echo-json-demo",
        "ts": datetime.now(timezone.utc).isoformat(),
        "python": sys.version.split()[0],
        "platform": platform.platform(),
        "home": os.environ.get("HOME"),
        "argv": sys.argv[1:],
    }
    print(json.dumps(payload, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
