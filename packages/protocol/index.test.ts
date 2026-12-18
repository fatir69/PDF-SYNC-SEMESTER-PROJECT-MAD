import { test } from 'node:test';
import assert from 'node:assert/strict';
import { isNewer } from './index.ts';

test('isNewer: newest updatedAt wins, deviceId breaks ties', () => {
  const old = { updatedAt: 1, deviceId: 'b' };
  const newer = { updatedAt: 2, deviceId: 'a' };
  assert.equal(isNewer(newer, old), true);
  assert.equal(isNewer(old, newer), false);
  assert.equal(isNewer(old, undefined), true);
  assert.equal(isNewer({ updatedAt: 1, deviceId: 'b' }, { updatedAt: 1, deviceId: 'a' }), true);
  assert.equal(isNewer({ updatedAt: 1, deviceId: 'a' }, { updatedAt: 1, deviceId: 'b' }), false);
  assert.equal(isNewer(old, old), false);
});
