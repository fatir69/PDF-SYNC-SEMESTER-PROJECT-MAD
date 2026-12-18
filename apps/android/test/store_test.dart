import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_sync/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Store> openStore() async {
  sqfliteFfiInit();
  final dir = await Directory.systemTemp.createTemp('pdf_sync_test');
  addTearDown(() => dir.delete(recursive: true));
  return Store.open('${dir.path}/t.db', '${dir.path}/pdfs', factory: databaseFactoryFfiNoIsolate);
}

final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4 tiny test pdf'));

void main() {
  test('records round-trip the shared protocol fixtures unchanged', () {
    final fixtures = jsonDecode(File('../../packages/protocol/fixtures/records.json').readAsStringSync()) as List;
    for (final f in fixtures) {
      expect(Rec.fromJson(f as Map<String, dynamic>).toJson(), f);
    }
    final hl = Rec.fromJson(fixtures[2] as Map<String, dynamic>);
    expect(hl.rects, [[72.0, 700.0, 300.0, 712.0]]);
    expect(hl.color, 'yellow');
  });

  test('uuid is a random v4 UUID like crypto.randomUUID()', () {
    expect(uuid(), matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    expect(uuid(), isNot(uuid()));
  });

  test('import: hash identity, rejects non-PDFs, re-import restores a removed PDF', () async {
    final s = await openStore();
    expect(s.deviceId, hasLength(32));
    final id = await s.importPdf(pdfBytes, 'Tiny.PDF');
    expect(id, sha256Hex(pdfBytes));
    expect(s.get('pdf', id)!.title, 'Tiny');
    expect(await File(s.filePath(id)).readAsBytes(), pdfBytes);
    expect((await s.outbox()).single, (kind: 'pdf', id: id));
    await expectLater(s.importPdf(Uint8List.fromList(utf8.encode('hello')), 'x.pdf'), throwsFormatException);

    await s.removeHere(id);
    expect(s.local(id)!.status, Status.removedHere);
    expect(File(s.filePath(id)).existsSync(), isFalse);
    await s.importPdf(pdfBytes, 'renamed copy.pdf');
    expect(s.local(id)!.status, Status.available);
    expect(s.get('pdf', id)!.title, 'Tiny'); // same content = same PDF
  });

  test('applyRemote keeps the newest version; a new remote PDF starts as not downloaded', () async {
    final s = await openStore();
    await s.save('position', 'p1', {'page': 3, 'deviceName': 'phone'});
    final mine = s.get('position', 'p1')!;
    expect(await s.applyRemote(Rec('position', 'p1', mine.updatedAt - 1, 'laptop', {'page': 9})), isFalse);
    expect(s.get('position', 'p1')!.page, 3);
    expect(await s.applyRemote(Rec('position', 'p1', mine.updatedAt + 1, 'laptop', {'page': 9})), isTrue);
    expect(s.get('position', 'p1')!.page, 9);

    await s.applyRemote(Rec('pdf', 'abc', 1, 'laptop', {'title': 'From laptop', 'size': 10, 'folder': '', 'tags': []}));
    expect(s.local('abc')!.status, Status.notDownloaded);
  });

  test('clearOutbox keeps entries edited while a push was in flight', () async {
    final s = await openStore();
    await s.save('highlight', 'h1', {'note': 'a'});
    final pushed = [s.get('highlight', 'h1')!];
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await s.save('highlight', 'h1', {'note': 'b'}); // edited during the push
    await s.clearOutbox(pushed);
    expect(await s.outbox(), hasLength(1));
    await s.clearOutbox([s.get('highlight', 'h1')!]);
    expect(await s.outbox(), isEmpty);
  });
}
