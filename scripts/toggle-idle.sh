#!/usr/bin/env bash
# Usage: inhibit [-g]

PROGNAME='SisyphusCLI'
TOOLNAME='Inhibit Idle'

# Get current state
inhibitorPID="$( systemd-inhibit --list --json=short --no-pager --no-legend \
    | jq -r --arg who "${PROGNAME}" 'first(.[] | select(.who == $who) | .pid)' \
    )"

while getopts ":g" option; do
    case "${option}" in
        g)
            if [[ -z "${inhibitorPID}" ]]; then
                state='active'
                action='Disable'
                class='activated'
            else
                state='inactive'
                tooltip='Enable'
                class='none'
            fi
            printf '{"alt": "%s", "tooltip": "%s", "class": "%s" }' \
                "${state}" "${tooltip} ${TOOLNAME}" "${class}"
            exit 0
            ;;
        *)
            echo 'Invalid option'
            exit 1
            ;;
    esac
done

# Toggle
if [ -n "${inhibitorPID}" ]; then
    notify-send 'Decaffeinating...' "$( kill "${inhibitorPID}" )"
    
else
    notify-send 'Pouring coffee!'
    systemd-inhibit --who="${PROGNAME}" --why='User requested to stay awake' --what=idle --mode=block -- sleep infinity &
fi

