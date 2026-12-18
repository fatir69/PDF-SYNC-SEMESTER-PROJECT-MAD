import { useEffect, useRef } from 'react';
import { save, type Pdf } from './db.ts';

/** Rename a PDF and set its folder and tags; synced like any other edit. */
export function EditPdf({ pdf, folders, onClose }: { pdf?: Pdf; folders: string[]; onClose: () => void }) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => { if (pdf) ref.current?.showModal(); else ref.current?.close(); }, [pdf]);

  function onSubmit(e: React.FormEvent<HTMLFormElement>) {
    if (!pdf) return;
    const f = new FormData(e.currentTarget);
    const tags = [...new Set(String(f.get('tags')).split(',').map((t) => t.trim()).filter(Boolean))];
    save('pdfs', { ...pdf, title: String(f.get('title')).trim() || pdf.title, folder: String(f.get('folder')).trim(), tags });
  }

  return (
    <dialog ref={ref} className="settings" onClose={onClose} aria-labelledby="edit-title">
      {pdf && (
        <form method="dialog" onSubmit={onSubmit} key={pdf.id}>
          <h2 id="edit-title">Edit PDF</h2>
          <label htmlFor="title">Title</label>
          <input id="title" name="title" type="text" defaultValue={pdf.title} required />
          <label htmlFor="folder">Folder</label>
          <input id="folder" name="folder" type="text" list="folder-options" defaultValue={pdf.folder} placeholder="None" />
          <datalist id="folder-options">{folders.map((f) => <option key={f} value={f} />)}</datalist>
          <label htmlFor="tags">Tags</label>
          <input id="tags" name="tags" type="text" defaultValue={pdf.tags.join(', ')} placeholder="Separate with commas" aria-describedby="tags-help" />
          <span id="tags-help" className="muted">For example: physics, exam, to-read</span>
          <div className="dialog-actions">
            <button type="button" onClick={onClose}>Cancel</button>
            <button type="submit" className="primary">Save</button>
          </div>
        </form>
      )}
    </dialog>
  );
}
