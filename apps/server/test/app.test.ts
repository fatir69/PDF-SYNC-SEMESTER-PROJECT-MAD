import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { buildApp } from '../src/app.ts';

const TOKEN = 'test-token-0123456789';
const auth = { authorization: `Bearer ${TOKEN}` };
const fixtures = JSON.parse(await readFile(new URL('../../../packages/protocol/fixtures/records.json', import.meta.url), 'utf8'));
const SHA_OF_TEST = '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08'; // sha256("test")

async function setup(t: import('node:test').TestContext) {
  const dir = await mkdtemp(join(tmpdir(), 'pdf-sync-'));
  const app = await buildApp({ dataDir: dir, token: TOKEN });
  t.after(async () => { await app.close(); await rm(dir, { recursive: true }); });
  return app;
}

test('health is public, everything else needs the token', async (t) => {
  const app = await setup(t);
  assert.equal((await app.inject('/api/health')).statusCode, 200);
  assert.equal((await app.inject('/api/changes')).statusCode, 401);
  assert.equal((await app.inject({ url: '/api/changes', headers: { authorization: 'Bearer wrong' } })).statusCode, 401);
  assert.equal((await app.inject({ url: '/api/changes', headers: auth })).statusCode, 200);
});

test('refuses to start without a real token', async () => {
  await assert.rejects(buildApp({ dataDir: tmpdir(), token: '' }));
});

test('push/pull with newest-wins and cursors', async (t) => {
  const app = await setup(t);
  const push = (records: unknown[]) => app.inject({ method: 'POST', url: '/api/changes', headers: auth, payload: { records } }).then((r) => r.json());
  const pull = (since: number) => app.inject({ url: `/api/changes?since=${since}`, headers: auth }).then((r) => r.json());

  assert.deepEqual(await push(fixtures), { accepted: 3 });
  const all = await pull(0);
  assert.equal(all.records.length, 3);
  assert.equal(all.cursor, 3);
  assert.deepEqual(all.records[2].data, fixtures[2].data);

  const pos = fixtures[1];
  assert.deepEqual(await push([{ ...pos, updatedAt: pos.updatedAt - 1, data: { page: 1, deviceName: 'old' } }]), { accepted: 0 });
  assert.deepEqual(await push([{ ...pos, updatedAt: pos.updatedAt + 1, data: { page: 40, deviceName: 'laptop' } }]), { accepted: 1 });

  const since = await pull(3);
  assert.equal(since.records.length, 1);
  assert.equal(since.records[0].data.page, 40);
  assert.equal(since.cursor, 4);
  assert.deepEqual(await pull(4), { records: [], cursor: 4 });

  const bad = await app.inject({ method: 'POST', url: '/api/changes', headers: auth, payload: { records: [{ kind: 'nope', id: 'x' }] } });
  assert.equal(bad.statusCode, 400);
});

test('PDF upload is checked against its hash, download and HEAD work', async (t) => {
  const app = await setup(t);
  const put = (sha: string, body: string) => app.inject({ method: 'PUT', url: `/api/pdfs/${sha}`, headers: { ...auth, 'content-type': 'application/octet-stream' }, payload: Buffer.from(body) });

  assert.equal((await app.inject({ method: 'HEAD', url: `/api/pdfs/${SHA_OF_TEST}`, headers: auth })).statusCode, 404);
  assert.equal((await put(SHA_OF_TEST, 'not test')).statusCode, 400);
  assert.equal((await put(SHA_OF_TEST, 'test')).statusCode, 204);
  assert.equal((await app.inject({ method: 'HEAD', url: `/api/pdfs/${SHA_OF_TEST}`, headers: auth })).statusCode, 200);
  const got = await app.inject({ url: `/api/pdfs/${SHA_OF_TEST}`, headers: auth });
  assert.equal(got.statusCode, 200);
  assert.equal(got.body, 'test');
  assert.equal((await app.inject({ url: '/api/pdfs/..%2F..%2Fetc%2Fpasswd', headers: auth })).statusCode, 400);
});
