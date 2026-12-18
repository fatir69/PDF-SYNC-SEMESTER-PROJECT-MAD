import { useEffect, useRef, useState } from 'react';
import { EventBus, PDFFindController, PDFLinkService, PDFViewer } from 'pdfjs-dist/web/pdf_viewer.mjs';
import 'pdfjs-dist/web/pdf_viewer.css';
import { db, save } from './db.ts';
import { pdfjs } from './pdf.ts';
import { Icon } from './icons.tsx';

/** Saved on every page change, so a crash or dead battery loses nothing. */
async function savePage(id: string, page: number) {
  await db.local.update(id, { page });
  await save('positions', { id, page, deviceName: localStorage.deviceName || 'laptop' });
}

export function Reader({ id, title, onClose, toolbarEnd }: { id: string; title: string; onClose: () => void; toolbarEnd?: React.ReactNode }) {
  const containerRef = useRef<HTMLDivElement>(null);
  const viewerRef = useRef<PDFViewer>(undefined);
  const [page, setPage] = useState(1);
  const [pages, setPages] = useState(0);
  const [error, setError] = useState('');
  const [query, setQuery] = useState('');
  const [matches, setMatches] = useState<{ current: number; total: number }>();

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

  return (
    <div className="reader">
      <header className="toolbar">
        <button className="icon" onClick={onClose} aria-label="Back to library"><Icon name="back" /></button>
        <h1 className="title" title={title}>{title}</h1>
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
      {error && <p className="notice" role="alert">{error}</p>}
      <div ref={containerRef} className="viewer-container">
        <div className="pdfViewer" />
      </div>
    </div>
  );
}
