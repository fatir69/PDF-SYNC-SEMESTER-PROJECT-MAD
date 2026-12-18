import type { PDFPageView, PDFViewer } from 'pdfjs-dist/web/pdf_viewer.mjs';
import type { Highlight } from './db.ts';

type Rect = [number, number, number, number];

export const toPdf = (view: PDFPageView, x1: number, y1: number, x2: number, y2: number): Rect => {
  const [ax, ay] = view.viewport.convertToPdfPoint(x1, y1);
  const [bx, by] = view.viewport.convertToPdfPoint(x2, y2);
  return [Math.min(ax, bx), Math.min(ay, by), Math.max(ax, bx), Math.max(ay, by)].map((n) => Math.round(n * 100) / 100) as Rect;
};

/** The current text selection as rectangles in PDF points, which every renderer can map back. */
export function readSelection(viewer: PDFViewer) {
  const sel = getSelection();
  if (!sel || sel.isCollapsed || !sel.rangeCount) return;
  const range = sel.getRangeAt(0);
  const pageDiv = range.startContainer.parentElement?.closest<HTMLElement>('.pdfViewer .page');
  const box = pageDiv?.querySelector('.canvasWrapper')?.getBoundingClientRect();
  if (!pageDiv || !box) return;
  const page = Number(pageDiv.dataset.pageNumber);
  const view = viewer.getPageView(page - 1);
  // shortcut: a selection that spans pages keeps only its first page; split per page if that becomes annoying
  const clientRects = [...range.getClientRects()].filter(
    (r) => r.width > 1 && r.height > 1 && r.height < box.height / 4 && r.top >= box.top - 1 && r.bottom <= box.bottom + 1,
  );
  if (!clientRects.length) return;
  const rects = clientRects.map((r) => toPdf(view, r.left - box.left, r.top - box.top, r.right - box.left, r.bottom - box.top));
  const last = clientRects.at(-1)!;
  return { page, rects, text: sel.toString().trim(), anchor: { x: last.right, y: last.bottom } };
}

/** The highlight under a click, if any. */
export function highlightAt(viewer: PDFViewer, list: Highlight[], e: MouseEvent) {
  const pageDiv = (e.target as HTMLElement).closest<HTMLElement>('.pdfViewer .page');
  const box = pageDiv?.querySelector('.canvasWrapper')?.getBoundingClientRect();
  if (!pageDiv || !box) return;
  const page = Number(pageDiv.dataset.pageNumber);
  const [x, y] = viewer.getPageView(page - 1).viewport.convertToPdfPoint(e.clientX - box.left, e.clientY - box.top);
  return list.find((h) => h.page === page && h.rects.some(([x1, y1, x2, y2]) => x >= x1 && x <= x2 && y >= y1 && y <= y2));
}

/** Draw one page's highlights in an overlay that ignores the pointer, so text stays selectable. */
export function drawHighlights(view: PDFPageView, list: Highlight[]) {
  const wrapper = view.div.querySelector<HTMLElement>('.canvasWrapper');
  if (!wrapper) return;
  let layer = view.div.querySelector<HTMLElement>('.hl-layer');
  if (!layer) {
    layer = document.createElement('div');
    layer.className = 'hl-layer';
    view.div.append(layer);
  }
  Object.assign(layer.style, { left: `${wrapper.offsetLeft}px`, top: `${wrapper.offsetTop}px`, width: `${wrapper.offsetWidth}px`, height: `${wrapper.offsetHeight}px` });
  layer.replaceChildren(
    ...list.flatMap((h) =>
      h.rects.map(([x1, y1, x2, y2]) => {
        const [ax, ay] = view.viewport.convertToViewportPoint(x1, y1);
        const [bx, by] = view.viewport.convertToViewportPoint(x2, y2);
        const el = document.createElement('div');
        el.className = `hl hl-${h.color}`;
        el.style.cssText = `left:${Math.min(ax, bx)}px;top:${Math.min(ay, by)}px;width:${Math.abs(bx - ax)}px;height:${Math.abs(by - ay)}px`;
        return el;
      }),
    ),
  );
}
