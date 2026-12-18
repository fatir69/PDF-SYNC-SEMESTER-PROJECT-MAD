import * as pdfjs from 'pdfjs-dist';
import workerUrl from 'pdfjs-dist/build/pdf.worker.min.mjs?url';
import { db, save } from './db.ts';

pdfjs.GlobalWorkerOptions.workerSrc = workerUrl;
export { pdfjs };

export async function sha256(data: ArrayBuffer) {
  const hash = new Uint8Array(await crypto.subtle.digest('SHA-256', data));
  return Array.from(hash, (b) => b.toString(16).padStart(2, '0')).join('');
}

/** Add a PDF to this device. Same bytes = same PDF, so re-adding restores a removed one. */
export async function importPdf(file: File) {
  const data = await file.arrayBuffer();
  if (new TextDecoder().decode(data.slice(0, 5)) !== '%PDF-') throw new Error(`${file.name} is not a PDF`);
  const id = await sha256(data);
  if (!(await db.pdfs.get(id))) {
    await save('pdfs', { id, title: file.name.replace(/\.pdf$/i, ''), size: file.size, folder: '', tags: [] });
  }
  await db.files.put({ id, blob: file });
  const local = await db.local.get(id);
  await db.local.put({ id, status: 'available', uploaded: local?.uploaded ?? false, page: local?.page ?? 1 });
  return id;
}
