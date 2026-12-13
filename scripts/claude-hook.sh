#!/usr/bin/env bash
# Claude Code Hook Bridge -> NotchPulse (http://127.0.0.1:17890/api/claude-hook)
# For PermissionRequest events, waits up to 120s for user approval directly in the notch HUD.
set -euo pipefail

PORT="${NOTCHPULSE_PORT:-17890}"
PAYLOAD="$(cat)"

if [[ -z "$PAYLOAD" ]]; then
  exit 0
fi

# For PermissionRequest hooks, return the JSON decision directly to Claude Code stdout
if echo "$PAYLOAD" | grep -q '"PermissionRequest"'; then
  RESPONSE="$(curl -sS --max-time 125 -X POST \
    -H "Content-Type: application/json" \
    --data-binary "$PAYLOAD" \
    "http://127.0.0.1:${PORT}/api/claude-hook" 2>/dev/null || true)"
  if [[ -n "$RESPONSE" ]]; then
    echo "$RESPONSE"
  fi
else
  curl -sS --max-time 2 -X POST \
    -H "Content-Type: application/json" \
    --data-binary "$PAYLOAD" \
    "http://127.0.0.1:${PORT}/api/claude-hook" >/dev/null 2>&1 || true
fi
