#!/usr/bin/env sh
# Local HTTP listener mirroring a-Shell relay POST /run for Linux/server hosts.
# Default: bind 127.0.0.1 + X-Token. LAN requires --allow-lan.
# Response JSON: {"stdout":"...","stderr":"...","status":0}
# Commands run via sh -c (not ios_system). Requires python3 (or python).
#
# Usage:
#   ./start-host-relay.sh
#   HOST_RELAY_TOKEN=dev-only ./start-host-relay.sh --port 8767
#   ./start-host-relay.sh --allow-lan --bind 0.0.0.0   # trusted networks only
#
# Env: HOST_RELAY_TOKEN / RELAY_TOKEN / TOKEN, PORT, BIND, WORKSPACE_ROOT

set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd) || ROOT=.

PORT=${PORT:-8767}
BIND=${BIND:-127.0.0.1}
ALLOW_LAN=0
TOKEN_ARG=${TOKEN:-}
PERSIST_TOKEN_FILE=
MAX_QUEUE=${MAX_QUEUE:-8}
WORKSPACE_ROOT=${WORKSPACE_ROOT:-$ROOT}

usage() {
  cat <<'EOF'
Usage: start-host-relay.sh [options]
  --port N              Listen port (default 8767)
  --bind ADDR           Bind address (default 127.0.0.1)
  --allow-lan           Opt-in to non-loopback bind
  --token STR           X-Token (else HOST_RELAY_TOKEN / RELAY_TOKEN / mint)
  --persist-token FILE  Write token to FILE (gitignored patterns preferred)
  --max-queue N         Max concurrent /run jobs (default 8 → 503)
  --workspace-root DIR  Base for relative X-Cwd (default: this directory)
  -h, --help            Show help
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --port) PORT=$2; shift 2 ;;
    --bind) BIND=$2; shift 2 ;;
    --allow-lan) ALLOW_LAN=1; shift ;;
    --token) TOKEN_ARG=$2; shift 2 ;;
    --persist-token) PERSIST_TOKEN_FILE=$2; shift 2 ;;
    --max-queue) MAX_QUEUE=$2; shift 2 ;;
    --workspace-root) WORKSPACE_ROOT=$2; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *)
      printf '%s\n' "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

PY=
if command -v python3 >/dev/null 2>&1; then
  PY=python3
elif command -v python >/dev/null 2>&1; then
  PY=python
else
  printf '%s\n' "python3 (or python) required for start-host-relay.sh" >&2
  exit 1
fi

export HOST_RELAY_PORT="$PORT"
export HOST_RELAY_BIND="$BIND"
export HOST_RELAY_ALLOW_LAN="$ALLOW_LAN"
export HOST_RELAY_TOKEN_ARG="$TOKEN_ARG"
export HOST_RELAY_PERSIST_TOKEN_FILE="$PERSIST_TOKEN_FILE"
export HOST_RELAY_MAX_QUEUE="$MAX_QUEUE"
export HOST_RELAY_WORKSPACE_ROOT="$WORKSPACE_ROOT"
# Pass through existing env tokens for the Python process.
export HOST_RELAY_TOKEN="${HOST_RELAY_TOKEN:-}"
export RELAY_TOKEN="${RELAY_TOKEN:-}"

exec "$PY" - <<'PY'
import base64
import json
import os
import secrets
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote

PORT = int(os.environ.get("HOST_RELAY_PORT", "8767"))
BIND = os.environ.get("HOST_RELAY_BIND", "127.0.0.1").strip() or "127.0.0.1"
ALLOW_LAN = os.environ.get("HOST_RELAY_ALLOW_LAN", "0") == "1"
TOKEN_ARG = os.environ.get("HOST_RELAY_TOKEN_ARG", "").strip()
PERSIST = os.environ.get("HOST_RELAY_PERSIST_TOKEN_FILE", "").strip()
MAX_QUEUE = max(1, min(32, int(os.environ.get("HOST_RELAY_MAX_QUEUE", "8"))))
WORKSPACE = Path(os.environ.get("HOST_RELAY_WORKSPACE_ROOT", ".")).resolve()

