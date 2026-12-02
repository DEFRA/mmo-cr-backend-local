#!/usr/bin/env node
// Create a test account in the Entra External ID tenant via the native
// authentication REST API (same protocol MSAL's native-auth SDK uses under
// the hood). No Xcode/simulator/device needed.
//
// Usage:
//   node create-user.mjs <email> <password>
//   node create-user.mjs                # uses the hard-coded defaults below
//
// You'll be prompted for the one-time email verification code Entra sends.

import readline from 'node:readline/promises';
import { stdin, stdout } from 'node:process';
import { postForm, fail, clientId } from './http.mjs';
import { config } from './config.mjs';

// Hard-code here if you'd rather not pass CLI args every time.
const DEFAULT_EMAIL = 'test-user@example.com';
const DEFAULT_PASSWORD = 'ChangeMe!1234';

const email = process.argv[2] ?? DEFAULT_EMAIL;
const password = process.argv[3] ?? DEFAULT_PASSWORD;

async function prompt(question) {
  const rl = readline.createInterface({ input: stdin, output: stdout });
  const answer = await rl.question(question);
  rl.close();
  return answer;
}

async function main() {
  console.log(`Signing up ${email} against ${config.tenantSubdomain} ...`);

  // Step 1: start the sign-up flow (submit username + password up front).
  let r = await postForm('/signup/v1.0/start', {
    client_id: clientId(),
    username: email,
    password,
    challenge_type: 'oob password redirect',
  });
  if (!r.ok) fail('signup/start', r);
  let token = r.body.continuation_token;

  // Step 2: ask Entra which challenge to use (email OTP for this tenant).
  r = await postForm('/signup/v1.0/challenge', {
    client_id: clientId(),
    continuation_token: token,
    challenge_type: 'oob password redirect',
  });
  if (!r.ok) fail('signup/challenge', r);
  token = r.body.continuation_token;
  console.log(`A verification code was sent to ${email}.`);

  // Step 3: submit the OTP code the user received by email.
  const code = await prompt('Enter the verification code: ');
  r = await postForm('/signup/v1.0/continue', {
    client_id: clientId(),
    continuation_token: token,
    grant_type: 'oob',
    oob: code.trim(),
  });
  if (!r.ok) fail('signup/continue (oob)', r);
  token = r.body.continuation_token;

  // Step 4: supply any required user attributes, if the tenant's user flow
  // collects them (e.g. displayName). Loop until Entra stops asking.
  while (r.body?.error === 'attributes_required' || r.body?.required_attributes) {
    const required = r.body.required_attributes ?? [];
    const attributes = {};
    for (const attr of required) {
      const value = await prompt(`Enter value for "${attr.name}": `);
      attributes[attr.name] = value;
    }
    r = await postForm('/signup/v1.0/continue', {
      client_id: clientId(),
      continuation_token: token,
      grant_type: 'attributes',
      attributes: JSON.stringify(attributes),
    });
    if (!r.ok && r.body?.error !== 'attributes_required') fail('signup/continue (attributes)', r);
    token = r.body.continuation_token;
  }

  console.log('✓ Account created.');

  // Step 5 (optional): auto sign-in using the continuation token.
  r = await postForm('/oauth2/v2.0/token', {
    client_id: clientId(),
    continuation_token: token,
    grant_type: 'continuation_token',
    scope: config.scope,
  });
  if (!r.ok) {
    console.warn('Account created, but auto sign-in after sign-up failed:');
    console.warn(JSON.stringify(r.body, null, 2));
    return;
  }

  console.log('✓ Signed in automatically after sign-up.');
  console.log(JSON.stringify(r.body, null, 2));
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
