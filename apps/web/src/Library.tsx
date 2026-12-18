import { useLiveQuery } from 'dexie-react-hooks';
import { useState } from 'react';
import { db, type Local, type Pdf } from './db.ts';
import { importPdf } from './pdf.ts';
import { download, sync, tooBigForNetwork } from './sync.ts';
import { Icon } from './icons.tsx';

const size = (bytes: number) => (bytes < 1024 * 1024 ? `${Math.ceil(bytes / 1024)} KB` : `${(bytes / 1024 / 1024).toFixed(1)} MB`);

/** Removes the file from this device only; the server and the other device keep it, highlights are kept. */
async function removeHere(pdf: Pdf, local: Local) {
  const warning = local.uploaded
    ? `Remove “${pdf.title}” from this device? It stays on your other device and can be restored from Hidden.`
    : `“${pdf.title}” has not reached the server yet. Removing it now deletes the only copy. Remove anyway?`;
  if (!confirm(warning)) return;
  await db.transaction('rw', db.files, db.local, async () => {
    await db.files.delete(pdf.id);
    await db.local.update(pdf.id, { status: 'removed-here' });
  });
}

async function restore(id: string) {
  await db.local.update(id, { status: 'not-downloaded' });
  await sync();
}

export function Library({ onOpen, toolbarEnd }: { onOpen: (id: string) => void; toolbarEnd?: React.ReactNode }) {
  const pdfs = useLiveQuery(() => db.pdfs.toArray(), []);
  const local = useLiveQuery(async () => new Map((await db.local.toArray()).map((l) => [l.id, l])), []);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState('');

  async function onFiles(files: File[]) {
    setError('');
    for (const file of files) await importPdf(file).catch((e) => setError(e.message));
  }

  async function fetchNow(id: string) {
    setBusy(id);
    try {
      if (!(await download(id))) setError('The other device has not uploaded this PDF yet. Try again once it is online.');
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy('');
    }
  }

  const sorted = (pdfs ?? []).filter((p) => local?.has(p.id)).sort((a, b) => a.title.localeCompare(b.title));
  const shown = sorted.filter((p) => local?.get(p.id)?.status !== 'removed-here');
  const hidden = sorted.filter((p) => local?.get(p.id)?.status === 'removed-here');

  return (
    <div className="library">
      <header className="toolbar">
        <h1 className="title">Library</h1>
        <label className="button primary">
          <Icon name="plus" /> Add PDF
          <input type="file" accept="application/pdf" multiple hidden onChange={(e) => { onFiles([...(e.target.files ?? [])]); e.target.value = ''; }} />
        </label>
        {toolbarEnd}
      </header>
      {error && <p className="notice error" role="alert">{error}</p>}
      <main className="list">
        {pdfs && shown.length === 0 && <p className="muted empty">No PDFs yet. Use “Add PDF” to import one.</p>}
        <ul>
          {shown.map((p) => {
            const l = local!.get(p.id)!;
            const available = l.status === 'available';
            return (
              <li key={p.id} className="row-wrap">
                <button className="row" onClick={() => onOpen(p.id)} disabled={!available}>
                  <span className="row-title">{p.title}</span>
                  <span className="muted">
                    {available ? `Page ${l.page}` : tooBigForNetwork(p.size) ? 'Waiting for Wi-Fi' : 'Not downloaded yet'} · {size(p.size)}
                  </span>
                </button>
                {available ? (
                  <button className="icon" onClick={() => removeHere(p, l)} aria-label={`Remove ${p.title} from this device`}><Icon name="trash" /></button>
                ) : (
                  <button onClick={() => fetchNow(p.id)} disabled={busy === p.id}>{busy === p.id ? 'Downloading…' : 'Download'}</button>
                )}
              </li>
            );
          })}
        </ul>

        {hidden.length > 0 && (
          <details className="hidden-list">
            <summary>Removed from this device ({hidden.length})</summary>
            <p className="muted">These stay on your other device. Their highlights and notes are kept and come back on restore.</p>
            <ul>
              {hidden.map((p) => (
                <li key={p.id} className="row-wrap">
                  <span className="row-title">{p.title}</span>
                  <button onClick={() => restore(p.id)}>Restore</button>
                </li>
              ))}
            </ul>
          </details>
        )}
      </main>
    </div>
  );
}
