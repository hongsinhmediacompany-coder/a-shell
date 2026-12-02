#!/bin/sh
# Phase 5 — readiness checks for a-Shell automation.
# Usage: healthcheck   OR   sh ~/bin/healthcheck.sh
# Exit 0 = ready; non-zero = missing pieces.

set -eu

fail=0
ok() { printf 'OK   %s\n' "$*"; }
miss() { printf 'MISS %s\n' "$*"; fail=1; }
info() { printf 'INFO %s\n' "$*"; }

HOME_DIR="${HOME:-.}"
case "$HOME_DIR" in
  */Documents) : ;;
  *) [ -d "$HOME_DIR/Documents" ] && HOME_DIR="$HOME_DIR/Documents" ;;
esac

printf '=== a-Shell healthcheck ===\n'
printf 'HOME=%s\n' "$HOME_DIR"

# Core interpreters / package managers
for c in python3 pip pkg curl; do
  if command -v "$c" >/dev/null 2>&1; then ok "$c"; else miss "$c"; fi
done

# Full a-Shell markers
if command -v clang >/dev/null 2>&1; then ok "clang (full a-Shell)"; else miss "clang (install full a-Shell, not mini)"; fi
if command -v ffmpeg >/dev/null 2>&1; then ok "ffmpeg"; else info "ffmpeg not on PATH (bundled in full builds)"; fi

# Extended CLI from bootstrap pkg list
for c in yq sqlite3 git; do
  if command -v "$c" >/dev/null 2>&1; then ok "$c"; else info "$c not installed (pkg install $c)"; fi
done

# Layout
[ -d "$HOME_DIR/bin" ] && ok "~/bin" || miss "~/bin (run setup.sh)"
[ -f "$HOME_DIR/.profile" ] && ok "~/.profile" || miss "~/.profile (run setup.sh)"
if [ -f "$HOME_DIR/.profile" ] && grep -q 'ASHELL_BOOTSTRAP' "$HOME_DIR/.profile" 2>/dev/null; then
  ok ".profile bootstrap block"
else
  info ".profile missing ASHELL_BOOTSTRAP block"
fi
[ -f "$HOME_DIR/.secrets.env.example" ] && ok ".secrets.env.example" || info "no .secrets.env.example"
[ -f "$HOME_DIR/.secrets.env" ] && ok ".secrets.env present" || info ".secrets.env not created yet (optional)"

# Bookmarks / pickFolder workspace
if command -v showmarks >/dev/null 2>&1; then
  ok "showmarks"
  marks=$(showmarks 2>/dev/null || true)
  if [ -n "$marks" ]; then
    printf '%s\n' "$marks" | while IFS= read -r line; do info "bookmark: $line"; done
    if printf '%s\n' "$marks" | grep -qi 'workspace\|iCloud\|a-Shell-Workspace'; then
      ok "workspace-related bookmark found"
    else
      info "no bookmark named workspace yet — run pickFolder then bookmark / renamemark"
    fi
  else
    info "no bookmarks — run pickFolder on iCloud/On My iPhone/a-Shell-Workspace"
  fi
else
  miss "showmarks"
fi

# Write access
mkdir -p "$HOME_DIR/tmp"
probe="$HOME_DIR/tmp/healthcheck.$$"
if printf 'ok\n' > "$probe" 2>/dev/null; then
  rm -f "$probe"
  ok "write ~/tmp"
else
  miss "write ~/tmp"
fi

# Network
if curl -fsSIL --max-time 15 https://example.com >/dev/null 2>&1; then
  ok "network (https://example.com)"
else
  miss "network"
fi

# pkg server reachability
if curl -fsSL --max-time 20 https://raw.githubusercontent.com/holzschu/a-Shell-commands/master/list >/dev/null 2>&1; then
  ok "pkg server (a-Shell-commands list)"
else
  miss "pkg server unreachable"
fi

# Python import smoke (best-effort)
if command -v python3 >/dev/null 2>&1; then
  if python3 -c 'import json,sys; print("ok")' >/dev/null 2>&1; then ok "python3 json"; else miss "python3 json"; fi
  for mod in requests yaml; do
    if python3 -c "import $mod" >/dev/null 2>&1; then ok "python:$mod"; else info "python:$mod not installed"; fi
  done
fi

# Shortcuts sandbox path
if [ -d "$HOME_DIR/shortcuts" ] || [ -n "${SHORTCUTS:-}" ]; then
  ok "shortcuts directory hint present"
else
  info "mkdir ~/shortcuts for Shortcut Put/Get File workflows"
fi

printf '=== result ===\n'
if [ "$fail" -eq 0 ]; then
  printf 'READY\n'
else
  printf 'NOT READY (fix %s)\n' "$fail"
fi
exit "$fail"
