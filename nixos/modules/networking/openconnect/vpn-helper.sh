#!/usr/bin/env bash

set -euo pipefail

readonly PROGRAM_NAME="${0##*/}"
readonly PID_FILE='/run/openconnect-vpn.pid'

remote_host=''
detach=0
get_status=0
force_action=''
vpn_server=''
auth_tmp_file=''
ssh_tmp_dir=''
ssh_ctl=''

usage() {
  printf 'Usage: %s [-c|--connect USER@HOST] [-d|--detach] [-f|--force on|off] [-g|--get] [-h|--help] [VPN_SERVER]\n' "${PROGRAM_NAME}"
  cat <<'EOF'

Options:
  -c, --connect USER@HOST   Manage the VPN on a remote machine over SSH
  -d, --detach              Run the VPN in the background (default: attached)
  -f, --force on|off        Non-interactively force the VPN on or off
  -g, --get                 Print VPN status ('on' or 'off') and exit 0/1
  -h, --help                Show this help message
EOF
}

die_usage() {
  printf '%s\n' "$1" >&2
  usage >&2
  exit 2
}

set_remote_host() {
  if [[ -z "$1" || "$1" == -* ]]; then
    die_usage 'Error: --connect requires a valid USER@HOST target.'
  fi
  remote_host="$1"
}

set_force_action() {
  case "$1" in
    on|off) force_action="$1" ;;
    *) die_usage "Error: --force requires 'on' or 'off' (got '$1')." ;;
  esac
}

