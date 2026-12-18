// @vitest-environment node
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { expect, test } from 'vitest';
import * as pdfjs from 'pdfjs-dist';
import type { PDFPageView } from 'pdfjs-dist/web/pdf_viewer.mjs';
import { toPdf } from './highlights.ts';

pdfjs.GlobalWorkerOptions.workerSrc = createRequire(import.meta.url).resolve('pdfjs-dist/build/pdf.worker.min.mjs');
const doc = await pdfjs.getDocument({ data: new Uint8Array(await readFile('../../packages/protocol/fixtures/book.pdf')) }).promise;
const page = await doc.getPage(1); // US Letter, 612 x 792 pt
const view = (scale: number, rotation: number) => ({ viewport: page.getViewport({ scale, rotation }) }) as unknown as PDFPageView;

test('screen pixels become PDF points with y pointing up', () => {
  // at 100% an inch-margin line 56 px from the top sits 736 pt above the page bottom
  expect(toPdf(view(1, 0), 72, 56, 338, 76)).toEqual([72, 716, 338, 736]);
});

test('PDF points map back to the same pixels at any zoom and rotation, as drawHighlights does', () => {
  for (const [scale, rotation] of [[1.5, 0], [2, 90], [0.75, 180], [1, 270]]) {
    const v = view(scale, rotation);
    const [x1, y1, x2, y2] = toPdf(v, 100, 150, 220, 180);
    const [ax, ay] = v.viewport.convertToViewportPoint(x1, y1);
    const [bx, by] = v.viewport.convertToViewportPoint(x2, y2);
    const px = [Math.min(ax, bx), Math.min(ay, by), Math.max(ax, bx), Math.max(ay, by)];
    px.forEach((n, i) => expect(n, `scale ${scale} rotation ${rotation}`).toBeCloseTo([100, 150, 220, 180][i], 1));
  }
});
