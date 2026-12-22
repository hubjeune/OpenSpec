import { afterEach, expect, it, vi } from 'vitest';
import { markForkBinary } from '../src/core/global-config.js';
import { isTelemetryEnabled } from '../src/telemetry/index.js';

afterEach(() => vi.unstubAllEnvs());

it('OPEN-5: a fork version check cannot send upstream telemetry', () => {
  vi.stubEnv('OPENSPEC_TELEMETRY', '1');
  vi.stubEnv('DO_NOT_TRACK', '0');
  vi.stubEnv('CI', 'false');
  markForkBinary();
  expect(isTelemetryEnabled()).toBe(false);
});