parse_args() {
  local opt OPTIND=1

  while getopts ':c:df:gh-:' opt; do
    case "${opt}" in
      c) set_remote_host "${OPTARG}" ;;
      d) detach=1 ;;
      f) set_force_action "${OPTARG}" ;;
      g) get_status=1 ;;
      h) usage; exit 0 ;;
      -)
        case "${OPTARG}" in
          connect)
            if (( OPTIND > $# )); then
              die_usage 'Error: --connect requires an argument.'
            fi
            set_remote_host "${!OPTIND}"
            OPTIND=$((OPTIND + 1))
            ;;
          connect=*)
            set_remote_host "${OPTARG#*=}"
            ;;
          detach) detach=1 ;;
          force)
            if (( OPTIND > $# )); then
              die_usage 'Error: --force requires an argument (on|off).'
            fi
            set_force_action "${!OPTIND}"
            OPTIND=$((OPTIND + 1))
            ;;
          force=*)
            set_force_action "${OPTARG#*=}"
            ;;
          get) get_status=1 ;;
          help) usage; exit 0 ;;
          *) die_usage "Error: unknown option '--${OPTARG}'." ;;
        esac
        ;;
      :) die_usage "Error: option '-${OPTARG}' requires an argument." ;;
      \?) die_usage "Error: unknown option '-${OPTARG}'." ;;
    esac
  done
  shift $((OPTIND - 1))

  if (( $# > 1 )); then
    die_usage 'Error: expected at most one positional argument (VPN_SERVER).'
  fi
  if (( $# == 1 )); then
    vpn_server="$1"
  fi

  if (( get_status )) && [[ -n "${force_action}" ]]; then
    die_usage 'Error: --get cannot be combined with --force.'
  fi
  if (( get_status )) && (( detach )); then
    die_usage 'Error: --get cannot be combined with --detach.'
  fi
  if [[ "${force_action}" == 'off' ]] && (( detach )); then
    die_usage 'Error: --detach cannot be combined with --force off.'
  fi
  if [[ "${force_action}" == 'on' && -z "${vpn_server}" ]]; then
    die_usage 'Error: VPN_SERVER is required with --force on.'
  fi
}

cleanup() {
  if [[ -n "${auth_tmp_file}" && -e "${auth_tmp_file}" ]]; then
    rm -f -- "${auth_tmp_file}"
  fi
  if [[ -n "${ssh_ctl}" && -S "${ssh_ctl}" ]]; then
    ssh -S "${ssh_ctl}" -O exit "${remote_host}" >/dev/null 2>&1 || true
  fi
  if [[ -n "${ssh_tmp_dir}" && -d "${ssh_tmp_dir}" ]]; then
    rm -rf -- "${ssh_tmp_dir}"
  fi
}
trap cleanup EXIT

init_ssh() {
  ssh_tmp_dir="$(mktemp -d)"
  ssh_ctl="${ssh_tmp_dir}/ctrl.sock"
  ssh -M -N -f \
    -o 'ControlMaster=yes' \
    -o 'ControlPersist=no' \
    -o "ControlPath=${ssh_ctl}" \
    "${remote_host}"
}

ssh_run() {
  ssh -o "ControlPath=${ssh_ctl}" "$@"
}

get_vpn_pid() {
  if [[ -n "${remote_host}" ]]; then
    ssh_run "${remote_host}" sh -s -- "${PID_FILE}" <<'EOF'
[ -r "$1" ] || exit 0
pid="$(cat "$1")"
case "${pid}" in
  ''|*[!0-9]*) exit 0 ;;
esac
if ps -p "${pid}" >/dev/null 2>&1; then
  printf '%s' "${pid}"
fi
EOF
  else
    [[ -r "${PID_FILE}" ]] || return 0
    local pid
    pid="$(cat "${PID_FILE}")"
    if [[ "${pid}" =~ ^[0-9]+$ ]] && ps -p "${pid}" >/dev/null 2>&1; then
      printf '%s' "${pid}"
    fi
  fi
}

stop_vpn() {
  local pid="$1"
  if [[ -n "${remote_host}" ]]; then
    ssh_run -t "${remote_host}" sudo kill -SIGINT "${pid}"
  else
    sudo kill -SIGINT "${pid}"
  fi
}

start_vpn() {
  local auth_output=''
  local COOKIE='' CONNECT_URL='' HOST='' FINGERPRINT='' RESOLVE=''

  auth_tmp_file="$(umask 077 && mktemp)"

  printf 'Starting SSO authentication for %s...\n' "${vpn_server}"
  if ! openconnect --authenticate --protocol=anyconnect "${vpn_server}" > "${auth_tmp_file}"; then
    echo 'Authentication failed or was aborted.' >&2
    exit 1
  fi

  auth_output="$(< "${auth_tmp_file}")"
  rm -f -- "${auth_tmp_file}"
  auth_tmp_file=''

  eval "${auth_output}"

  CONNECT_URL="${CONNECT_URL:-${HOST}}"
  if [[ -z "${COOKIE}" || -z "${CONNECT_URL}" ]]; then
    echo 'Authentication failed or was aborted.' >&2
    exit 1
  fi

  local oc_args=(
    --protocol=anyconnect
    --cookie-on-stdin
    --servercert="${FINGERPRINT}"
    --pid-file="${PID_FILE}"
  )
  if (( detach )); then
    oc_args+=(--background)
  fi
  if [[ -n "${RESOLVE}" ]]; then
    oc_args+=(--resolve="${RESOLVE}")
  fi
  oc_args+=("${CONNECT_URL}")

  if [[ -n "${remote_host}" ]]; then
    local remote_cookie q_cookie trap_cmd remote_cmd remote_script
    remote_cookie="$(ssh_run "${remote_host}" 'umask 077 && mktemp')"
    printf -v q_cookie '%q' "${remote_cookie}"
    printf '%s\n' "${COOKIE}" | ssh_run "${remote_host}" "cat > ${q_cookie}"

    printf -v trap_cmd 'rm -f -- %s' "${q_cookie}"
    printf -v remote_cmd '%q ' sudo openconnect "${oc_args[@]}"
    printf -v remote_script 'trap %q EXIT; sudo -v && %s< %s' \
      "${trap_cmd}" "${remote_cmd}" "${q_cookie}"

    if (( detach )); then
      printf 'Authentication successful. Establishing detached tunnel on %s...\n' "${remote_host}"
    else
      printf 'Authentication successful. Establishing tunnel on %s (Ctrl+C to disconnect)...\n' "${remote_host}"
    fi

    ssh_run -t "${remote_host}" "${remote_script}"

    if (( detach )); then
      printf 'Graceful shutdown with: %s --connect %s --force off\n' "${PROGRAM_NAME}" "${remote_host}"
    fi
  else
    if (( detach )); then
      echo 'Authentication successful. Establishing detached tunnel...'
    else
      echo 'Authentication successful. Establishing tunnel (Ctrl+C to disconnect)...'
    fi

    sudo -v
    printf '%s\n' "${COOKIE}" | sudo openconnect "${oc_args[@]}"

    if (( detach )); then
      printf 'Graceful shutdown with: %s --force off\n' "${PROGRAM_NAME}"
    fi
  fi
}

main() {
  parse_args "$@"

  if [[ -n "${remote_host}" ]]; then
    init_ssh
  fi

  local pid
  pid="$(get_vpn_pid)"

  if (( get_status )); then
    if [[ -n "${pid}" ]]; then
      echo 'on'
      exit 0
    fi
    echo 'off'
    exit 1
  fi

  case "${force_action}" in
    off)
      if [[ -z "${pid}" ]]; then
        echo 'VPN is already off.'
        exit 0
      fi
      printf 'Stopping VPN (PID %s)...\n' "${pid}"
      stop_vpn "${pid}"
      ;;
    on)
      if [[ -n "${pid}" ]]; then
        printf 'VPN is already running (PID %s).\n' "${pid}"
        exit 0
      fi
      start_vpn
      ;;
    '')
      if [[ -n "${pid}" ]]; then
        printf 'Found running VPN (PID %s) in %s.\n' "${pid}" "${PID_FILE}"
        local should_kill=''
        read -rp 'Kill the running VPN session instead? [y/n] ' should_kill
        if [[ "${should_kill,,}" == 'y' ]]; then
          stop_vpn "${pid}"
          exit 0
        fi
        exit 1
      fi
      if [[ -z "${vpn_server}" ]]; then
        die_usage 'Error: VPN_SERVER is required to connect.'
      fi
      start_vpn
      ;;
  esac
}

main "$@"