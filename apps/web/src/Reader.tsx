import { useEffect, useRef, useState } from 'react';
import { useLiveQuery } from 'dexie-react-hooks';
import { EventBus, PDFFindController, PDFLinkService, PDFViewer, RenderingStates } from 'pdfjs-dist/web/pdf_viewer.mjs';
import 'pdfjs-dist/web/pdf_viewer.css';
import { HIGHLIGHT_COLORS, type HighlightColor } from '@pdf-sync/protocol';
import { db, deviceId, save, type Highlight } from './db.ts';
import { sync } from './sync.ts';
import { pdfjs } from './pdf.ts';
import { drawHighlights, highlightAt, readSelection } from './highlights.ts';
import { Icon } from './icons.tsx';

/** Saved on every page change, so a crash or dead battery loses nothing. */
async function savePage(id: string, page: number) {
  await db.local.update(id, { page });
  await save('positions', { id, page, deviceName: localStorage.deviceName || 'laptop' });
}

type Draft = NonNullable<ReturnType<typeof readSelection>>;

export function Reader({ id, title, onClose, toolbarEnd }: { id: string; title: string; onClose: () => void; toolbarEnd?: React.ReactNode }) {
  const containerRef = useRef<HTMLDivElement>(null);
  const viewerRef = useRef<PDFViewer>(undefined);
  const [page, setPage] = useState(1);
  const [pages, setPages] = useState(0);
  const [error, setError] = useState('');
  const [query, setQuery] = useState('');
  const [matches, setMatches] = useState<{ current: number; total: number }>();
  const [draft, setDraft] = useState<Draft>();
  const [editing, setEditing] = useState<Highlight>();
  const [resume, setResume] = useState<{ page: number; deviceName: string }>();
  const [findOpen, setFindOpen] = useState(false); // narrow screens only; wide screens always show find
  useEffect(() => { if (findOpen) document.getElementById('find')?.focus(); }, [findOpen]);

  // Opening a PDF pulls first, then offers the other device's page if it is the newest position.
  useEffect(() => {
    let active = true;
    sync().then(async () => {
      const [pos, local] = await Promise.all([db.positions.get(id), db.local.get(id)]);
      if (active && pos && pos.deviceId !== deviceId && pos.page !== local?.page) setResume({ page: pos.page, deviceName: pos.deviceName });
    });
    return () => { active = false; };
  }, [id]);

  const highlights = useLiveQuery(() => db.highlights.where('pdfId').equals(id).filter((h) => !h.deleted).toArray(), [id]);
  const highlightsRef = useRef<Highlight[]>([]);

  const redraw = () => {
    const v = viewerRef.current;
    for (let i = 0; v && i < v.pagesCount; i++) {
      const view = v.getPageView(i);
      if (view?.renderingState === RenderingStates.FINISHED) drawHighlights(view, highlightsRef.current.filter((h) => h.page === i + 1));
    }
  };

  useEffect(() => {
    highlightsRef.current = highlights ?? [];
    redraw();
  }, [highlights]);

  useEffect(() => {
    const eventBus = new EventBus();
    const linkService = new PDFLinkService({ eventBus });
    const findController = new PDFFindController({ eventBus, linkService });
    const v = new PDFViewer({ container: containerRef.current!, eventBus, linkService, findController });
    linkService.setViewer(v);
    viewerRef.current = v;
    let restored = false;

    eventBus.on('pagesinit', async () => {
      v.currentScaleValue = 'page-width';
      v.currentPageNumber = (await db.local.get(id))?.page ?? 1;
      setPages(v.pagesCount);
      setPage(v.currentPageNumber);
      restored = true; // pdf.js reports page 1 while loading; don't save that over the real position
    });
    eventBus.on('pagechanging', ({ pageNumber }: { pageNumber: number }) => {
      setPage(pageNumber);
      if (restored) savePage(id, pageNumber);
    });
    eventBus.on('pagerendered', ({ pageNumber }: { pageNumber: number }) =>
      drawHighlights(v.getPageView(pageNumber - 1), highlightsRef.current.filter((h) => h.page === pageNumber)));
    eventBus.on('updatefindmatchescount', ({ matchesCount }: { matchesCount: { current: number; total: number } }) => setMatches(matchesCount));

    let task: ReturnType<typeof pdfjs.getDocument> | undefined;
    let closed = false;
    (async () => {
      const file = await db.files.get(id);
      if (!file) return setError('This PDF is not downloaded on this device yet.');
      const data = new Uint8Array(await file.blob.arrayBuffer());
      if (closed) return;
      task = pdfjs.getDocument({ data });
      const doc = await task.promise;
      v.setDocument(doc);
      linkService.setDocument(doc);
    })().catch((e) => closed || setError(String(e)));

    return () => {
      closed = true;
      task?.destroy();
    };
  }, [id]);

  const find = (again: boolean, previous = false) =>
    viewerRef.current?.eventBus.dispatch('find', { source: null, type: again ? 'again' : '', query, caseSensitive: false, entireWord: false, highlightAll: true, findPrevious: previous, matchDiacritics: false });
  const zoom = (factor: number) => {
    const v = viewerRef.current;
    if (v) v.currentScale = Math.min(4, Math.max(0.25, v.currentScale * factor));
  };

  function onPointerUp(e: React.PointerEvent) {
    const v = viewerRef.current;
    if (!v) return;
    const selected = readSelection(v);
    if (selected) return setDraft(selected);
    setDraft(undefined);
    const hit = highlightAt(v, highlightsRef.current, e.nativeEvent);
    if (hit) setEditing(hit);
  }

  async function addHighlight(color: HighlightColor) {
    if (!draft) return;
    const h = { id: crypto.randomUUID(), pdfId: id, page: draft.page, rects: draft.rects, text: draft.text, color, note: '', deleted: false };
    await save('highlights', h);
    getSelection()?.removeAllRanges();
    setDraft(undefined);
  }

  return (
    <div className={findOpen ? 'reader find-open' : 'reader'} onKeyDown={(e) => e.key === 'Escape' && (setDraft(undefined), setEditing(undefined))}>
      <header className="toolbar">
        <button className="icon" onClick={onClose} aria-label="Back to library"><Icon name="back" /></button>
        <h1 className="title" title={title}>{title}</h1>
        <button className="icon find-toggle" onClick={() => setFindOpen((o) => !o)} aria-label="Open find bar" aria-expanded={findOpen}><Icon name="search" /></button>
        <form className="find" role="search" onSubmit={(e) => { e.preventDefault(); find(true); }}>
          <label className="sr-only" htmlFor="find">Find in PDF</label>
          <input id="find" type="search" placeholder="Find in PDF" value={query} onChange={(e) => { setQuery(e.target.value); setMatches(undefined); }}
            onKeyDown={(e) => { if (e.key === 'Enter' && e.shiftKey) { e.preventDefault(); find(true, true); } }} />
          {matches && query && <span className="muted">{matches.total ? `${matches.current}/${matches.total}` : 'No matches'}</span>}
          <button type="button" className="icon" onClick={() => find(true, true)} aria-label="Previous match"><Icon name="up" /></button>
          <button type="submit" className="icon" aria-label="Next match"><Icon name="down" /></button>
        </form>
        <span className="muted page-count">{pages ? `${page} / ${pages}` : ''}</span>
        <button className="icon" onClick={() => zoom(1 / 1.2)} aria-label="Zoom out"><Icon name="minus" /></button>
        <button className="icon" onClick={() => zoom(1.2)} aria-label="Zoom in"><Icon name="plus" /></button>
        {toolbarEnd}
      </header>
      {error && <p className="notice error" role="alert">{error}</p>}
      {resume && (
        <div className="resume" role="alertdialog" aria-label="Continue reading">
          <span>Continue from page {resume.page} on your {resume.deviceName || 'other device'}?</span>
          <button className="primary" onClick={async () => {
            await db.local.update(id, { page: resume.page }); // the loader restores this page if the PDF is still opening
            if (viewerRef.current?.pagesCount) viewerRef.current.currentPageNumber = resume.page;
            setResume(undefined);
          }}>Continue</button>
          <button onClick={() => { savePage(id, page); setResume(undefined); }}>Stay here</button>
        </div>
      )}
      <div ref={containerRef} className="viewer-container" onPointerUp={onPointerUp}>
        <div className="pdfViewer" />
      </div>

      {draft && (
        <div className="hl-menu" role="toolbar" aria-label="Highlight color" style={{ left: Math.min(draft.anchor.x, innerWidth - 260), top: Math.min(draft.anchor.y + 8, innerHeight - 60) }}>
          {HIGHLIGHT_COLORS.map((c) => (
            <button key={c} className={`swatch hl-${c}`} onClick={() => addHighlight(c)} aria-label={`Highlight ${c}`} title={c} />
          ))}
        </div>
      )}

      {editing && <NoteEditor key={editing.id} highlight={editing} onClose={() => setEditing(undefined)} />}
    </div>
  );
}

