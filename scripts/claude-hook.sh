#!/bin/bash
# Only a PermissionRequest may return a decision to Claude Code.
set -euo pipefail

port="${NOTCHPULSE_PORT:-17890}"
[[ "$port" =~ ^[0-9]{1,5}$ ]] && (( 10#$port > 0 && 10#$port <= 65535 )) || exit 0
payload="$(/bin/cat)"
[[ -n "$payload" ]] || exit 0

extract() {
    /usr/bin/plutil -extract "$1" raw -expect string -o - - 2>/dev/null
}

event="$(printf '%s' "$payload" | extract hook_event_name)" || exit 0
timeout=2
if [[ "$event" == PermissionRequest ]]; then
    timeout=125
fi

# Keep prompts out of argv, ignore curlrc, and never forward local hooks to a proxy.
response="$(printf '%s' "$payload" | /usr/bin/curl -q --noproxy '*' --fail --silent \
    --max-time "$timeout" --connect-timeout 1 -H 'Content-Type: application/json' \
    --data-binary @- "http://127.0.0.1:${port}/api/claude-hook")" || exit 0

[[ "$event" == PermissionRequest ]] || exit 0
name="$(printf '%s' "$response" | extract hookSpecificOutput.hookEventName)" || exit 0
[[ "$name" == PermissionRequest ]] || exit 0
decision="$(printf '%s' "$response" | extract hookSpecificOutput.decision.behavior)" || exit 0
case "$decision" in
    allow|deny)
        printf '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"%s"}}}\n' "$decision"
        ;;
esac
