#!/bin/sh
# a-Shell bootstrap — Phases 2–3 (+ helpers for 1/4/5)
# Run inside full a-Shell (not mini), with network access:
#   sh setup.sh
#   SETUP_OPTIONAL=1 sh setup.sh
#   curl -fsSL <raw-url>/scripts/bootstrap/setup.sh | sh
#
# References:
#   https://github.com/holzschu/a-shell
#   https://github.com/holzschu/a-Shell-commands
#   https://github.com/holzschu/ios_system

set -eu

BOOTSTRAP_VERSION=1.0.0
DOCS="${HOME:-$HOME}"
# a-Shell remaps HOME → Documents; also accept explicit Documents.
case "$DOCS" in
  */Documents) : ;;
  *)
    if [ -d "$DOCS/Documents" ]; then DOCS="$DOCS/Documents"; fi
    ;;
esac

BIN_DIR="$DOCS/bin"
PROFILE="$DOCS/.profile"
SECRETS="$DOCS/.secrets.env"
PKG_MARK="$DOCS/.pkg"
BOOTSTRAP_DIR="$DOCS/.ashell-bootstrap"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0" 2>/dev/null)" 2>/dev/null && pwd) || SCRIPT_DIR=""

log() { printf '%s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    die "missing command: $1 (install full a-Shell from the App Store, not mini)"
  fi
}

detect_root() {
  # Prefer sibling files when setup.sh is already on device next to packages.conf
  if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/packages.conf" ]; then
    printf '%s\n' "$SCRIPT_DIR"
    return
  fi
  if [ -f "./packages.conf" ]; then
    printf '%s\n' "."
    return
  fi
  # Fresh install via curl | sh — materialize templates from embedded heredocs only
  printf '%s\n' ""
}

install_dirs() {
  mkdir -p "$BIN_DIR" "$BOOTSTRAP_DIR" "$DOCS/workspace" "$DOCS/Themes" 2>/dev/null || true
  # Shortcuts default directory (~shortcuts / $SHORTCUTS)
  mkdir -p "$DOCS/shortcuts" 2>/dev/null || true
  log "dirs: bin= $BIN_DIR"
  log "dirs: workspace= $DOCS/workspace (use pickFolder → iCloud/On My iPhone/a-Shell-Workspace and bookmark it)"
}

write_profile() {
  if [ -f "$PROFILE" ] && [ "${SETUP_FORCE:-0}" != 1 ]; then
    if grep -q 'ASHELL_BOOTSTRAP' "$PROFILE" 2>/dev/null; then
      log ".profile already bootstrapped (set SETUP_FORCE=1 to rewrite block)"
      return
    fi
    log "appending bootstrap block to existing .profile"
  else
    log "writing $PROFILE"
    : > "$PROFILE"
  fi

  cat >> "$PROFILE" <<'EOF'

# --- ASHELL_BOOTSTRAP begin ---
# Loaded automatically when a-Shell opens a window / starts a session.
export PATH="$HOME/bin:$PATH"
export EDITOR="${EDITOR:-vim}"
export PYTHONUTF8=1
# Optional secrets (API tokens). Create from .secrets.env.example — never commit real values.
if [ -f "$HOME/.secrets.env" ]; then
  # shellcheck disable=SC1090
  . "$HOME/.secrets.env"
fi
# Prefer bookmarked workspace when present (after: pickFolder → bookmark workspace)
if command -v showmarks >/dev/null 2>&1; then
  if showmarks 2>/dev/null | grep -q '^workspace$'; then
    # jump is interactive-safe; ignore failure in non-interactive Shortcut runs
    jump workspace >/dev/null 2>&1 || true
  fi
fi
# --- ASHELL_BOOTSTRAP end ---
EOF
}

write_secrets_example() {
  example="$DOCS/.secrets.env.example"
  if [ -f "$example" ] && [ "${SETUP_FORCE:-0}" != 1 ]; then
    return
  fi
  cat > "$example" <<'EOF'
# Copy to ~/.secrets.env and fill in values. Loaded by .profile.
# export OPENAI_API_KEY="..."
# export GITHUB_TOKEN="..."
# export RELAY_TOKEN="..."
EOF
  log "wrote $example"
}

install_helper_scripts() {
  root=$(detect_root)
  for name in healthcheck.sh run-task.sh echo-json-demo.py; do
    src=""
    if [ -n "$root" ] && [ -f "$root/$name" ]; then
      src="$root/$name"
    elif [ -n "$root" ] && [ -f "$root/bin/$name" ]; then
      src="$root/bin/$name"
    fi
    if [ -n "$src" ]; then
      cp "$src" "$BIN_DIR/$name"
      chmod +x "$BIN_DIR/$name" 2>/dev/null || true
      # Convenience names without .sh for PATH commands
      case "$name" in
        healthcheck.sh) cp "$BIN_DIR/$name" "$BIN_DIR/healthcheck"; chmod +x "$BIN_DIR/healthcheck" 2>/dev/null || true ;;
        run-task.sh) cp "$BIN_DIR/$name" "$BIN_DIR/run-task"; chmod +x "$BIN_DIR/run-task" 2>/dev/null || true ;;
        echo-json-demo.py)
          # shebang runner
          chmod +x "$BIN_DIR/$name" 2>/dev/null || true
          ;;
      esac
      log "installed helper: $BIN_DIR/$name"
    fi
  done

  # Always ensure minimal healthcheck exists even under curl|sh without siblings
  if [ ! -f "$BIN_DIR/healthcheck" ]; then
    cat > "$BIN_DIR/healthcheck" <<'EOF'
