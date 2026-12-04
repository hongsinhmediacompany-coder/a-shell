#!/usr/bin/env sh
# Thin client for the local server-host POST /run listener.
# Posts a command line with X-Token (+ optional X-Cwd) → JSON {stdout,stderr,status}.
#
# Usage:
#   HOST_RELAY_TOKEN=… ./invoke-host-run.sh --command 'echo hello'
#   ./invoke-host-run.sh -c 'echo hello' --raw
#   ./invoke-host-run.sh --host 127.0.0.1 --port 8767 -c 'pwd' --cwd /tmp

set -u

HOST_ADDR=${HOST:-${HOST_ADDRESS:-127.0.0.1}}
PORT=${PORT:-8767}
TOKEN=${TOKEN:-}
CWD=
COMMAND=
RAW=0

usage() {
  cat <<'EOF'
Usage: invoke-host-run.sh --command '…' [options]
  -c, --command STR   Command line body for POST /run (required)
  --host ADDR         Listener address (default 127.0.0.1)
  --port N            Listener port (default 8767)
  --token STR         X-Token (else HOST_RELAY_TOKEN / RELAY_TOKEN)
  --cwd PATH          Optional X-Cwd
  --raw               Print raw JSON instead of formatting
  -h, --help          Show help
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    -c|--command) COMMAND=$2; shift 2 ;;
    --host) HOST_ADDR=$2; shift 2 ;;
    --port) PORT=$2; shift 2 ;;
    --token) TOKEN=$2; shift 2 ;;
    --cwd) CWD=$2; shift 2 ;;
    --raw) RAW=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      if [ -z "$COMMAND" ]; then
        COMMAND=$1
        shift
      else
        printf '%s\n' "unknown option: $1" >&2
        usage >&2
        exit 2
      fi
      ;;
  esac
done

if [ -z "$TOKEN" ]; then
  if [ -n "${HOST_RELAY_TOKEN:-}" ]; then
    TOKEN=$HOST_RELAY_TOKEN
  elif [ -n "${RELAY_TOKEN:-}" ]; then
    TOKEN=$RELAY_TOKEN
  fi
fi

if [ -z "$TOKEN" ]; then
  printf '%s\n' "Token missing. Pass --token or set HOST_RELAY_TOKEN / RELAY_TOKEN (printed by start-host-relay.sh)." >&2
  exit 1
fi

if [ -z "$COMMAND" ]; then
  printf '%s\n' "Command missing. Pass --command '…'." >&2
  usage >&2
  exit 2
fi

if ! command -v curl >/dev/null 2>&1; then
  printf '%s\n' "curl is required for invoke-host-run.sh" >&2
  exit 1
fi

URL="http://${HOST_ADDR}:${PORT}/run"
ERRFILE=${TMPDIR:-/tmp}/invoke-host-run.err.$$

set -- curl -sS -X POST -H "X-Token: ${TOKEN}" --data-binary "$COMMAND"
if [ -n "$CWD" ]; then
  set -- "$@" -H "X-Cwd: ${CWD}"
fi
if curl --help 2>&1 | grep -q -- '--fail-with-body'; then
  set -- "$@" --fail-with-body
else
  set -- "$@" -f
fi
set -- "$@" "$URL"

body=$("$@" 2>"$ERRFILE") || {
  ec=$?
  err=$(cat "$ERRFILE" 2>/dev/null || true)
  rm -f "$ERRFILE"
  if [ -n "$body" ]; then
    printf '%s\n' "$body" >&2
  fi
  if [ -n "$err" ]; then
    printf '%s\n' "$err" >&2
  fi
  printf '%s\n' "curl failed (exit $ec). Is start-host-relay.sh listening on ${URL}?" >&2
  exit "$ec"
}
rm -f "$ERRFILE"

if [ "$RAW" = "1" ]; then
  printf '%s\n' "$body"
  exit 0
fi

if command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1; then
  py=python3
  command -v python3 >/dev/null 2>&1 || py=python
  "$py" -c '
import json, sys
raw = sys.argv[1]
try:
    data = json.loads(raw)
except Exception:
    print(raw)
    print("Response was not JSON. Raw body printed above.", file=sys.stderr)
    sys.exit(1)
stdout = data.get("stdout") or ""
stderr = data.get("stderr") or ""
status = int(data.get("status") or 0)
text = stdout.rstrip("\r\n")
if text:
    print(text)
err = stderr.rstrip("\r\n")
if err:
    print(err, file=sys.stderr)
sys.exit(status)
' "$body"
  exit $?
fi

printf '%s\n' "$body"
