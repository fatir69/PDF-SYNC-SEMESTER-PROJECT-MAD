import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'geometry.dart';

/// One synced record, shaped exactly like the server's (packages/protocol).
class Rec {
  Rec(this.kind, this.id, this.updatedAt, this.deviceId, this.data);
  final String kind; // pdf | position | highlight
  final String id;
  final int updatedAt;
  final String deviceId;
  final Map<String, dynamic> data;

  factory Rec.fromJson(Map<String, dynamic> j) =>
      Rec(j['kind'] as String, j['id'] as String, (j['updatedAt'] as num).toInt(), j['deviceId'] as String,
          Map<String, dynamic>.from(j['data'] as Map));
  Map<String, dynamic> toJson() => {'kind': kind, 'id': id, 'updatedAt': updatedAt, 'deviceId': deviceId, 'data': data};

  // Typed views of `data`.
  String get title => data['title'] as String? ?? '';
  int get size => (data['size'] as num?)?.toInt() ?? 0;
  String get folder => data['folder'] as String? ?? '';
  List<String> get tags => List<String>.from(data['tags'] as List? ?? const []);
  int get page => (data['page'] as num?)?.toInt() ?? 1;
  String get pdfId => data['pdfId'] as String? ?? '';
  String get color => data['color'] as String? ?? 'yellow';
  String get note => data['note'] as String? ?? '';
  String get text => data['text'] as String? ?? '';
  bool get deleted => data['deleted'] == true;
  List<List<double>> get rects => [
        for (final r in data['rects'] as List? ?? const []) [for (final v in r as List) (v as num).toDouble()]
      ];
}

enum Status { available, notDownloaded, removedHere }

/// Per-device state, never synced.
class Local {
  Local(this.id, this.status, this.uploaded, this.page);
  final String id;
  Status status;
  bool uploaded;
  int page;
}

