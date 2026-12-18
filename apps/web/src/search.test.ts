// @vitest-environment node
import 'fake-indexeddb/auto';
import { expect, test } from 'vitest';

(globalThis as { localStorage?: unknown }).localStorage = {};
const { db } = await import('./db.ts');
const { search } = await import('./search.ts');

const base = { updatedAt: 1, deviceId: 'd' };
await db.pdfs.bulkPut([
  { ...base, id: 'a', title: 'Physics Notes', size: 1, folder: '', tags: [] },
  { ...base, id: 'b', title: 'Removed Book', size: 1, folder: '', tags: [] },
]);
await db.local.bulkPut([
  { id: 'a', status: 'available', uploaded: true, page: 1 },
  { id: 'b', status: 'removed-here', uploaded: true, page: 1 },
]);
await db.texts.bulkPut([
  { id: 'a', pages: ['intro', 'Entropy always increases in a closed system'] },
  { id: 'b', pages: ['entropy appears here too'] },
]);
const hl = { ...base, rects: [], color: 'yellow' as const, deleted: false };
await db.highlights.bulkPut([
  { ...hl, id: 'h1', pdfId: 'a', page: 2, text: 'closed system', note: 'remember entropy for the exam' },
  { ...hl, id: 'h2', pdfId: 'a', page: 1, text: 'gone', note: 'entropy', deleted: true },
  { ...hl, id: 'h3', pdfId: 'b', page: 1, text: 'entropy', note: '' },
]);

test('finds PDF text and notes with page numbers', async () => {
  const hits = await search('ENTROPY');
  expect(hits.map((h) => [h.pdfId, h.kind, h.page])).toEqual([['a', 'note', 2], ['a', 'text', 2]]);
  expect(hits[1].snippet).toContain('Entropy always increases');
});

test('skips deleted highlights and PDFs removed from this device', async () => {
  const hits = await search('entropy');
  expect(hits.some((h) => h.pdfId === 'b')).toBe(false);
  expect(hits.some((h) => h.snippet === 'entropy')).toBe(false);
});

test('matches titles and highlighted text; empty query finds nothing', async () => {
  expect((await search('physics'))[0].kind).toBe('title');
  expect((await search('closed system')).map((h) => h.kind)).toEqual(['highlight', 'text']);
  expect(await search('  ')).toEqual([]);
});
