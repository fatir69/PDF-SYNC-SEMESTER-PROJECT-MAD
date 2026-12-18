// @vitest-environment node
// Runs the real sync engine against the real server; "the phone" is played by direct API calls.
import 'fake-indexeddb/auto';
import { afterAll, beforeAll, expect, test } from 'vitest';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import type { AddressInfo } from 'node:net';

const TOKEN = 'sync-test-token-0123456789';
(globalThis as { localStorage?: unknown }).localStorage = { token: TOKEN, deviceName: 'laptop' };

const { buildApp } = await import('../../server/src/app.ts');
const { db, save, sha256, deviceId } = await import('./db.ts');
const { sync, settings } = await import('./sync.ts');

let app: Awaited<ReturnType<typeof buildApp>>;
let dir: string;
let base: string;
const phone = (path: string, init: RequestInit = {}) =>
  fetch(`${base}/api${path}`, { ...init, headers: { authorization: `Bearer ${TOKEN}`, 'content-type': 'application/json', ...init.headers } });

beforeAll(async () => {
  dir = await mkdtemp(join(tmpdir(), 'pdf-sync-web-'));
  app = await buildApp({ dataDir: dir, token: TOKEN });
  await app.listen({ port: 0, host: '127.0.0.1' });
  base = `http://127.0.0.1:${(app.server.address() as AddressInfo).port}`;
  localStorage.serverUrl = base;
});
afterAll(async () => { await app.close(); await rm(dir, { recursive: true }); });

const bytes = new TextEncoder().encode('%PDF-1.4 fake test pdf');
const pdfId = await sha256(bytes.buffer);

test('pushes a new PDF, its file and edits; clears the outbox', async () => {
  expect(settings.url).toBe(base);
  await save('pdfs', { id: pdfId, title: 'Test', size: bytes.length, folder: '', tags: [] });
  await db.files.put({ id: pdfId, blob: new Blob([bytes]) });
  await db.local.put({ id: pdfId, status: 'available', uploaded: false, page: 3 });
  await save('positions', { id: pdfId, page: 3, deviceName: 'laptop' });
  await sync();

  expect(await db.outbox.count()).toBe(0);
  expect((await db.local.get(pdfId))?.uploaded).toBe(true);
  const server = await (await phone('/changes?since=0')).json();
  expect(server.records.map((r: { kind: string }) => r.kind).sort()).toEqual(['pdf', 'position']);
  expect(new Uint8Array(await (await phone(`/pdfs/${pdfId}`)).arrayBuffer())).toEqual(bytes);
});

test('pull applies newer edits from the phone and keeps newer local ones', async () => {
  const now = Date.now();
  const hl = { pdfId, page: 1, rects: [[1, 2, 3, 4]], text: 't', color: 'green', note: 'from phone', deleted: false };
  await phone('/changes', { method: 'POST', body: JSON.stringify({ records: [
    { kind: 'position', id: pdfId, updatedAt: now + 1000, deviceId: 'phone', data: { page: 9, deviceName: 'phone' } },
    { kind: 'highlight', id: 'h1', updatedAt: now, deviceId: 'phone', data: hl },
  ] }) });
  // A local edit to the same highlight that is newer than the phone's must win.
  await db.highlights.put({ id: 'h1', ...hl, note: 'newer on laptop', updatedAt: now + 5000, deviceId } as never);
  await db.outbox.put({ key: 'highlight:h1', kind: 'highlight', id: 'h1' });
  await sync();

  expect((await db.positions.get(pdfId))?.page).toBe(9);
  expect((await db.highlights.get('h1'))?.note).toBe('newer on laptop');
  const server = await (await phone('/changes?since=0')).json();
  expect(server.records.find((r: { id: string }) => r.id === 'h1').data.note).toBe('newer on laptop');
});

test('a PDF added on the phone is downloaded and hash-checked; removed-here is never re-downloaded', async () => {
  const other = new TextEncoder().encode('%PDF-1.4 added on phone');
  const otherId = await sha256(other.buffer);
  await phone(`/pdfs/${otherId}`, { method: 'PUT', headers: { 'content-type': 'application/octet-stream' }, body: other });
  await phone('/changes', { method: 'POST', body: JSON.stringify({ records: [
    { kind: 'pdf', id: otherId, updatedAt: Date.now(), deviceId: 'phone', data: { title: 'Phone PDF', size: other.length, folder: '', tags: [] } },
  ] }) });
  await sync();
  expect((await db.local.get(otherId))?.status).toBe('available');
  expect((await db.files.get(otherId))?.blob.size).toBe(other.length);

  await db.files.delete(otherId);
  await db.local.update(otherId, { status: 'removed-here' });
  await phone('/changes', { method: 'POST', body: JSON.stringify({ records: [
    { kind: 'pdf', id: otherId, updatedAt: Date.now() + 1, deviceId: 'phone', data: { title: 'Renamed', size: other.length, folder: '', tags: [] } },
  ] }) });
  await sync();
  expect((await db.local.get(otherId))?.status).toBe('removed-here');
  expect(await db.files.get(otherId)).toBeUndefined();
  expect((await db.pdfs.get(otherId))?.title).toBe('Renamed');
});

test('a wrong server address keeps edits queued instead of dropping them', async () => {
  localStorage.serverUrl = `${base}/api`; // every request now hits /api/api/... and gets 404
  await save('positions', { id: pdfId, page: 5, deviceName: 'laptop' });
  await sync();
  expect(await db.outbox.count()).toBe(1);
  localStorage.serverUrl = base;
  await sync();
  expect(await db.outbox.count()).toBe(0);
});

test('a server outage is reported, not thrown', async () => {
  localStorage.serverUrl = 'http://127.0.0.1:9';
  await save('positions', { id: pdfId, page: 4, deviceName: 'laptop' });
  await sync();
  expect(await db.outbox.count()).toBe(1); // still queued for the retry
  localStorage.serverUrl = base;
  await sync();
  expect(await db.outbox.count()).toBe(0);
});