function NoteEditor({ highlight, onClose }: { highlight: Highlight; onClose: () => void }) {
  const [note, setNote] = useState(highlight.note);
  const [color, setColor] = useState(highlight.color);
  const saved = useRef(highlight.note);
  const update = (changes: Partial<Highlight>) => save('highlights', { ...highlight, note, color, ...changes });
  const commitNote = () => { if (note !== saved.current) { saved.current = note; update({}); } };

  return (
    <aside className="note-editor" aria-label="Highlight">
      <div className="note-head">
        <h2>Highlight · page {highlight.page}</h2>
        <button className="icon" onClick={() => { commitNote(); onClose(); }} aria-label="Close"><Icon name="x" /></button>
      </div>
      <blockquote className={`quote hl-border-${color}`}>{highlight.text}</blockquote>
      <div className="swatches" role="group" aria-label="Color">
        {HIGHLIGHT_COLORS.map((c) => (
          <button key={c} className={`swatch hl-${c}`} aria-pressed={c === color} aria-label={c} title={c} onClick={() => { setColor(c); update({ color: c }); }} />
        ))}
      </div>
      <label htmlFor="note">Note</label>
      <textarea id="note" rows={5} value={note} onChange={(e) => setNote(e.target.value)} onBlur={commitNote} placeholder="Optional note" />
      <div className="note-actions">
        <button className="danger" onClick={() => { update({ deleted: true }); onClose(); }}><Icon name="trash" /> Delete</button>
        <button className="primary" onClick={() => { commitNote(); onClose(); }}>Done</button>
      </div>
    </aside>
  );
}
