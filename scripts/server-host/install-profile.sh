#!/usr/bin/env sh
# Install or refresh the POSIX server-host profile fragment.
# Ensures bin/ exists, reminds about secrets.env.example → secrets.env,
# and optionally appends a source line to ~/.profile.
#
# Usage:
#   ./install-profile.sh
#   ./install-profile.sh --skip-profile-dot-source

set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd) || ROOT=.
SKIP_DOT=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --skip-profile-dot-source) SKIP_DOT=1; shift ;;
    -h|--help)
      printf '%s\n' "Usage: install-profile.sh [--skip-profile-dot-source]"
      exit 0
      ;;
    *)
      printf '%s\n' "unknown option: $1" >&2
      exit 2
      ;;
  esac
done

mkdir -p "${ROOT}/bin"

if [ -f "${ROOT}/secrets.env.example" ] && [ ! -f "${ROOT}/secrets.env" ]; then
  printf '%s\n' "No secrets.env yet. Copy secrets.env.example → secrets.env and fill placeholders locally (gitignored)."
fi

HOST_PROFILE="${ROOT}/host.profile.sh"
if [ ! -f "$HOST_PROFILE" ]; then
  printf '%s\n' "Missing host.profile.sh at $HOST_PROFILE" >&2
  exit 1
fi

if [ "$SKIP_DOT" -eq 0 ]; then
  PROFILE_PATH=${HOME}/.profile
  MARKER="# ASHELL_SERVER_HOST_PROFILE"
  DOT=". \"${HOST_PROFILE}\""
  if [ ! -f "$PROFILE_PATH" ]; then
    : > "$PROFILE_PATH"
  fi
  if grep -F "$MARKER" "$PROFILE_PATH" >/dev/null 2>&1; then
    printf '%s\n' "Profile already references server-host ($PROFILE_PATH)"
  else
    printf '\n%s\n%s\n' "$MARKER" "$DOT" >> "$PROFILE_PATH"
    printf '%s\n' "Appended host.profile.sh to $PROFILE_PATH"
  fi
fi

printf '%s\n' "Host root: $ROOT"
printf '%s\n' "Source now: . \"${HOST_PROFILE}\""
printf '%s\n' "Then: sh ./run-task.sh json-demo"
