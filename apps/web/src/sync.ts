import { useSyncExternalStore } from 'react';
import { isNewer, type Kind, type SyncRecord } from '@pdf-sync/protocol';
import { db, sha256 } from './db.ts';

const TABLE = { pdf: 'pdfs', position: 'positions', highlight: 'highlights' } as const satisfies Record<Kind, string>;
const MB = 1024 * 1024;

export const settings = {
  get url(): string { return (localStorage.serverUrl ?? '').replace(/\/+$/, ''); }, // '' = same server as the app
  get token(): string { return localStorage.token ?? ''; },
  get cellularLimitMB(): number { return Number(localStorage.cellularLimitMB ?? 20); },
};

// ---- status shown in the UI ----
export interface SyncState { running: boolean; lastSynced?: number; error?: string }
let state: SyncState = { running: false, lastSynced: Number(localStorage.lastSynced) || undefined };
const listeners = new Set<() => void>();
const setState = (s: Partial<SyncState>) => { state = { ...state, ...s }; listeners.forEach((l) => l()); };
export const useSyncState = () => useSyncExternalStore((l) => (listeners.add(l), () => listeners.delete(l)), () => state);

async function api(path: string, init: RequestInit = {}) {
  const res = await fetch(`${settings.url}/api${path}`, { ...init, headers: { authorization: `Bearer ${settings.token}`, ...init.headers } });
  // 404 is a normal answer only when asking for a PDF; anywhere else it means a wrong address, and must not count as synced
  const pdfLookup = res.status === 404 && path.startsWith('/pdfs/') && (init.method ?? 'GET') !== 'PUT';
  if (!res.ok && !pdfLookup) throw new Error(res.status === 401 ? 'wrong access token (check Settings)' : `server answered ${res.status}`);
  return res;
}

/** On mobile data, big PDFs wait for Wi-Fi or a manual download. */
export function tooBigForNetwork(bytes: number) {
  const conn = (navigator as Navigator & { connection?: { type?: string; saveData?: boolean } }).connection;
  return (conn?.type === 'cellular' || !!conn?.saveData) && bytes > settings.cellularLimitMB * MB;
}

async function uploadFiles() {
  for (const l of await db.local.filter((l) => l.status === 'available' && !l.uploaded).toArray()) {
    const file = await db.files.get(l.id);
    if (!file || tooBigForNetwork(file.blob.size)) continue;
    if ((await api(`/pdfs/${l.id}`, { method: 'HEAD' })).status === 404) {
      await api(`/pdfs/${l.id}`, { method: 'PUT', headers: { 'content-type': 'application/octet-stream' }, body: file.blob });
    }
    await db.local.update(l.id, { uploaded: true });
  }
}

async function push() {
  const queued = await db.outbox.toArray();
  if (!queued.length) return;
  const records: SyncRecord[] = [];
  for (const q of queued) {
    const row = await db[TABLE[q.kind]].get(q.id);
    if (!row) continue;
    const { id, updatedAt, deviceId, ...data } = row;
    records.push({ kind: q.kind, id, updatedAt, deviceId, data });
  }
  const body = JSON.stringify({ records });
  // keepalive lets the push finish even if the tab is closing (browsers cap it at 64 KB)
  await api('/changes', { method: 'POST', headers: { 'content-type': 'application/json' }, body, keepalive: body.length < 60_000 });
  await db.transaction('rw', [db.outbox, db.pdfs, db.positions, db.highlights], async () => {
    for (const r of records) {
      // an edit made while we were pushing stays queued for next time
      if ((await db[TABLE[r.kind]].get(r.id))?.updatedAt === r.updatedAt) await db.outbox.delete(`${r.kind}:${r.id}`);
    }
  });
}

async function pull() {
  let cursor = Number(localStorage.cursor ?? 0);
  for (;;) {
    const page: { records: SyncRecord[]; cursor: number } = await (await api(`/changes?since=${cursor}`)).json();
    if (!page.records.length) break;
    await db.transaction('rw', [db.pdfs, db.positions, db.highlights, db.local], async () => {
      for (const r of page.records) {
        const table = db[TABLE[r.kind]];
        if (isNewer(r, await table.get(r.id))) await table.put({ ...r.data, id: r.id, updatedAt: r.updatedAt, deviceId: r.deviceId } as never);
        if (r.kind === 'pdf' && !(await db.local.get(r.id))) await db.local.add({ id: r.id, status: 'not-downloaded', uploaded: true, page: 1 });
      }
    });
    localStorage.cursor = cursor = page.cursor;
  }
}

/** Fetch a PDF from the server. Returns false if the other device hasn't uploaded it yet. */
export async function download(id: string) {
  const res = await api(`/pdfs/${id}`);
  if (res.status === 404) return false;
  const data = await res.arrayBuffer();
  if ((await sha256(data)) !== id) throw new Error('A downloaded PDF was corrupted; it will be retried');
  await db.transaction('rw', db.files, db.local, async () => {
    if ((await db.local.get(id))?.status !== 'not-downloaded') return; // removed or restored meanwhile
    await db.files.put({ id, blob: new Blob([data], { type: 'application/pdf' }) });
    await db.local.update(id, { status: 'available' });
  });
  return true;
}

async function downloadFiles() {
  for (const l of await db.local.where('status').equals('not-downloaded').toArray()) {
    const pdf = await db.pdfs.get(l.id);
    if (pdf && !tooBigForNetwork(pdf.size)) await download(l.id);
  }
}

// ---- one sync at a time; retries back off up to 5 minutes ----
let running: Promise<void> | undefined;
let again = false;
let failures = 0;
let retryTimer: ReturnType<typeof setTimeout> | undefined;

export function sync(): Promise<void> {
  if (running) { again = true; return running; }
  clearTimeout(retryTimer);
  if (!settings.token) { setState({ error: 'Sync is off. Set it up in Settings.' }); return Promise.resolve(); }
  setState({ running: true });
  running = (async () => {
    try {
      do {
        again = false;
        await uploadFiles(); // files first, so the other device never sees a PDF it can't fetch for long
        await push();
        await pull();
        await downloadFiles();
      } while (again);
      failures = 0;
      localStorage.lastSynced = Date.now();
      setState({ running: false, error: undefined, lastSynced: Date.now() });
    } catch (e) {
      failures++;
      const error = `Sync failed: ${e instanceof TypeError ? 'offline or server unreachable' : (e as Error).message}`;
      setState({ running: false, error });
      if (failures === 1 && 'Notification' in globalThis && Notification.permission === 'granted') new Notification('PDF Sync', { body: `${error}. Retrying automatically.` });
      retryTimer = setTimeout(sync, Math.min(5 * 60_000, 5_000 * 2 ** (failures - 1)));
    } finally {
      running = undefined;
    }
  })();
  return running;
}

if (typeof addEventListener === 'function') {
  addEventListener('online', () => sync());
}
