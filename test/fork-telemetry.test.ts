import { afterEach, expect, it, vi } from 'vitest';
import { markForkBinary } from '../src/core/global-config.js';
import { isTelemetryEnabled } from '../src/telemetry/index.js';

afterEach(() => vi.unstubAllEnvs());

it('the fork installer disables upstream telemetry even when opted in', () => {
  vi.stubEnv('OPENSPEC_TELEMETRY', '1');
  vi.stubEnv('DO_NOT_TRACK', '0');
  vi.stubEnv('CI', 'false');
  expect(isTelemetryEnabled()).toBe(true);
  markForkBinary();
  expect(isTelemetryEnabled()).toBe(false);
});
