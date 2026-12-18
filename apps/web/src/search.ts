import { db } from './db.ts';

export interface Hit { pdfId: string; title: string; page: number; kind: 'title' | 'text' | 'highlight' | 'note'; snippet: string; color?: string }

const snippet = (text: string, at: number, len: number) =>
  `${at > 40 ? '…' : ''}${text.slice(Math.max(0, at - 40), at + len + 60).trim()}${at + len + 60 < text.length ? '…' : ''}`;

/** Search titles, PDF text, highlights and notes. PDFs removed from this device are left out. */
export async function search(query: string, limit = 50): Promise<Hit[]> {
  const q = query.trim().toLowerCase();
  if (!q) return [];
  const visible = new Set((await db.local.where('status').notEqual('removed-here').toArray()).map((l) => l.id));
  const pdfs = new Map((await db.pdfs.toArray()).filter((p) => visible.has(p.id)).map((p) => [p.id, p]));
  const hits: Hit[] = [];
  const add = (h: Hit) => hits.length < limit && hits.push(h);

  for (const p of pdfs.values()) if (p.title.toLowerCase().includes(q)) add({ pdfId: p.id, title: p.title, page: 1, kind: 'title', snippet: p.title });

  for (const h of await db.highlights.filter((h) => !h.deleted && pdfs.has(h.pdfId)).toArray()) {
    const title = pdfs.get(h.pdfId)!.title;
    const inText = h.text.toLowerCase().indexOf(q);
    const inNote = h.note.toLowerCase().indexOf(q);
    if (inNote >= 0) add({ pdfId: h.pdfId, title, page: h.page, kind: 'note', snippet: snippet(h.note, inNote, q.length), color: h.color });
    else if (inText >= 0) add({ pdfId: h.pdfId, title, page: h.page, kind: 'highlight', snippet: snippet(h.text, inText, q.length), color: h.color });
  }

  // shortcut: linear scan over every page; fine for ~50 PDFs, switch to an index (e.g. MiniSearch) if it gets slow
  for (const t of await db.texts.toArray()) {
    const pdf = pdfs.get(t.id);
    if (!pdf) continue;
    t.pages.forEach((text, i) => {
      const at = text.toLowerCase().indexOf(q);
      if (at >= 0) add({ pdfId: t.id, title: pdf.title, page: i + 1, kind: 'text', snippet: snippet(text, at, q.length) });
    });
  }
  return hits;
}