BODY_LIMIT = 1 * 1024 * 1024
HEADER_LIMIT = 16 * 1024
OUTPUT_LIMIT = 8 * 1024 * 1024
OUTPUT_LIMIT_MSG = "relay: command output exceeded 8 MiB; redirect output to a file.\n"

active_lock = threading.Lock()
active = 0


def is_loopback(addr: str) -> bool:
    a = (addr or "").strip().lower()
    return a in ("127.0.0.1", "::1", "localhost")


def get_or_create_token() -> str:
    if TOKEN_ARG:
        return TOKEN_ARG
    for key in ("HOST_RELAY_TOKEN", "RELAY_TOKEN"):
        val = os.environ.get(key, "").strip()
        if val:
            return val
    raw = secrets.token_bytes(24)
    return base64.b64encode(raw).decode("ascii").replace("+", "x").replace("/", "x").replace("=", "x")


def token_match(expected, provided):
    exp = (expected or "").encode("utf-8")
    got = (provided or "").encode("utf-8")
    length = max(len(exp), len(got))
    diff = len(exp) ^ len(got)
    for i in range(length):
        a = exp[i] if i < len(exp) else 0
        b = got[i] if i < len(got) else 0
        diff |= a ^ b
    return diff == 0


def resolve_cwd(header):
    if not header or not header.strip():
        return WORKSPACE
    decoded = unquote(header.strip())
    if "\x00" in decoded:
        raise ValueError("invalid X-Cwd")
    p = Path(decoded)
    if not p.is_absolute():
        p = WORKSPACE / p
    full = p.resolve()
    if not full.is_dir():
        raise ValueError("X-Cwd is not a directory")
    return full


def run_command(command, cwd):
    """Return (exceeded, stdout, stderr, status)."""
    with tempfile.TemporaryDirectory(prefix="host-relay-") as tmp:
        out_path = Path(tmp) / "stdout.txt"
        err_path = Path(tmp) / "stderr.txt"
        with open(out_path, "wb") as out_f, open(err_path, "wb") as err_f:
            proc = subprocess.Popen(
                ["sh", "-c", command],
                cwd=str(cwd),
                stdin=subprocess.DEVNULL,
                stdout=out_f,
                stderr=err_f,
            )
            status = proc.wait()
        out_size = out_path.stat().st_size
        err_size = err_path.stat().st_size
        if out_size > OUTPUT_LIMIT or err_size > OUTPUT_LIMIT:
            return True, "", "", status
        stdout = out_path.read_bytes().decode("utf-8", errors="replace").replace("\r\n", "\n").replace("\r", "\n")
        stderr = err_path.read_bytes().decode("utf-8", errors="replace").replace("\r\n", "\n").replace("\r", "\n")
        return False, stdout, stderr, status


AUTH_TOKEN = get_or_create_token()
os.environ["HOST_RELAY_TOKEN"] = AUTH_TOKEN

if PERSIST:
    persist_path = Path(PERSIST)
    persist_path.parent.mkdir(parents=True, exist_ok=True)
    persist_path.write_text(AUTH_TOKEN, encoding="ascii")
    print(f"Token written to {persist_path} (gitignored — do not commit).", flush=True)

if not WORKSPACE.is_dir():
    print(f"WorkspaceRoot is not a directory: {WORKSPACE}", file=sys.stderr)
    sys.exit(1)

if not ALLOW_LAN:
    if not is_loopback(BIND):
        print(
            f"Default auth model is loopback-only. Pass --allow-lan to bind '{BIND}' "
            "(anyone with the token can run host commands). Prefer 127.0.0.1.",
            file=sys.stderr,
        )
        sys.exit(1)