#!/bin/sh
set -eu
fail=0
check() {
  if command -v "$1" >/dev/null 2>&1; then echo "OK  $1"; else echo "MISS $1"; fail=1; fi
}
echo "a-Shell healthcheck"
check python3
check pip
check pkg
check curl
check clang || true
check yq || true
check ffmpeg || true
[ -d "$HOME/bin" ] && echo "OK  ~/bin" || { echo "MISS ~/bin"; fail=1; }
[ -f "$HOME/.profile" ] && echo "OK  ~/.profile" || echo "MISS ~/.profile"
if command -v showmarks >/dev/null 2>&1; then
  echo "--- bookmarks ---"
  showmarks 2>/dev/null || true
else
  echo "MISS showmarks"
  fail=1
fi
echo "--- write test ---"
tmp="$HOME/tmp/healthcheck.$$"
mkdir -p "$HOME/tmp"
echo ok > "$tmp" && rm -f "$tmp" && echo "OK  write ~/tmp" || { echo "MISS write"; fail=1; }
echo "--- network ---"
if curl -fsSIL https://example.com >/dev/null 2>&1; then echo "OK  network"; else echo "MISS network"; fail=1; fi
exit "$fail"
EOF
    chmod +x "$BIN_DIR/healthcheck" 2>/dev/null || true
  fi
}

load_packages_conf() {
  root=$(detect_root)
  if [ -n "$root" ] && [ -f "$root/packages.conf" ]; then
    # shellcheck disable=SC1090
    . "$root/packages.conf"
  else
    # Embedded defaults if conf not beside setup.sh
    PKG_PACKAGES="yq json2csv base64 xz zip sqlite3 git rg shellcheck pandoc coreutils"
    PKG_OPTIONAL="llvm-22"
    PIP_PACKAGES="requests httpx pyyaml python-dateutil yt-dlp"
  fi
}

pkg_available() {
  name=$1
  # Prefer live list from upstream (same host pkg uses); fall back to pkg search.
  list_url="${PKG_SERVER:-https://raw.githubusercontent.com/holzschu/a-Shell-commands/master/}list"
  if curl -fsSL --max-time 30 "$list_url" 2>/dev/null | grep -E "^${name}$" >/dev/null 2>&1; then
    return 0
  fi
  pkg search "$name" 2>/dev/null | grep -E "^${name}$" >/dev/null 2>&1
}

install_pkg_list() {
  list=$1
  label=$2
  log "=== pkg ($label) ==="
  # shellcheck disable=SC2086
  for raw in $list; do
    case "$raw" in
      \#*|'') continue ;;
    esac
    name=$raw
    if pkg_available "$name"; then
      log "pkg install $name"
      pkg install "$name" || warn "pkg install failed: $name"
    else
      warn "pkg not in server list (skipped): $name"
    fi
  done
}

install_pip_list() {
  log "=== pip ==="
  need_cmd python3
  if ! command -v pip >/dev/null 2>&1 && ! python3 -m pip --version >/dev/null 2>&1; then
    die "pip not available"
  fi
  # shellcheck disable=SC2086
  for raw in $PIP_PACKAGES; do
    case "$raw" in
      \#*|'') continue ;;
    esac
    log "pip install $raw"
    python3 -m pip install -U "$raw" || warn "pip install failed (often needs pure Python): $raw"
  done
}

chmod_bin() {
  log "=== chmod ~/bin ==="
  if [ -d "$BIN_DIR" ]; then
    find "$BIN_DIR" -type f \( -name '*.sh' -o -name '*.py' -o -name '*.wasm' \) -exec chmod +x {} \; 2>/dev/null || true
    find "$BIN_DIR" -type f ! -name '*.json' ! -name '*.md' ! -name '.*' -exec chmod +x {} \; 2>/dev/null || true
  fi
}

phase1_hints() {
  cat <<EOF

=== Phase 1 (manual on iPhone — cannot fully automate) ===
1) App Store: install full "a-Shell" (not a-Shell mini).
2) In a-Shell run:  pickFolder
   → choose On My iPhone/iCloud Drive → folder a-Shell-Workspace
   → then:  bookmark   and optionally:  renamemark <id> workspace
3) iOS Settings → a-Shell → allow Local Network if using relay/API on LAN.
4) Open Shortcuts → add action "Execute Command" (a-Shell) and confirm it appears.
5) Optional Windows remote: see scripts/windows-relay/README.md

EOF
}

main() {
  log "a-Shell bootstrap v$BOOTSTRAP_VERSION"
  need_cmd pkg
  need_cmd python3
  need_cmd curl

  # Rough full-vs-mini hint
  if command -v clang >/dev/null 2>&1; then
    log "detected clang → looks like full a-Shell"
  else
    warn "clang not found — you may be on a-Shell mini; Phase 2 C/TeX features will be incomplete"
  fi

  install_dirs
  load_packages_conf
  write_profile
  write_secrets_example
  install_helper_scripts
  install_pkg_list "$PKG_PACKAGES" "default"
  if [ "${SETUP_OPTIONAL:-0}" = 1 ]; then
    install_pkg_list "$PKG_OPTIONAL" "optional"
  fi
  install_pip_list
  chmod_bin
  phase1_hints

  log "=== next ==="
  log "1) Open a new a-Shell window (loads .profile) or:  . ~/.profile"
  log "2) Complete pickFolder / bookmark workspace (Phase 1)"
  log "3) Run:  healthcheck"
  log "4) Shortcuts: Execute Command → e.g.  run-task demo"
  printf '%s\n' "$BOOTSTRAP_VERSION" > "$BOOTSTRAP_DIR/version"
  log "done."
}

main "$@"
