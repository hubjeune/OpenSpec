#!/usr/bin/env node
import { createHash } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const version = process.argv[2];
const directory = process.argv[3];
if (!/^\d{1,10}\.\d{1,10}\.\d{1,10}-fork\.\d{1,10}$/.test(version ?? '') || !directory || process.argv.length !== 4) {
  throw new Error('Usage: node scripts/fork/prepare.mjs <fork-version> <asset-directory>');
}
const assets = ['darwin-arm64', 'darwin-x64', 'linux-arm64', 'linux-x64'];
const template = await readFile(fileURLToPath(new URL('./install.sh.in', import.meta.url)), 'utf8');
let result = template.replaceAll('@FORK_VERSION@', version);
for (const asset of assets) {
  const data = await readFile(path.join(directory, `openspec-${asset}`));
  if (!data.length) throw new Error(`Empty asset: ${asset}`);
  const digest = createHash('sha256').update(data).digest('hex');
  result = result.replaceAll(`@SHA_${asset.replace('-', '_').toUpperCase()}@`, digest);
}
if (/@(?:FORK_VERSION|SHA_[A-Z_]+)@/.test(result)) throw new Error('Unfilled installer pin');
await writeFile(path.join(directory, `install-${version}.sh`), result, { flag: 'wx', mode: 0o644 });
