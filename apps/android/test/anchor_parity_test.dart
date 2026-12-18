import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_sync/geometry.dart';
import 'package:pdfrx/pdfrx.dart';

void main() {
  test('PDFium highlight rects land where pdf.js put them on the web', () async {
    await pdfrxInitialize();
    final doc = await PdfDocument.openFile('../../packages/protocol/fixtures/book.pdf');
    addTearDown(doc.dispose);
    final text = await doc.pages[0].loadStructuredText();
    const line = 'Book page 1: the quick brown fox';
    final start = text.fullText.indexOf(line);
    expect(start, isNonNegative);
    final rects = lineRects([
      for (final c in text.charRects.sublist(start, start + line.length)) (left: c.left, top: c.top, right: c.right, bottom: c.bottom)
    ]);
    // Selecting the same line in the web app (pdf.js text layer) stored this rect.
    const web = [71.97, 716.01, 338.11, 736.24];
    expect(rects, hasLength(1));
    // pdf.js boxes use the font's ascent/descent, PDFium's hug the glyphs: a few points apart, never more.
    for (var i = 0; i < 4; i++) {
      expect(rects.single[i], closeTo(web[i], 5), reason: 'coordinate $i of ${rects.single} vs $web');
    }
  });
}