else:
    if is_loopback(BIND):
        print(f"WARNING: --allow-lan set but bind is still loopback ({BIND}). Use --bind 0.0.0.0 for LAN.", flush=True)
    else:
        print(
            f"WARNING: LAN bind enabled ({BIND}). Token holders on the network can execute commands "
            "on this host. Use only on trusted networks; stop the listener when done.",
            flush=True,
        )


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))

    def _header_bytes(self) -> int:
        total = 0
        for k, v in self.headers.items():
            total += len(k.encode("utf-8", errors="replace"))
            total += len(str(v).encode("utf-8", errors="replace"))
        return total

    def _plain(self, code: int, text: str) -> None:
        body = text.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _json_result(self, stdout: str, stderr: str, status: int) -> None:
        payload = {"stdout": stdout, "stderr": stderr, "status": int(status)}
        body = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):  # noqa: N802
        global active
        try:
            if self._header_bytes() > HEADER_LIMIT:
                self._plain(431, "headers too large\n")
                return
            provided = self.headers.get("X-Token")
            if not token_match(AUTH_TOKEN, provided):
                self._plain(401, "bad token\n")
                return
            if self.path.split("?", 1)[0] != "/run":
                self._plain(404, "use POST /run\n")
                return

            length = self.headers.get("Content-Length")
            try:
                content_len = int(length) if length is not None else 0
            except ValueError:
                content_len = 0
            if content_len > BODY_LIMIT:
                self._plain(413, "request too large\n")
                return

            remaining = content_len if length is not None else BODY_LIMIT + 1
            chunks = []
            total = 0
            while remaining > 0:
                chunk = self.rfile.read(min(8192, remaining if length is not None else 8192))
                if not chunk:
                    break
                total += len(chunk)
                if total > BODY_LIMIT:
                    self._plain(413, "request too large\n")
                    return
                chunks.append(chunk)
                if length is not None:
                    remaining -= len(chunk)
                elif total >= BODY_LIMIT:
                    # no Content-Length: stop at limit probe
                    peek = self.rfile.read(1)
                    if peek:
                        self._plain(413, "request too large\n")
                        return
                    break
            raw = b"".join(chunks)
            try:
                command = raw.decode("utf-8")
            except UnicodeDecodeError:
                self._plain(400, "UTF-8 command expected\n")
                return
            if "\x00" in command:
                self._plain(400, "UTF-8 command expected\n")
                return

            try:
                cwd = resolve_cwd(self.headers.get("X-Cwd"))
            except ValueError as exc:
                msg = str(exc)
                if "invalid" in msg:
                    self._plain(400, "invalid X-Cwd\n")
                else:
                    self._plain(400, "X-Cwd is not a directory\n")
                return

            with active_lock:
                if active >= MAX_QUEUE:
                    self._plain(503, "command queue full\n")
                    return
                active += 1
            try:
                exceeded, stdout, stderr, status = run_command(command, cwd)
                if exceeded:
                    self._plain(413, OUTPUT_LIMIT_MSG)
                else:
                    self._json_result(stdout, stderr, status)
            finally:
                with active_lock:
                    active -= 1
        except Exception:
            try:
                self._plain(500, "server error\n")
            except Exception:
                pass

    def do_GET(self):  # noqa: N802
        self._plain(404, "use POST /run\n")

    def do_PUT(self):  # noqa: N802
        self._plain(404, "use POST /run\n")


server = ThreadingHTTPServer((BIND, PORT), Handler)
prefix = f"http://{BIND}:{PORT}/"
print(f"server-host relay listening on {prefix}", flush=True)
print(f"Auth: X-Token required; bind={BIND}; AllowLan={ALLOW_LAN}", flush=True)
print("POST /run  body=command line  optional X-Cwd  → JSON {stdout,stderr,status}", flush=True)
print(f"Token (also HOST_RELAY_TOKEN / RELAY_TOKEN): {AUTH_TOKEN}", flush=True)
print("Stop with Ctrl+C", flush=True)
try:
    server.serve_forever()
except KeyboardInterrupt:
    print("\nserver-host relay stopped", flush=True)
finally:
    server.server_close()
PY
