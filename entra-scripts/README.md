# Entra External ID — REST test scripts

Create and sign in test users against the DEFRA Entra External ID (CIAM)
tenant **without** running the iOS app, Xcode, or a simulator/device.

These call the same [native authentication REST API](https://learn.microsoft.com/en-us/entra/identity-platform/reference-native-authentication-api)
that `AuthenticationService.swift` drives through the MSAL Native Auth SDK —
same tenant, same client ID, same flows (email + password, email OTP
verification), just scripted over HTTP instead of through SwiftUI.

Requires Node.js 18+ (uses the built-in `fetch`).

## Configure

Defaults in [config.mjs](./config.mjs) already match
[EntraConfiguration.swift](../../entra-id-poc/EntraConfiguration.swift)
(tenant subdomain + client ID). Override with env vars if needed, e.g. to
point at a different tenant/app registration:

```bash
export CLIENT_ID=...
export TENANT_SUBDOMAIN=...
export TENANT_DOMAIN=...   # "<subdomain>.onmicrosoft.com" — confirm in the
                           # admin center if you get a tenant-not-found error
export API_SCOPE=...       # API scope of the Catch Recording Service
export SCOPE=...           # optional: override the full scope string
```

The default scope is `openid profile offline_access <API_SCOPE>`
(`API_SCOPE` defaults to
`api://8bc065bf-046f-4d18-834a-753b325e5221/access_as_user`). The API scope is
required: Entra sets the access token's `aud` from the requested scopes, so
without it the access token is not audienced for the service and is rejected
with `INVALID_AUDIENCE`/signature errors.

## Create a user (sign-up)

```bash
node create-user.mjs you@example.com 'Some-Strong-P@ssw0rd'
```

You'll be prompted for the one-time code emailed by Entra, and for any
required profile attributes the tenant's sign-up user flow collects. On
success it also exchanges the continuation token for tokens (auto sign-in
after sign-up), printing the ID/access/refresh tokens as JSON.

## Sign in (existing user)

```bash
node sign-in.mjs you@example.com 'Some-Strong-P@ssw0rd'
```

Prints the token response (ID token, access token, refresh token) as JSON on
success.

## Notes

- No CLI args needed every time: edit `DEFAULT_EMAIL`/`DEFAULT_PASSWORD` at
  the top of each script instead.
- If the tenant enforces MFA, these scripts don't implement the
  `mfa_required`/`/introspect` loop — add it if your test tenant needs it.
- Microsoft explicitly discourages raw native-auth HTTP calls for production
  apps (use an MSAL SDK there); this is fine for test/account-provisioning
  tooling where no UI is involved.
