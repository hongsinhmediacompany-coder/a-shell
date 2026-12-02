#!/bin/sh
# Phase 4 — Shortcut-friendly task runner with a clean stdout contract.
# Usage (Shortcuts Execute Command, Keep Open off / silent):
#   run-task demo
#   run-task json-demo
#   run-task health
#   run-task sh 'echo hello'
# Optional: end with x-callback into another Shortcut when RUN_CALLBACK=1
#   RUN_CALLBACK=1 CALLBACK_SHORTCUT=NotifyDone run-task demo

set -eu

task=${1:-demo}
if [ "$#" -gt 0 ]; then
  shift
fi

emit_json() {
  # Prefer yq/python for JSON; fall back to hand-built string
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$@" <<'PY'
import json, sys
print(json.dumps(json.loads(sys.argv[1]), ensure_ascii=False))
PY
    return
  fi
  printf '%s\n' "$1"
}

case "$task" in
  demo)
    printf '%s\n' "a-Shell bootstrap demo OK"
    ;;
  json-demo|echo-json)
    if [ -x "$HOME/bin/echo-json-demo.py" ] || [ -f "$HOME/bin/echo-json-demo.py" ]; then
      python3 "$HOME/bin/echo-json-demo.py" "$@"
    else
      emit_json '{"ok":true,"task":"json-demo","source":"run-task"}'
    fi
    ;;
  health)
    if command -v healthcheck >/dev/null 2>&1; then
      healthcheck
    elif [ -f "$HOME/bin/healthcheck.sh" ]; then
      sh "$HOME/bin/healthcheck.sh"
    else
      printf '%s\n' '{"ok":false,"error":"healthcheck missing; run setup.sh"}'
      exit 1
    fi
    ;;
  sh|shell)
    # run-task sh 'python3 -c "print(1)"'
    cmd=$*
    if [ -z "$cmd" ]; then
      printf '%s\n' '{"ok":false,"error":"empty command"}'
      exit 2
    fi
    sh -c "$cmd"
    ;;
  clipboard)
    # Large / binary-ish text → pbcopy; Shortcuts can also Put File to workspace
    text=${1:-}
    if [ -z "$text" ]; then
      text=$(cat)
    fi
    if command -v pbcopy >/dev/null 2>&1; then
      printf '%s' "$text" | pbcopy
      printf '%s\n' '{"ok":true,"via":"pbcopy"}'
    else
      printf '%s\n' '{"ok":false,"error":"pbcopy missing"}'
      exit 1
    fi
    ;;
  *)
    printf '%s\n' "unknown task: $task" >&2
    printf '%s\n' "usage: run-task demo|json-demo|health|clipboard|sh <cmd>" >&2
    exit 2
    ;;
esac

# Optional reverse callback into Shortcuts
if [ "${RUN_CALLBACK:-0}" = 1 ] && [ -n "${CALLBACK_SHORTCUT:-}" ]; then
  # Keep input minimal; Shortcuts can continue the flow.
  name=$(printf '%s' "$CALLBACK_SHORTCUT" | sed 's/ /%20/g')
  if command -v open >/dev/null 2>&1; then
    open "shortcuts://x-callback-url/run-shortcut?name=${name}" >/dev/null 2>&1 || true
  elif command -v openurl >/dev/null 2>&1; then
    openurl "shortcuts://x-callback-url/run-shortcut?name=${name}" >/dev/null 2>&1 || true
  fi
fi
