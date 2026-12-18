import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_sync/search.dart';
import 'package:pdf_sync/store.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('finds titles, page text, highlights and notes; skips PDFs removed here', () async {
    await pdfrxInitialize();
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('pdf_sync_search');
    addTearDown(() => dir.delete(recursive: true));
    final store = await Store.open('${dir.path}/db', '${dir.path}/pdfs', factory: databaseFactoryFfiNoIsolate);

    final id = await store.importPdf(await File('../../packages/protocol/fixtures/book.pdf').readAsBytes(), 'Physics Book.pdf');
    await indexMissing(store);
    expect(await store.texts(id), hasLength(6));

    await store.save('highlight', 'h1', {'pdfId': id, 'page': 2, 'rects': [], 'text': 'the quick brown fox', 'color': 'blue', 'note': 'Remember for the EXAM', 'deleted': false});
    await store.save('highlight', 'h2', {'pdfId': id, 'page': 3, 'rects': [], 'text': 'lazy dog', 'color': 'pink', 'note': '', 'deleted': true});

    final text = await search(store, 'UNIQUE-word-4');
    expect(text.single, (pdfId: id, title: 'Physics Book', page: 4, kind: 'text', snippet: 'Book page 4: the quick brown fox unique-word-4 jumps over the lazy dog', color: null));

    expect((await search(store, 'physics')).single.kind, 'title');
    final note = (await search(store, 'exam')).single;
    expect((note.kind, note.page, note.color), ('note', 2, 'blue'));
    expect((await search(store, 'lazy dog')).where((h) => h.kind == 'highlight'), isEmpty); // deleted highlight
    expect(await search(store, 'lazy dog', limit: 3), hasLength(3));
    expect(await search(store, '   '), isEmpty);

    await store.removeHere(id);
    expect(await search(store, 'physics'), isEmpty);
  });
}
