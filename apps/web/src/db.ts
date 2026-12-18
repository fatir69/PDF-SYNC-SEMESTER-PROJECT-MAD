import Dexie, { type EntityTable } from 'dexie';
import type { HighlightData, Kind, PdfData, PositionData } from '@pdf-sync/protocol';

interface Synced { id: string; updatedAt: number; deviceId: string }
export type Pdf = Synced & PdfData;
export type Position = Synced & PositionData; // id = the pdf's id
export type Highlight = Synced & HighlightData;

export type Status = 'available' | 'not-downloaded' | 'removed-here';
/** Per-device state, never synced. */
export interface Local { id: string; status: Status; uploaded: boolean; page: number }

export const db = new Dexie('pdf-sync') as Dexie & {
  pdfs: EntityTable<Pdf, 'id'>;
  positions: EntityTable<Position, 'id'>;
  highlights: EntityTable<Highlight, 'id'>;
  local: EntityTable<Local, 'id'>;
  files: EntityTable<{ id: string; blob: Blob }, 'id'>;
  outbox: EntityTable<{ key: string; kind: Kind; id: string }, 'key'>;
  texts: EntityTable<{ id: string; pages: string[] }, 'id'>; // per-device search index
};
db.version(1).stores({
  pdfs: 'id',
  positions: 'id',
  highlights: 'id, pdfId',
  local: 'id, status',
  files: 'id',
  outbox: 'key',
});
db.version(2).stores({ texts: 'id' });

export const deviceId: string = localStorage.deviceId ??= crypto.randomUUID();

export async function sha256(data: ArrayBuffer) {
  const hash = new Uint8Array(await crypto.subtle.digest('SHA-256', data));
  return Array.from(hash, (b) => b.toString(16).padStart(2, '0')).join('');
}

const KIND = { pdfs: 'pdf', positions: 'position', highlights: 'highlight' } as const;
type SyncedTable = keyof typeof KIND;
type Row<T extends SyncedTable> = T extends 'pdfs' ? Pdf : T extends 'positions' ? Position : Highlight;

/** Save a synced record locally and queue it for the next push. */
export function save<T extends SyncedTable>(table: T, row: Omit<Row<T>, 'updatedAt' | 'deviceId'>) {
  return db.transaction('rw', db[table], db.outbox, async () => {
    await (db[table] as unknown as EntityTable<Row<T>, 'id'>).put({ ...row, updatedAt: Date.now(), deviceId } as Row<T>);
    await db.outbox.put({ key: `${KIND[table]}:${row.id}`, kind: KIND[table], id: row.id });
  });
}
