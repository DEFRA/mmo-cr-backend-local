#!/usr/bin/env node
// Sign in an existing user via the native authentication REST API.
//
// Usage:
//   node sign-in.mjs <email> <password>
//   node sign-in.mjs                # uses the hard-coded defaults below

import { postForm, fail, clientId } from './http.mjs';
import { config } from './config.mjs';

// Hard-code here if you'd rather not pass CLI args every time.
const DEFAULT_EMAIL = 'test-user@example.com';
const DEFAULT_PASSWORD = 'ChangeMe!1234';

const email = process.argv[2] ?? DEFAULT_EMAIL;
const password = process.argv[3] ?? DEFAULT_PASSWORD;

async function main() {
  console.log(`Signing in ${email} against ${config.tenantSubdomain} ...`);

  // Step 1: start the sign-in flow.
  let r = await postForm('/oauth2/v2.0/initiate', {
    client_id: clientId(),
    username: email,
    challenge_type: 'password redirect',
  });
  if (!r.ok) fail('oauth2/initiate', r);
  let token = r.body.continuation_token;

  // Step 2: ask Entra to select a challenge method (password, for this tenant).
  r = await postForm('/oauth2/v2.0/challenge', {
    client_id: clientId(),
    continuation_token: token,
    challenge_type: 'password redirect',
  });
  if (!r.ok) fail('oauth2/challenge', r);
  token = r.body.continuation_token;

  // Step 3: submit the password to get tokens.
  r = await postForm('/oauth2/v2.0/token', {
    client_id: clientId(),
    continuation_token: token,
    grant_type: 'password',
    password,
    scope: config.scope,
  });
  if (!r.ok) fail('oauth2/token', r);

  console.log('✓ Signed in.');
  console.log(JSON.stringify(r.body, null, 2));
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
