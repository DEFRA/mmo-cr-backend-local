import { baseUrl, config } from './config.mjs';

/** POST application/x-www-form-urlencoded to a native-auth endpoint and return parsed JSON. */
export async function postForm(path, params) {
  const res = await fetch(`${baseUrl}${path}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams(params),
  });
  const body = await res.json().catch(() => ({}));
  return { ok: res.status < 400, status: res.status, body };
}

export function fail(step, result) {
  console.error(`\n✗ ${step} failed (HTTP ${result.status})`);
  console.error(JSON.stringify(result.body, null, 2));
  process.exit(1);
}

export function clientId() {
  return config.clientId;
}
