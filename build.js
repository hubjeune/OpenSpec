#!/usr/bin/env node

import { execFileSync } from 'child_process';
import { existsSync, rmSync } from 'fs';
import { createRequire } from 'module';

const require = createRequire(import.meta.url);

const resolveTsc = () => {
  try {
    return require.resolve('typescript/bin/tsc');
    // eslint-disable-next-line no-empty
  } catch {}
  return null;
};

// npm runs `prepare` for git dependencies before dependencies are installed.
// If the compiler is not available yet, install the project dependencies ourselves.
const ensureCompiler = () => {
  if (resolveTsc()) return;
  console.log('typescript not found — installing dependencies...\n');
  // Drop inherited npm config (e.g. npm_config_prefix from an outer global
  // install) so the inner install targets this package's own node_modules.
  const env = {};
  for (const [key, value] of Object.entries(process.env)) {
    const lower = key.toLowerCase();
    if (lower === 'npm_config_prefix' || lower === 'npm_config_global') continue;
    env[key] = value;
  }
  execFileSync('npm', ['install', '--no-audit', '--no-fund', '--no-progress'], { stdio: 'inherit', env });
  if (!resolveTsc()) {
    throw new Error('typescript could not be installed automatically');
  }
};

console.log('🔨 Building OpenSpec...\n');

// Clean dist directory
if (existsSync('dist')) {
  console.log('Cleaning dist directory...');
  rmSync('dist', { recursive: true, force: true });
}

// Run TypeScript compiler (use local version explicitly)
console.log('Compiling TypeScript...');
try {
  ensureCompiler();
  const tscPath = resolveTsc();
  execFileSync(process.execPath, [tscPath, '--version'], { stdio: 'inherit' });
  execFileSync(process.execPath, [tscPath], { stdio: 'inherit' });
  console.log('\n✅ Build completed successfully!');
} catch (error) {
  console.error('\n❌ Build failed!');
  if (error) {
    const stderr = error.stderr ? error.stderr.toString().trim() : '';
    if (stderr) console.error(stderr);
    if (error.message) console.error(error.message);
    if (error.stack) console.error(error.stack);
  }
  process.exit(1);
}