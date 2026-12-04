#!/usr/bin/env sh
# POSIX server-host run-task — Local tasks + optional HostRun (/run) target.
# Contract-compatible with scripts/bootstrap/run-task.sh and windows-host
# Invoke-RunTask.ps1 (Local / HostRun). Not a port of ios_system.
#
# Usage:
#   ./run-task.sh demo
#   ./run-task.sh json-demo
#   ./run-task.sh secrets-smoke
#   ./run-task.sh health
#   ./run-task.sh sh 'echo hello'
#   TARGET=hostrun ./run-task.sh sh 'echo hello'   # needs start-host-relay.sh
#   TARGET=hostrun TOKEN=… HOST=127.0.0.1 PORT=8767 ./run-task.sh demo
#
# Env:
#   TARGET=local|hostrun|host   (default local; host → hostrun)
#   TOKEN / HOST_RELAY_TOKEN / RELAY_TOKEN
#   HOST / HOST_ADDRESS         (default 127.0.0.1 for hostrun)
#   PORT                        (default 8767 for hostrun)
#   CWD                         optional X-Cwd for hostrun
#   RAW=1                       print raw relay JSON for hostrun
#   SKIP_PROFILE=1              skip host.profile.sh for local tasks

set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd) || ROOT=.
INVOKE_HOST_RUN="${ROOT}/invoke-host-run.sh"
PROFILE="${ROOT}/host.profile.sh"

TARGET=$(printf '%s' "${TARGET:-local}" | tr '[:upper:]' '[:lower:]')
case "$TARGET" in
  host) TARGET=hostrun ;;
esac

task=${1:-demo}
if [ "$#" -gt 0 ]; then
  shift
fi
# Remaining argv is the command / task args.
extra=$*

if [ "$task" = "echo-json" ]; then
  task=json-demo
fi
if [ "$task" = "shell" ]; then
  task=sh
fi

emit_json() {
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1]), ensure_ascii=False))' "$1"
    return
  fi
  if command -v python >/dev/null 2>&1; then
    python -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1]), ensure_ascii=False))' "$1"
    return
  fi
  printf '%s\n' "$1"
}

load_profile() {
  if [ "${SKIP_PROFILE:-0}" = "1" ]; then
    return 0
  fi
  if [ -f "$PROFILE" ]; then
    # shellcheck disable=SC1090
    . "$PROFILE"
  fi
}

resolve_token() {
  if [ -n "${TOKEN:-}" ]; then
    printf '%s' "$TOKEN"
    return
  fi
  if [ -n "${HOST_RELAY_TOKEN:-}" ]; then
    printf '%s' "$HOST_RELAY_TOKEN"
    return
  fi
  if [ -n "${RELAY_TOKEN:-}" ]; then
    printf '%s' "$RELAY_TOKEN"
    return
  fi
  printf ''
}

hostrun_cmd_for_task() {
  case "$task" in
    sh)
      if [ -z "$extra" ]; then
        printf '%s\n' "HostRun sh requires a command, e.g. TARGET=hostrun ./run-task.sh sh 'echo hello'" >&2
        exit 2
      fi
      printf '%s' "$extra"
      ;;
    demo|json-demo|secrets-smoke|health)
      # Re-enter Local through the listener so stdout contracts stay identical.
      _rt=$(printf '%s' "${ROOT}/run-task.sh" | sed "s/'/'\\\\''/g")
      printf '%s' "sh '${_rt}' ${task}"
      ;;
    *)
      printf '%s\n' "unknown task for HostRun: $task" >&2
      exit 2
      ;;
  esac
}

invoke_hostrun() {
  if [ ! -f "$INVOKE_HOST_RUN" ]; then
    printf '%s\n' "invoke-host-run.sh not found at $INVOKE_HOST_RUN" >&2
    exit 1
  fi
  tok=$(resolve_token)
  if [ -z "$tok" ]; then
    printf '%s\n' "Token missing. Set TOKEN / HOST_RELAY_TOKEN / RELAY_TOKEN (printed by start-host-relay.sh)." >&2
    exit 1
  fi
  host_addr=${HOST:-${HOST_ADDRESS:-127.0.0.1}}
  port=${PORT:-8767}
  cmd=$(hostrun_cmd_for_task)
  set -- sh "$INVOKE_HOST_RUN" --host "$host_addr" --port "$port" --token "$tok" --command "$cmd"
  if [ -n "${CWD:-}" ]; then
    set -- "$@" --cwd "$CWD"
  fi
  if [ "${RAW:-0}" = "1" ]; then
    set -- "$@" --raw
  fi
  exec "$@"
}

if [ "$TARGET" = "hostrun" ]; then
  invoke_hostrun
fi

# --- Local tasks ---
load_profile

