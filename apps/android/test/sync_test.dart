import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pdf_sync/geometry.dart';
import 'package:pdf_sync/store.dart';
import 'package:pdf_sync/sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const token = 'e2e-token-0123456789abcdef';

/// In-memory stand-in for apps/server, same routes and rules.
/// Set PDF_SYNC_SERVER (e.g. http://127.0.0.1:3000, fresh DATA_DIR, TOKEN as above) to run against the real server.
http.Client fakeServer() {
  final records = <String, Map<String, dynamic>>{};
  final pdfs = <String, Uint8List>{};
  var seq = 0;
  return MockClient((req) async {
    if (req.headers['authorization'] != 'Bearer $token') return http.Response('{"error":"unauthorized"}', 401);
    final path = req.url.path;
    if (path.startsWith('/api/pdfs/')) {
      final id = path.split('/').last;
      switch (req.method) {
        case 'PUT':
          if (sha256Hex(req.bodyBytes) != id) return http.Response('{"error":"hash mismatch"}', 400);
          pdfs[id] = req.bodyBytes;
          return http.Response('', 204);
        case 'HEAD':
          return http.Response('', pdfs.containsKey(id) ? 200 : 404);
        default:
          return pdfs.containsKey(id) ? http.Response.bytes(pdfs[id]!, 200) : http.Response('', 404);
      }
    }
    if (path != '/api/changes') return http.Response('{"error":"not found"}', 404);
    if (req.method == 'POST') {
      for (final r in (jsonDecode(req.body) as Map)['records'] as List) {
        final cur = records['${r['kind']}:${r['id']}'];
        if (!isNewer(r['updatedAt'] as int, r['deviceId'] as String, thanUpdatedAt: cur?['updatedAt'] as int?, thanDeviceId: cur?['deviceId'] as String?)) continue;
        records['${r['kind']}:${r['id']}'] = {...r as Map<String, dynamic>, 'seq': ++seq};
      }
      return http.Response('{}', 200);
    }
    final since = int.parse(req.url.queryParameters['since']!);
    final page = (records.values.where((r) => (r['seq'] as int) > since).toList()..sort((a, b) => (a['seq'] as int) - (b['seq'] as int))).take(2).toList();
    return http.Response(jsonEncode({'records': page, 'cursor': page.isEmpty ? since : page.last['seq']}), 200);
  });
}

final real = Platform.environment['PDF_SYNC_SERVER'];
final shared = real == null ? fakeServer() : http.Client(); // both devices talk to the same server

