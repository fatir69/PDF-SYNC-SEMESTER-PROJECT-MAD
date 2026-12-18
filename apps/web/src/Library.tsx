import { useLiveQuery } from 'dexie-react-hooks';
import { useEffect, useState } from 'react';
import { db, type Local, type Pdf } from './db.ts';
import { importPdf, indexText } from './pdf.ts';
import { search } from './search.ts';
import { download, sync, tooBigForNetwork } from './sync.ts';
import { EditPdf } from './EditPdf.tsx';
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

let indexing = false;
/** Build the search index in the background, one PDF at a time. */
async function indexMissing() {
  if (indexing) return;
  indexing = true;
  try {
    const done = new Set(await db.texts.toCollection().primaryKeys());
    for (const l of await db.local.where('status').equals('available').toArray()) if (!done.has(l.id)) await indexText(l.id).catch(() => {});
  } finally {
    indexing = false;
  }
}

export function Library({ onOpen, toolbarEnd }: { onOpen: (id: string, page?: number) => void; toolbarEnd?: React.ReactNode }) {
  const pdfs = useLiveQuery(() => db.pdfs.toArray(), []);
  const local = useLiveQuery(async () => new Map((await db.local.toArray()).map((l) => [l.id, l])), []);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState('');
  const [adding, setAdding] = useState(false);
  const [query, setQuery] = useState('');
  const [folder, setFolder] = useState('');
  const [tag, setTag] = useState('');
  const [editing, setEditing] = useState<Pdf>();
  // re-runs when the query or any data changes
  const hits = useLiveQuery(() => search(query), [query]);

  useEffect(() => { indexMissing(); }, [local]);

  async function onFiles(files: File[]) {
    setError('');
    setAdding(true);
    for (const file of files) await importPdf(file).catch((e) => setError(e.message));
    setAdding(false);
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
  const onDevice = sorted.filter((p) => local?.get(p.id)?.status !== 'removed-here');
  const hidden = sorted.filter((p) => local?.get(p.id)?.status === 'removed-here');
  const folders = [...new Set(onDevice.map((p) => p.folder).filter(Boolean))].sort();
  const tags = [...new Set(onDevice.flatMap((p) => p.tags))].sort();
  const shown = onDevice.filter((p) => (!folder || p.folder === folder) && (!tag || p.tags.includes(tag)));

  return (
    <div className="library">
      <header className="toolbar">
        <h1 className="title">Library</h1>
        <label className="button primary" aria-busy={adding}>
          <Icon name="plus" /> {adding ? 'Adding…' : 'Add PDF'}
          {/* visually hidden, not `hidden`, so keyboard users can still reach it */}
          <input className="sr-only" type="file" accept="application/pdf" multiple disabled={adding} onChange={(e) => { onFiles([...(e.target.files ?? [])]); e.target.value = ''; }} />
        </label>
        {toolbarEnd}
      </header>
      {error && <p className="notice error" role="alert">{error}</p>}
      <main className="list">
        <div className="filters" role="search">
          <label className="sr-only" htmlFor="library-search">Search PDFs, highlights and notes</label>
          <input id="library-search" type="search" placeholder="Search PDFs, highlights and notes" value={query} onChange={(e) => setQuery(e.target.value)} />
          {folders.length > 0 && (
            <select aria-label="Folder" value={folder} onChange={(e) => setFolder(e.target.value)}>
              <option value="">All folders</option>
              {folders.map((f) => <option key={f}>{f}</option>)}
            </select>
          )}
          {tags.length > 0 && (
            <select aria-label="Tag" value={tag} onChange={(e) => setTag(e.target.value)}>
              <option value="">All tags</option>
              {tags.map((t) => <option key={t}>{t}</option>)}
            </select>
          )}
        </div>

        {query.trim() ? (
          <section aria-label="Search results">
            <p className="muted">{hits ? `${hits.length}${hits.length === 50 ? '+' : ''} result${hits.length === 1 ? '' : 's'}` : 'Searching…'}</p>
            <ul>
              {hits?.map((h, i) => (
                <li key={i} className="row-wrap">
                  <button className="row hit" onClick={() => onOpen(h.pdfId, h.page)}>
                    <span className="hit-snippet">
                      {h.color && <span className={`dot hl-${h.color}`} aria-hidden="true" />}
                      {h.snippet}
                    </span>
                    <span className="muted">{h.title} · {h.kind === 'title' ? 'title' : `${h.kind} · p. ${h.page}`}</span>
                  </button>
                </li>
              ))}
            </ul>
          </section>
        ) : (
        <>
        {pdfs && onDevice.length === 0 && <p className="muted empty">No PDFs yet. Use “Add PDF” to import one.</p>}
        <ul>
          {shown.map((p) => {
            const l = local!.get(p.id)!;
            const available = l.status === 'available';
            return (
              <li key={p.id} className="row-wrap">
                <button className="row" onClick={() => onOpen(p.id)} disabled={!available}>
                  <span className="row-main">
                    <span className="row-title">{p.title}</span>
                    {(p.folder || p.tags.length > 0) && (
                      <span className="chips">
                        {p.folder && <span className="chip">{p.folder}</span>}
                        {p.tags.map((t) => <span key={t} className="chip tag">#{t}</span>)}
                      </span>
                    )}
                  </span>
                  <span className="muted">
                    {available ? `Page ${l.page}` : tooBigForNetwork(p.size) ? 'Waiting for Wi-Fi' : 'Not downloaded yet'} · {size(p.size)}
                  </span>
                </button>
                <button className="icon" onClick={() => setEditing(p)} aria-label={`Edit ${p.title}`}><Icon name="edit" /></button>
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
        </>
        )}
      </main>
      <EditPdf pdf={editing} folders={folders} onClose={() => setEditing(undefined)} />
    </div>
  );
}
