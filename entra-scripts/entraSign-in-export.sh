#!/usr/bin/env bash
# Signs in to Entra, exports TOKEN as a Bearer access token, and decodes it.
#
# Usage: ./entra-scripts/entraSign-in-export.sh <username> <password>
#
# Example:
#   source ./entra-scripts/entraSign-in-export.sh juan.ortega-contreras+test1@capgemini.com entraTest1
#
# Note: run with `source` (or `.`) if you want TOKEN exported into your
# current shell; running it normally will only export it for this script.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

USERNAME="${1:-}"
PASSWORD="${2:-}"

if [[ -z "$USERNAME" || -z "$PASSWORD" ]]; then
  echo "Usage: $0 <username> <password>" >&2
  return 1 2>/dev/null || exit 1
fi

SIGNIN_OUTPUT="$("$SCRIPT_DIR/entraSign-in.sh" "$USERNAME" "$PASSWORD")"
SIGNIN_STATUS=$?

if [[ $SIGNIN_STATUS -ne 0 ]]; then
  echo "Error: sign-in failed for $USERNAME" >&2
  echo "$SIGNIN_OUTPUT" >&2
  return 1 2>/dev/null || exit 1
fi

ACCESS_TOKEN="$(echo "$SIGNIN_OUTPUT" | sed -n '/{/,$p' | jq -r '.access_token // empty')"

if [[ -z "$ACCESS_TOKEN" || "$ACCESS_TOKEN" == "null" ]]; then
  echo "Error: sign-in did not return an access_token" >&2
  echo "$SIGNIN_OUTPUT" >&2
  return 1 2>/dev/null || exit 1
fi

export TOKEN="Bearer $ACCESS_TOKEN"

if ! node "$SCRIPT_DIR/decode-token.mjs" "$ACCESS_TOKEN"; then
  echo "Error: failed to decode access_token" >&2
  return 1 2>/dev/null || exit 1
fi

echo "TOKEN exported successfully."
