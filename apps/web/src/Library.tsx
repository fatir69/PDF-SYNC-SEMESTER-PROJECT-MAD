import { useLiveQuery } from 'dexie-react-hooks';
import { useState } from 'react';
import { db } from './db.ts';
import { importPdf } from './pdf.ts';
import { Icon } from './icons.tsx';

const size = (bytes: number) => (bytes < 1024 * 1024 ? `${Math.ceil(bytes / 1024)} KB` : `${(bytes / 1024 / 1024).toFixed(1)} MB`);

export function Library({ onOpen, toolbarEnd }: { onOpen: (id: string) => void; toolbarEnd?: React.ReactNode }) {
  const pdfs = useLiveQuery(() => db.pdfs.toArray(), []);
  const local = useLiveQuery(async () => new Map((await db.local.toArray()).map((l) => [l.id, l])), []);
  const [error, setError] = useState('');

  async function onFiles(files: File[]) {
    setError('');
    for (const file of files) await importPdf(file).catch((e) => setError(e.message));
  }

  const rows = (pdfs ?? []).filter((p) => local?.get(p.id)?.status !== 'removed-here').sort((a, b) => a.title.localeCompare(b.title));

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
      {error && <p className="notice" role="alert">{error}</p>}
      <main className="list">
        {pdfs && rows.length === 0 && <p className="muted empty">No PDFs yet. Use “Add PDF” to import one.</p>}
        <ul>
          {rows.map((p) => {
            const l = local?.get(p.id);
            return (
              <li key={p.id}>
                <button className="row" onClick={() => onOpen(p.id)}>
                  <span className="row-title">{p.title}</span>
                  <span className="muted">
                    {l?.status === 'available' ? `Page ${l.page}` : 'Not downloaded'} · {size(p.size)}
                  </span>
                </button>
              </li>
            );
          })}
        </ul>
      </main>
    </div>
  );
}
