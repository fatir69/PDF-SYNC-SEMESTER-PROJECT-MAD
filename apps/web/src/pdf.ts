import * as pdfjs from 'pdfjs-dist';
import workerUrl from 'pdfjs-dist/build/pdf.worker.min.mjs?url';
import { db, save, sha256 } from './db.ts';
import { sync } from './sync.ts';

pdfjs.GlobalWorkerOptions.workerSrc = workerUrl;
export { pdfjs };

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
  sync(); // new PDFs go to the other device right away
  return id;
}