String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// Random v4 UUID, the same id format the web app uses for highlights.
String uuid() {
  final rnd = Random.secure();
  final b = List.generate(16, (_) => rnd.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Local database plus an in-memory copy (a few hundred rows at most), so the UI reads synchronously.
class Store extends ChangeNotifier {
  Store._(this._db, this.filesDir);
  final Database _db;
  final String filesDir;

  final _records = <String, Map<String, Rec>>{'pdf': {}, 'position': {}, 'highlight': {}};
  final _local = <String, Local>{};
  final _meta = <String, String>{};

  static Future<Store> open(String dbPath, String filesDir, {DatabaseFactory? factory}) async {
    final db = await (factory ?? databaseFactory).openDatabase(dbPath,
        options: OpenDatabaseOptions(version: 1, onCreate: (db, _) async {
          await db.execute('CREATE TABLE records (kind TEXT, id TEXT, updatedAt INTEGER, deviceId TEXT, data TEXT, PRIMARY KEY (kind, id))');
          await db.execute('CREATE TABLE local (id TEXT PRIMARY KEY, status TEXT, uploaded INTEGER, page INTEGER)');
          await db.execute('CREATE TABLE outbox (kind TEXT, id TEXT, PRIMARY KEY (kind, id))');
          await db.execute('CREATE TABLE texts (id TEXT PRIMARY KEY, pages TEXT)');
          await db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)');
        }));
    await Directory(filesDir).create(recursive: true);
    final s = Store._(db, filesDir);
    for (final r in await db.query('records')) {
      final rec = Rec(r['kind'] as String, r['id'] as String, r['updatedAt'] as int, r['deviceId'] as String,
          jsonDecode(r['data'] as String) as Map<String, dynamic>);
      s._records[rec.kind]![rec.id] = rec;
    }
    for (final r in await db.query('local')) {
      s._local[r['id'] as String] =
          Local(r['id'] as String, Status.values.byName(r['status'] as String), r['uploaded'] == 1, r['page'] as int);
    }
    for (final r in await db.query('meta')) {
      s._meta[r['key'] as String] = r['value'] as String;
    }
    if (s.deviceId.isEmpty) {
      final rnd = Random.secure();
      await s.setMeta('deviceId', List.generate(16, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join());
    }
    return s;
  }

  // ---- settings ----
  String meta(String key, [String fallback = '']) => _meta[key] ?? fallback;
  Future<void> setMeta(String key, String value) async {
    _meta[key] = value;
    await _db.insert('meta', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
    notifyListeners();
  }

  String get deviceId => meta('deviceId');
  String get deviceName => meta('deviceName', 'phone');

  // ---- records ----
  Rec? get(String kind, String id) => _records[kind]![id];
  Iterable<Rec> all(String kind) => _records[kind]!.values;
  Iterable<Rec> highlightsFor(String pdfId) => all('highlight').where((h) => h.pdfId == pdfId && !h.deleted);

  Future<void> _put(DatabaseExecutor db, Rec r) async {
    _records[r.kind]![r.id] = r;
    await db.insert('records', {'kind': r.kind, 'id': r.id, 'updatedAt': r.updatedAt, 'deviceId': r.deviceId, 'data': jsonEncode(r.data)},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Save a local edit and queue it for the next push.
  Future<void> save(String kind, String id, Map<String, dynamic> data) async {
    final r = Rec(kind, id, DateTime.now().millisecondsSinceEpoch, deviceId, data);
    await _db.transaction((tx) async {
      await _put(tx, r);
      await tx.insert('outbox', {'kind': kind, 'id': id}, conflictAlgorithm: ConflictAlgorithm.ignore);
    });
    notifyListeners();
  }

  /// Apply a record from the server if it is newer. Returns whether it was applied.
  Future<bool> applyRemote(Rec r) async {
    final cur = get(r.kind, r.id);
    if (!isNewer(r.updatedAt, r.deviceId, thanUpdatedAt: cur?.updatedAt, thanDeviceId: cur?.deviceId)) return false;
    await _put(_db, r);
    if (r.kind == 'pdf' && local(r.id) == null) await putLocal(Local(r.id, Status.notDownloaded, true, 1));
    notifyListeners();
    return true;
  }

  Future<List<({String kind, String id})>> outbox() async =>
      [for (final r in await _db.query('outbox')) (kind: r['kind'] as String, id: r['id'] as String)];

  /// Drop pushed entries, unless they were edited again while the push was in flight.
  Future<void> clearOutbox(List<Rec> pushed) async {
    for (final r in pushed) {
      if (get(r.kind, r.id)?.updatedAt == r.updatedAt) await _db.delete('outbox', where: 'kind = ? AND id = ?', whereArgs: [r.kind, r.id]);
    }
  }

  // ---- per-device state ----
  Local? local(String id) => _local[id];
  Iterable<Local> get locals => _local.values;
  Future<void> putLocal(Local l) async {
    _local[l.id] = l;
    await _db.insert('local', {'id': l.id, 'status': l.status.name, 'uploaded': l.uploaded ? 1 : 0, 'page': l.page},
        conflictAlgorithm: ConflictAlgorithm.replace);
    notifyListeners();
  }

  // ---- files ----
  String filePath(String id) => p.join(filesDir, '$id.pdf');

  /// Add a PDF to this device. Same bytes = same PDF, so re-adding restores a removed one.
  Future<String> importPdf(Uint8List bytes, String name) async {
    if (bytes.length < 5 || ascii.decode(bytes.sublist(0, 5), allowInvalid: true) != '%PDF-') {
      throw FormatException('$name is not a PDF');
    }
    final id = sha256Hex(bytes);
    await writeFile(id, bytes);
    if (get('pdf', id) == null) {
      await save('pdf', id, {'title': name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''), 'size': bytes.length, 'folder': '', 'tags': <String>[]});
    }
    final l = local(id);
    await putLocal(Local(id, Status.available, l?.uploaded ?? false, l?.page ?? 1));
    return id;
  }

  Future<void> writeFile(String id, Uint8List bytes) async {
    final tmp = File('${filePath(id)}.${uuid()}.tmp'); // unique, so a sync and a manual download of the same PDF can't collide
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(filePath(id)); // atomic: never a half-written PDF under its real name
  }

  /// Remove the file from this device only; the record, highlights and the other device's copy stay.
  Future<void> removeHere(String id) async {
    final f = File(filePath(id));
    if (await f.exists()) await f.delete();
    final l = local(id)!;
    await putLocal(l..status = Status.removedHere);
  }

  /// Saved on every page change, so a crash or dead battery loses nothing.
  Future<void> savePage(String id, int page) async {
    final l = local(id);
    if (l != null) await putLocal(l..page = page);
    await save('position', id, {'page': page, 'deviceName': deviceName});
  }

  // ---- search index ----
  Future<List<String>?> texts(String id) async {
    final rows = await _db.query('texts', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : List<String>.from(jsonDecode(rows.first['pages'] as String) as List);
  }

  Future<void> putTexts(String id, List<String> pages) =>
      _db.insert('texts', {'id': id, 'pages': jsonEncode(pages)}, conflictAlgorithm: ConflictAlgorithm.replace);
}