case "$task" in
  demo)
    printf '%s\n' "a-Shell server-host demo OK"
    ;;
  json-demo)
    ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || printf 'unknown')
    home_json=${HOME:-}
    # Escape minimal JSON string fields via python when available.
    if command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1; then
      py=python3
      command -v python3 >/dev/null 2>&1 || py=python
      "$py" - "$ts" "$home_json" <<'PY'
import json, sys, os
ts, home = sys.argv[1], sys.argv[2]
payload = {
    "ok": True,
    "task": "json-demo",
    "source": "server-host",
    "ts": ts,
    "home": home,
    "shell": os.environ.get("SHELL", ""),
}
print(json.dumps(payload, ensure_ascii=False))
PY
    else
      emit_json "{\"ok\":true,\"task\":\"json-demo\",\"source\":\"server-host\",\"ts\":\"${ts}\",\"home\":\"${home_json}\"}"
    fi
    ;;
  secrets-smoke)
    if command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1; then
      py=python3
      command -v python3 >/dev/null 2>&1 || py=python
      "$py" <<'PY'
import json, os
known = [
    "TELEGRAM_TOKEN",
    "OPENAI_API_KEY",
    "GITHUB_TOKEN",
    "RELAY_TOKEN",
    "HOST_RELAY_TOKEN",
]
keys = {k: bool(os.environ.get(k, "").strip()) for k in known}
payload = {
    "ok": True,
    "task": "secrets-smoke",
    "keys": keys,
    "any_present": any(keys.values()),
    "secrets_file_hint": "scripts/server-host/secrets.env (gitignored; never commit values)",
}
print(json.dumps(payload, ensure_ascii=False))
PY
    else
      # Presence-only without python — never print values.
      present=0
      for k in TELEGRAM_TOKEN OPENAI_API_KEY GITHUB_TOKEN RELAY_TOKEN HOST_RELAY_TOKEN; do
        eval "v=\${$k-}"
        if [ -n "$v" ]; then
          present=1
          break
        fi
      done
      if [ "$present" -eq 1 ]; then
        emit_json '{"ok":true,"task":"secrets-smoke","any_present":true,"secrets_file_hint":"scripts/server-host/secrets.env (gitignored; never commit values)"}'
      else
        emit_json '{"ok":true,"task":"secrets-smoke","any_present":false,"secrets_file_hint":"scripts/server-host/secrets.env (gitignored; never commit values)"}'
      fi
    fi
    ;;
  health)
    printf '%s\n' "=== server-host healthcheck ==="
    printf 'HOME=%s\n' "${HOME:-}"
    printf 'ROOT=%s\n' "$ROOT"
    health_fail=0
    if command -v sh >/dev/null 2>&1; then
      printf '%s\n' "OK   sh"
    else
      printf '%s\n' "MISS sh"
      health_fail=1
    fi
    if command -v curl >/dev/null 2>&1; then
      printf '%s\n' "OK   curl"
    else
      printf '%s\n' "MISS curl"
      health_fail=1
    fi
    if command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1; then
      printf '%s\n' "OK   python"
    else
      printf '%s\n' "MISS python (required for start-host-relay.sh)"
      health_fail=1
    fi
    if command -v git >/dev/null 2>&1; then
      printf '%s\n' "OK   git"
    else
      printf '%s\n' "INFO git not on PATH"
    fi
    if [ -f "$PROFILE" ]; then
      printf '%s\n' "OK   host.profile.sh"
    else
      printf '%s\n' "MISS host.profile.sh"
      health_fail=1
    fi
    if [ -f "${ROOT}/secrets.env.example" ]; then
      printf '%s\n' "OK   secrets.env.example"
    else
      printf '%s\n' "INFO secrets.env.example missing"
    fi
    if [ -f "${ROOT}/secrets.env" ]; then
      printf '%s\n' "OK   secrets.env present"
    else
      printf '%s\n' "INFO secrets.env not created yet (optional)"
    fi
    if [ -f "${ROOT}/start-host-relay.sh" ]; then
      printf '%s\n' "OK   start-host-relay.sh"
    else
      printf '%s\n' "MISS start-host-relay.sh"
      health_fail=1
    fi
    if [ -f "$INVOKE_HOST_RUN" ]; then
      printf '%s\n' "OK   invoke-host-run.sh"
    else
      printf '%s\n' "MISS invoke-host-run.sh"
      health_fail=1
    fi
    if [ "$health_fail" -eq 0 ]; then
      printf '%s\n' "READY server-host"
      exit 0
    fi
    printf '%s\n' "NOT READY server-host"
    exit 1
    ;;
  sh)
    if [ -z "$extra" ]; then
      emit_json '{"ok":false,"error":"empty command"}'
      exit 2
    fi
    # shellcheck disable=SC2086
    sh -c "$extra"
    ;;
  *)
    printf '%s\n' "unknown task: $task" >&2
    printf '%s\n' "usage: run-task.sh demo|json-demo|secrets-smoke|health|sh <cmd>" >&2
    exit 2
    ;;
esac
