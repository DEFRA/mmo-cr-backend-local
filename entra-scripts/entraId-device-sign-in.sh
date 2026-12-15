#!/bin/sh
# Sign in to Entra ID (workforce tenant) using the OAuth2 device code flow.
# Works with MFA / Conditional Access: you authenticate in a browser.
# POSIX sh + curl, no other dependencies (jq is used for output if present).
#
# Usage:
#   ./entraId-device-sign-in.sh
#
# Fill in the defaults below (or override with env vars).

ENTRA_ISSUER=${ENTRA_ISSUER:-}                    # e.g. https://login.microsoftonline.com/<tenant-id>/v2.0
ENTRA_AUDIENCE=${ENTRA_AUDIENCE:-8bc065bf-046f-4d18-834a-753b325e5221}                # API app id URI or client id, e.g. api://<api-client-id>
ENTRA_OIDC_METADATA_URL=${ENTRA_OIDC_METADATA_URL:-} # e.g. https://login.microsoftonline.com/<tenant-id>/v2.0/.well-known/openid-configuration

TENANT_ID=${TENANT_ID:-6f504113-6b64-43f2-ade9-242e05780007}
CLIENT_ID=${CLIENT_ID:-3654a694-0443-4a4d-b720-a1ff80a8dafd}  # app registration that has been granted the API scope
CLIENT_SECRET=${CLIENT_SECRET:-} # only needed if the app is a confidential client

# Scope requested. Defaults to all delegated permissions granted on the API.
ENTRA_SCOPE=${ENTRA_SCOPE:-}

command -v curl >/dev/null 2>&1 || { echo "curl is required" >&2; exit 1; }

[ -n "$CLIENT_ID" ] || { echo "CLIENT_ID is required" >&2; exit 1; }

# Derive missing values.
if [ -z "$ENTRA_OIDC_METADATA_URL" ]; then
  if [ -n "$ENTRA_ISSUER" ]; then
    ENTRA_OIDC_METADATA_URL="${ENTRA_ISSUER%/}/.well-known/openid-configuration"
  elif [ -n "$TENANT_ID" ]; then
    ENTRA_OIDC_METADATA_URL="https://login.microsoftonline.com/${TENANT_ID}/v2.0/.well-known/openid-configuration"
  else
    echo "Set ENTRA_OIDC_METADATA_URL, ENTRA_ISSUER or TENANT_ID" >&2; exit 1
  fi
fi

if [ -z "$ENTRA_SCOPE" ]; then
  [ -n "$ENTRA_AUDIENCE" ] || { echo "Set ENTRA_SCOPE or ENTRA_AUDIENCE" >&2; exit 1; }
  case "$ENTRA_AUDIENCE" in
    api://*|http://*|https://*) AUD_URI=$ENTRA_AUDIENCE ;;
    *) AUD_URI="api://${ENTRA_AUDIENCE}" ;;
  esac
  ENTRA_SCOPE="openid profile offline_access ${AUD_URI%/}/.default"
fi

# json_get <json> <key>: extract a top-level string/number value.
json_get() {
  printf '%s' "$1" | tr -d '\n' | sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\{0,1\}\([^\",}]*\)\"\{0,1\}.*/\1/p"
}

pretty() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s\n' "$1" | jq . 2>/dev/null || printf '%s\n' "$1"
  else
    printf '%s\n' "$1"
  fi
}

echo "Reading OIDC metadata ..."
META=$(curl -sS -f "$ENTRA_OIDC_METADATA_URL") || { echo "Could not fetch metadata" >&2; exit 1; }
TOKEN_ENDPOINT=$(json_get "$META" token_endpoint)
DEVICE_ENDPOINT=$(json_get "$META" device_authorization_endpoint)
[ -n "$TOKEN_ENDPOINT" ] && [ -n "$DEVICE_ENDPOINT" ] || { echo "Endpoints not found in metadata" >&2; exit 1; }

SECRET_ARGS=""
[ -n "$CLIENT_SECRET" ] && SECRET_ARGS="yes"

# Step 1: request a device code.
RESP=$(curl -sS -X POST "$DEVICE_ENDPOINT" \
  --data-urlencode "client_id=${CLIENT_ID}" \
  --data-urlencode "scope=${ENTRA_SCOPE}" \
  ${SECRET_ARGS:+--data-urlencode "client_secret=${CLIENT_SECRET}"})
DEVICE_CODE=$(json_get "$RESP" device_code)
if [ -z "$DEVICE_CODE" ]; then
  echo "x device code request failed" >&2
  pretty "$RESP" >&2
  exit 1
fi
USER_CODE=$(json_get "$RESP" user_code)
VERIFY_URL=$(json_get "$RESP" verification_uri)
EXPIRES=$(json_get "$RESP" expires_in)
INTERVAL=$(json_get "$RESP" interval)
INTERVAL=${INTERVAL:-5}

echo ""
echo "Open ${VERIFY_URL} and enter code: ${USER_CODE}"
echo "(complete MFA in the browser; waiting up to ${EXPIRES}s)"
echo ""

# Step 2: poll the token endpoint until the user finishes signing in.
ELAPSED=0
while [ "$ELAPSED" -lt "${EXPIRES:-900}" ]; do
  sleep "$INTERVAL"
  ELAPSED=$((ELAPSED + INTERVAL))
  BODY=$(curl -sS -X POST "$TOKEN_ENDPOINT" \
    --data-urlencode "client_id=${CLIENT_ID}" \
    --data-urlencode "grant_type=urn:ietf:params:oauth:grant-type:device_code" \
    --data-urlencode "device_code=${DEVICE_CODE}" \
    ${SECRET_ARGS:+--data-urlencode "client_secret=${CLIENT_SECRET}"})
  if [ -n "$(json_get "$BODY" access_token)" ]; then
    echo "Signed in."
    pretty "$BODY"
    exit 0
  fi
  ERR=$(json_get "$BODY" error)
  case "$ERR" in
    authorization_pending) ;;
    slow_down) INTERVAL=$((INTERVAL + 5)) ;;
    *)
      echo "x sign-in failed (${ERR})" >&2
      pretty "$BODY" >&2
      exit 1
      ;;
  esac
done

echo "x timed out waiting for sign-in" >&2
exit 1
