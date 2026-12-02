#!/bin/sh
# Sign in an existing user via the native authentication REST API.
# POSIX sh + curl equivalent of sign-in.mjs (no Node.js required).
#
# Usage:
#   ./sign-in.sh <email> <password>
#   ./sign-in.sh                    # uses the defaults below
#
# Env overrides (same as config.mjs): CLIENT_ID, TENANT_SUBDOMAIN,
# TENANT_DOMAIN, API_SCOPE, SCOPE.
#
# The API scope is required: Entra sets the access token's `aud` from the
# requested scopes, so without it the token is rejected by the service
# (INVALID_AUDIENCE / signature errors).

DEFAULT_EMAIL='test-user@example.com'
DEFAULT_PASSWORD='ChangeMe!1234'

EMAIL=${1:-$DEFAULT_EMAIL}
PASSWORD=${2:-$DEFAULT_PASSWORD}

CLIENT_ID=${CLIENT_ID:-54911235-9884-41b9-ba69-8b44ac8e1a1d}
TENANT_SUBDOMAIN=${TENANT_SUBDOMAIN:-EXTIDMMOExternalTenantDev}
TENANT_DOMAIN=${TENANT_DOMAIN:-EXTIDMMOExternalTenantDev.onmicrosoft.com}
API_SCOPE=${API_SCOPE:-api://8bc065bf-046f-4d18-834a-753b325e5221/access_as_user}
SCOPE=${SCOPE:-openid profile offline_access $API_SCOPE}

BASE_URL="https://${TENANT_SUBDOMAIN}.ciamlogin.com/${TENANT_DOMAIN}"

command -v curl >/dev/null 2>&1 || { echo "curl is required" >&2; exit 1; }

# post_form <path> <curl --data-urlencode args...>; sets BODY and exits on HTTP >= 400.
post_form() {
  path=$1
  shift
  RESP=$(curl -sS -w '\n%{http_code}' -X POST "${BASE_URL}${path}" \
    -H 'Content-Type: application/x-www-form-urlencoded' "$@") || exit 1
  STATUS=$(printf '%s\n' "$RESP" | tail -n 1)
  BODY=$(printf '%s\n' "$RESP" | sed '$d')
  if [ "$STATUS" -ge 400 ]; then
    echo "" >&2
    echo "x ${path} failed (HTTP ${STATUS})" >&2
    pretty "$BODY" >&2
    exit 1
  fi
}

pretty() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s\n' "$1" | jq . 2>/dev/null || printf '%s\n' "$1"
  else
    printf '%s\n' "$1"
  fi
}

continuation_token() {
  printf '%s' "$BODY" | sed -n 's/.*"continuation_token"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
}

echo "Signing in ${EMAIL} against ${TENANT_SUBDOMAIN} ..."

# Step 1: start the sign-in flow.
post_form /oauth2/v2.0/initiate \
  --data-urlencode "client_id=${CLIENT_ID}" \
  --data-urlencode "username=${EMAIL}" \
  --data-urlencode "challenge_type=password redirect"
TOKEN=$(continuation_token)

# Step 2: select a challenge method (password).
post_form /oauth2/v2.0/challenge \
  --data-urlencode "client_id=${CLIENT_ID}" \
  --data-urlencode "continuation_token=${TOKEN}" \
  --data-urlencode "challenge_type=password redirect"
TOKEN=$(continuation_token)

# Step 3: submit the password to get tokens.
post_form /oauth2/v2.0/token \
  --data-urlencode "client_id=${CLIENT_ID}" \
  --data-urlencode "continuation_token=${TOKEN}" \
  --data-urlencode "grant_type=password" \
  --data-urlencode "password=${PASSWORD}" \
  --data-urlencode "scope=${SCOPE}"

echo "Signed in."
pretty "$BODY"
