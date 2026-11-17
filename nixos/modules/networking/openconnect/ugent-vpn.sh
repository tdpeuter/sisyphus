#!/usr/bin/env bash

PID_FILE='/run/ugent-vpn.pid'

set -e

if [ -e "${PID_FILE}" ]; then
  pid="$(cat "${PID_FILE}")"
  printf "Found pid %d in '%s'\nIs the VPN already running?\n" "${pid}" "${PID_FILE}"
  read -rp 'Kill the running VPN session instead? [y/n] ' should_kill
  if [[ "${should_kill}" == "y" ]]; then
    sudo kill --verbose -SIGINT "${pid}"
    exit 0
  fi
  exit 1
fi

echo 'Starting UGent SSO authentication...'
eval "$( openconnect --authenticate --protocol=anyconnect vpn.ugent.be )"

if [ -z "${COOKIE}" ]; then
  echo 'Authentication failed or was aborted.'
  exit 1
fi

echo 'Authentication successful. Establishing tunnel...'
sudo openconnect --protocol=anyconnect --cookie="${COOKIE}" "${CONNECT_URL}" --servercert="${FINGERPRINT}" --resolve="${RESOLVE}" \
  --background --pid-file="${PID_FILE}"

echo 'Graceful shutdown with:'
# shellcheck disable=SC2016
printf 'sudo kill -SIGINT "$(cat %s)"\n' "${PID_FILE}"

