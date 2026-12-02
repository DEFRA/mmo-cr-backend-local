# Sign in with curl (step by step)

Manual equivalent of `sign-in.sh`. Run the commands in order in the same
shell. Only `curl` is required (`jq` is optional, for reading the output).

## 0. Variables

```bash
export CLIENT_ID='54911235-9884-41b9-ba69-8b44ac8e1a1d'
export BASE_URL='https://EXTIDMMOExternalTenantDev.ciamlogin.com/EXTIDMMOExternalTenantDev.onmicrosoft.com'
export EMAIL='you@example.com'
export PASSWORD='Some-Strong-P@ssw0rd'

# The API scope is required so the access token's `aud` is our API.
export SCOPE='openid profile offline_access api://8bc065bf-046f-4d18-834a-753b325e5221/access_as_user'
```

## 1. Initiate

```bash
curl -sS -X POST "$BASE_URL/oauth2/v2.0/initiate" \
  -H 'Content-Type: application/x-www-form-urlencoded' \
  --data-urlencode "client_id=$CLIENT_ID" \
  --data-urlencode "username=$EMAIL" \
  --data-urlencode 'challenge_type=password redirect'
```

Copy `continuation_token` from the response:

```bash
export TOKEN='<continuation_token from step 1>'
```

## 2. Challenge

```bash
curl -sS -X POST "$BASE_URL/oauth2/v2.0/challenge" \
  -H 'Content-Type: application/x-www-form-urlencoded' \
  --data-urlencode "client_id=$CLIENT_ID" \
  --data-urlencode "continuation_token=$TOKEN" \
  --data-urlencode 'challenge_type=password redirect'
```

Copy the **new** `continuation_token` from the response (it replaces the
previous one):

```bash
export TOKEN='<continuation_token from step 2>'
```

## 3. Token

```bash
curl -sS -X POST "$BASE_URL/oauth2/v2.0/token" \
  -H 'Content-Type: application/x-www-form-urlencoded' \
  --data-urlencode "client_id=$CLIENT_ID" \
  --data-urlencode "continuation_token=$TOKEN" \
  --data-urlencode 'grant_type=password' \
  --data-urlencode "password=$PASSWORD" \
  --data-urlencode "scope=$SCOPE"
```

The response contains `id_token`, `access_token` and `refresh_token`.

## Notes

- Continuation tokens are short-lived and single-use; if a step fails, restart
  from step 1.
- Add `| jq .` to any command to pretty-print, or
  `| jq -r .continuation_token` to print just the token.
- Optional: check the access token audience (needs `jq` and `base64`):

  ```bash
  echo "$ACCESS_TOKEN" | cut -d. -f2 | tr '_-' '/+' | base64 -d 2>/dev/null | jq '{aud, scp}'
  ```
