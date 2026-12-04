# Host profile fragment for POSIX shells (parity with scripts/bootstrap/templates/profile
# and scripts/windows-host/host.profile.ps1).
# Source from a session or via install-profile.sh.
# Never print secret values.

# Resolve this file's directory (bash/zsh/ksh; fall back for plain sh).
if [ -n "${BASH_SOURCE:-}" ]; then
  _SERVER_HOST_ROOT=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)
elif [ -n "${ZSH_VERSION:-}" ]; then
  # shellcheck disable=SC2296
  _SERVER_HOST_ROOT=$(CDPATH= cd -- "$(dirname -- "${(%):-%x}")" 2>/dev/null && pwd)
else
  _SERVER_HOST_ROOT=${SERVER_HOST_ROOT:-}
fi
if [ -z "${_SERVER_HOST_ROOT:-}" ]; then
  # Best-effort when sourced as `. /path/host.profile.sh` from dash/ash.
  _SERVER_HOST_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd) || _SERVER_HOST_ROOT=.
fi

_host_bin="${_SERVER_HOST_ROOT}/bin"
if [ -d "$_host_bin" ]; then
  case ":${PATH}:" in
    *":${_host_bin}:"*) ;;
    *) PATH="${_host_bin}:${PATH}" ;;
  esac
  export PATH
fi

if [ -z "${EDITOR:-}" ]; then
  if command -v nano >/dev/null 2>&1; then
    EDITOR=nano
  elif command -v vi >/dev/null 2>&1; then
    EDITOR=vi
  else
    EDITOR=ed
  fi
  export EDITOR
fi
export PYTHONUTF8=1

_import_host_secrets_file() {
  _sec_path=$1
  if [ ! -f "$_sec_path" ]; then
    return 0
  fi
  while IFS= read -r _line || [ -n "$_line" ]; do
    # Trim leading/trailing spaces (POSIX-ish).
    _line=$(printf '%s' "$_line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    case "$_line" in
      ''|\#*) continue ;;
    esac
    case "$_line" in
      export\ *) _line=${_line#export } ;;
    esac
    _name=${_line%%=*}
    _value=${_line#*=}
    case "$_name" in
      ''|*[!A-Za-z0-9_]*) continue ;;
    esac
    # Strip matching single/double quotes.
    case "$_value" in
      \"*\") _value=${_value#\"}; _value=${_value%\"} ;;
      \'*\') _value=${_value#\'}; _value=${_value%\'} ;;
    esac
    export "$_name=$_value"
  done < "$_sec_path"
  unset _sec_path _line _name _value
}

for _candidate in \
  "${_SERVER_HOST_ROOT}/secrets.env" \
  "${_SERVER_HOST_ROOT}/.secrets.env" \
  "${HOME}/.secrets.env"
do
  if [ -f "$_candidate" ]; then
    _import_host_secrets_file "$_candidate"
    break
  fi
done

unset _candidate _host_bin
# Keep _SERVER_HOST_ROOT / SERVER_HOST_ROOT available for helpers.
SERVER_HOST_ROOT=${_SERVER_HOST_ROOT}
export SERVER_HOST_ROOT
unset _import_host_secrets_file
