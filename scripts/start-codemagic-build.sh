#!/usr/bin/env bash
set -euo pipefail

readonly APP_ID="6b364c8b3ba8c042099d869d"
readonly WORKFLOW_ID="ios-app-build"
readonly BRANCH="feature/subjects"
readonly API_URL="https://codemagic.io/api/v3/apps/${APP_ID}/builds"

if ! command -v curl >/dev/null 2>&1; then
  printf 'Error: curl is required to start a Codemagic build.\n' >&2
  exit 1
fi

if ! { exec 3<>/dev/tty; } 2>/dev/null; then
  printf 'Error: run this script from an interactive terminal.\n' >&2
  exit 1
fi

CODEMAGIC_API_TOKEN=""
cleanup() {
  unset CODEMAGIC_API_TOKEN
  exec 3>&-
}
trap cleanup EXIT

if ! IFS= read -r -s -p "Codemagic API token: " CODEMAGIC_API_TOKEN <&3; then
  printf '\nError: could not read the API token.\n' >&2
  exit 1
fi
printf '\n' >&3

if [[ -z "$CODEMAGIC_API_TOKEN" ]]; then
  printf 'Error: API token cannot be empty.\n' >&2
  exit 1
fi

printf 'Queuing workflow "%s" on branch "%s"...\n' "$WORKFLOW_ID" "$BRANCH"
curl --fail-with-body --silent --show-error \
  --request POST \
  --header "x-auth-token: ${CODEMAGIC_API_TOKEN}" \
  --header "Content-Type: application/json" \
  --data '{"workflow_id":"ios-app-build","branch":"feature/subjects"}' \
  "$API_URL"
printf '\n'