Future<Store> device(String name, {String tok = token}) async {
  sqfliteFfiInit();
  final dir = await Directory.systemTemp.createTemp('pdf_sync_$name');
  addTearDown(() => dir.delete(recursive: true));
  final s = await Store.open('${dir.path}/db', '${dir.path}/pdfs', factory: databaseFactoryFfiNoIsolate);
  await s.setMeta('serverUrl', '${real ?? 'http://test'}/');
  await s.setMeta('token', tok);
  await s.setMeta('deviceName', name);
  return s;
}

Syncer syncer(Store s, {bool cellular = false, void Function(String)? onFail}) =>
    Syncer(s, client: _NoClose(shared), onCellular: () async => cellular, onFirstFailure: onFail);

Uint8List pdf(String text, [int padTo = 0]) => Uint8List.fromList(utf8.encode('%PDF-1.4 $text'.padRight(padTo)));

void main() {
  test('a PDF, its highlight and reading position travel phone → server → laptop', () async {
    final phone = await device('phone'), laptop = await device('laptop');
    final id = await phone.importPdf(pdf('round trip ${DateTime.now().microsecondsSinceEpoch}'), 'Book.pdf');
    await phone.save('highlight', 'h-$id', {'pdfId': id, 'page': 1, 'rects': [[72.0, 700.0, 300.0, 712.0]], 'text': 'fox', 'color': 'green', 'note': 'n', 'deleted': false});
    await phone.savePage(id, 4);

    final s = syncer(phone);
    await s.sync();
    expect(s.error, isNull);
    expect(s.lastSynced, isNotNull);
    expect(await phone.outbox(), isEmpty);
    expect(phone.local(id)!.uploaded, isTrue);

    await syncer(laptop).sync();
    expect(laptop.local(id)!.status, Status.available);
    expect(await File(laptop.filePath(id)).readAsBytes(), await File(phone.filePath(id)).readAsBytes());
    expect(laptop.highlightsFor(id).single.color, 'green');
    final pos = laptop.get('position', id)!;
    expect((pos.page, pos.data['deviceName'], pos.deviceId), (4, 'phone', phone.deviceId));
  });

  test('newest edit wins on both devices', () async {
    final a = await device('a'), b = await device('b');
    final hid = 'h-${DateTime.now().microsecondsSinceEpoch}';
    await a.save('highlight', hid, {'note': 'older'});
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await b.save('highlight', hid, {'note': 'newer'});
    await syncer(b).sync();
    await syncer(a).sync(); // a's older edit is rejected by the server and replaced locally
    expect(a.get('highlight', hid)!.note, 'newer');
    await syncer(b).sync();
    expect(b.get('highlight', hid)!.note, 'newer');
  });

  test('on mobile data, PDFs over the limit wait; a manual download still works', () async {
    final phone = await device('phone'), laptop = await device('laptop');
    await laptop.setMeta('cellularLimitMB', '1');
    final id = await phone.importPdf(pdf('big ${DateTime.now().microsecondsSinceEpoch}', 1024 * 1024 + 10), 'Big.pdf');
    await syncer(phone).sync();

    final s = syncer(laptop, cellular: true);
    await s.sync();
    expect(s.error, isNull);
    expect(laptop.local(id)!.status, Status.notDownloaded);
    expect(await s.download(id), isTrue);
    expect(laptop.local(id)!.status, Status.available);
  });

  test('a PDF removed here is not downloaded again', () async {
    final phone = await device('phone'), laptop = await device('laptop');
    final id = await phone.importPdf(pdf('removed ${DateTime.now().microsecondsSinceEpoch}'), 'Gone.pdf');
    await syncer(phone).sync();
    await syncer(laptop).sync();
    await laptop.removeHere(id);
    await syncer(laptop).sync();
    expect(laptop.local(id)!.status, Status.removedHere);
    expect(File(laptop.filePath(id)).existsSync(), isFalse);
  });

  test('a wrong server address keeps PDFs and edits queued instead of dropping them', () async {
    final phone = await device('phone');
    await phone.setMeta('serverUrl', '${real ?? 'http://test'}/api'); // every request now gets 404
    final id = await phone.importPdf(pdf('wrong url ${DateTime.now().microsecondsSinceEpoch}'), 'Wrong.pdf');
    final s = syncer(phone);
    await s.sync();
    s.dispose(); // cancels the retry timer
    expect(s.error, 'Sync failed: server answered 404');
    expect(phone.local(id)!.uploaded, isFalse);
    expect(await phone.outbox(), hasLength(1));

    await phone.setMeta('serverUrl', real ?? 'http://test');
    await syncer(phone).sync();
    expect(phone.local(id)!.uploaded, isTrue);
    expect(await phone.outbox(), isEmpty);
  });

  test('failures report once, keep the outbox, and say what is wrong', () async {
    final messages = <String>[];
    final phone = await device('phone', tok: 'wrong-token-0123456789abcdef');
    await phone.save('highlight', 'h1', {'note': 'kept'});
    final s = syncer(phone, onFail: messages.add);
    await s.sync();
    expect(s.error, 'Sync failed: wrong access token (check Settings)');
    expect(messages, hasLength(1));
    expect(await phone.outbox(), hasLength(1));
    s.dispose(); // cancels the retry timer

    final off = await device('off');
    await off.setMeta('token', '');
    final s2 = syncer(off);
    await s2.sync();
    expect(s2.error, 'Sync is off. Set it up in Settings.');
  });
}

/// Syncer closes its client on dispose; the shared server must outlive one device.
class _NoClose extends http.BaseClient {
  _NoClose(this._inner);
  final http.Client _inner;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => _inner.send(request);
}
