// Central config for the test scripts. Values mirror EntraConfiguration.swift.
// Override any of them with environment variables so nothing needs to be
// hard-coded or committed differently per person running the scripts.
//
// Usage:
//   CLIENT_ID=... TENANT_SUBDOMAIN=... node create-user.mjs ...
// or copy .env.example to .env and `node --env-file=.env create-user.mjs ...`

export const config = {
  // Application (client) ID of the PoC app registration (public client).
  clientId: process.env.CLIENT_ID ?? '54911235-9884-41b9-ba69-8b44ac8e1a1d',
  // clientId: process.env.CLIENT_ID ?? '4190bf9c-eb4c-4d0c-b8ab-1512f01bc7e5',

  // Subdomain of the Microsoft Entra External ID (CIAM) tenant,
  // e.g. "defraexternal" for https://defraexternal.ciamlogin.com.
  tenantSubdomain: process.env.TENANT_SUBDOMAIN ?? 'EXTIDMMOExternalTenantDev',

  // The "<subdomain>.onmicrosoft.com" path segment used by the native auth API.
  // This is usually the same subdomain, but confirm it in Entra admin center
  // (Identity > External Identities > your tenant > Overview > Primary domain)
  // if these scripts get a 400 "tenant not found" style error.
  tenantDomain:
    process.env.TENANT_DOMAIN ?? 'EXTIDMMOExternalTenantDev.onmicrosoft.com',

  // API scope for the Catch Recording Service (its ENTRA_AUDIENCE). It MUST be
  // part of the requested scope: the v2.0 endpoint sets the access token's
  // `aud` from the resource implied by the requested scopes. With only
  // OIDC scopes Entra doesn't reliably return an access_token audienced for
  // our API, and the service rejects it (INVALID_AUDIENCE / signature errors).
  apiScope:
    process.env.API_SCOPE ??
    'api://8bc065bf-046f-4d18-834a-753b325e5221/access_as_user',

  // Scopes requested when exchanging credentials for tokens: the base OIDC
  // scopes (explicit since we're not using MSAL) plus the API scope above.
  // Set SCOPE to override the whole string; API_SCOPE to change only the API part.
  get scope() {
    return (
      process.env.SCOPE ?? `openid profile offline_access ${this.apiScope}`
    );
  },
};

export const baseUrl = `https://${config.tenantSubdomain}.ciamlogin.com/${config.tenantDomain}`;
