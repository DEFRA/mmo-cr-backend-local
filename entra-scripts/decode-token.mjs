#!/usr/bin/env node
// Usage: node decode-token.mjs <jwt>   (or: echo <jwt> | node decode-token.mjs)
import { readFileSync } from 'node:fs'

let token = process.argv[2]
if (!token && !process.stdin.isTTY) token = readFileSync(0, 'utf8')
token = (token || '').trim().replace(/^Bearer\s+/i, '')

if (!token) {
  console.error('Usage: node decode-token.mjs <jwt>')
  process.exit(1)
}

try {
  const [header, payload] = token
    .split('.')
    .slice(0, 2)
    .map((s) => JSON.parse(Buffer.from(s, 'base64url')))
  console.log(header)
  console.log(payload)
} catch {
  console.error('Invalid JWT')
  process.exit(1)
}
