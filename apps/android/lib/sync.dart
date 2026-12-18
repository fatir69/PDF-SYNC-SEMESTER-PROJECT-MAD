import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'store.dart';

const _mb = 1024 * 1024;

class SyncError implements Exception {
  SyncError(this.message);
  final String message;
  @override
  String toString() => message;
}

Future<bool> _onCellular() async {
  final c = await Connectivity().checkConnectivity();
  return c.contains(ConnectivityResult.mobile) && !c.contains(ConnectivityResult.wifi) && !c.contains(ConnectivityResult.ethernet);
}

/// Same protocol and order as the web app (apps/web/src/sync.ts): upload files → push → pull → download files.
class Syncer extends ChangeNotifier {
  Syncer(this.store, {http.Client? client, this.onCellular = _onCellular, this.onFirstFailure}) : _client = client ?? http.Client();
  final Store store;
  final http.Client _client;
  final Future<bool> Function() onCellular;
  final void Function(String message)? onFirstFailure;

  bool running = false;
  String? error;
  int? get lastSynced => int.tryParse(store.meta('lastSynced'));

  String get _url => store.meta('serverUrl').replaceAll(RegExp(r'/+$'), '');
  String get _token => store.meta('token');
  int get cellularLimitMB => int.tryParse(store.meta('cellularLimitMB')) ?? 20;

  Future<http.Response> _api(String method, String path, {List<int>? bytes, String? json}) async {
    final req = http.Request(method, Uri.parse('$_url/api$path'))..headers['authorization'] = 'Bearer $_token';
    if (bytes != null) req..headers['content-type'] = 'application/octet-stream'..bodyBytes = bytes;
    if (json != null) req..headers['content-type'] = 'application/json'..body = json;
    // the timeout covers waiting for the reply too, so a server that never answers can't freeze sync
    final res = await _client.send(req).then(http.Response.fromStream).timeout(const Duration(minutes: 5));
    // 404 is a normal answer only when asking for a PDF; anywhere else it means a wrong address, and must not count as synced
    final pdfLookup = res.statusCode == 404 && path.startsWith('/pdfs/') && method != 'PUT';
    if (res.statusCode >= 300 && !pdfLookup) {
      throw SyncError(res.statusCode == 401 ? 'wrong access token (check Settings)' : 'server answered ${res.statusCode}');
    }
    return res;
  }

  /// On mobile data, big PDFs wait for Wi-Fi or a manual download.
  Future<bool> _tooBigForNetwork(int bytes) async => bytes > cellularLimitMB * _mb && await onCellular();

  Future<void> _uploadFiles() async {
    for (final l in store.locals.where((l) => l.status == Status.available && !l.uploaded).toList()) {
      final file = File(store.filePath(l.id));
      if (!await file.exists() || await _tooBigForNetwork(await file.length())) continue;
      if ((await _api('HEAD', '/pdfs/${l.id}')).statusCode == 404) await _api('PUT', '/pdfs/${l.id}', bytes: await file.readAsBytes());
      await store.putLocal(l..uploaded = true);
    }
  }

  Future<void> _push() async {
    final records = [for (final q in await store.outbox()) ?store.get(q.kind, q.id)];
    if (records.isEmpty) return;
    await _api('POST', '/changes', json: jsonEncode({'records': records}));
    await store.clearOutbox(records); // an edit made while we were pushing stays queued for next time
  }

  Future<void> _pull() async {
    var cursor = int.tryParse(store.meta('cursor')) ?? 0;
    for (;;) {
      final page = jsonDecode((await _api('GET', '/changes?since=$cursor')).body) as Map<String, dynamic>;
      final records = page['records'] as List;
      if (records.isEmpty) break;
      for (final r in records) {
        await store.applyRemote(Rec.fromJson(r as Map<String, dynamic>));
      }
      cursor = (page['cursor'] as num).toInt();
      await store.setMeta('cursor', '$cursor');
    }
  }

  /// Fetch a PDF from the server. Returns false if the other device hasn't uploaded it yet.
  Future<bool> download(String id) async {
    final res = await _api('GET', '/pdfs/$id');
    if (res.statusCode == 404) return false;
    if (sha256Hex(res.bodyBytes) != id) throw SyncError('A downloaded PDF was corrupted; it will be retried');
    final l = store.local(id);
    if (l?.status != Status.notDownloaded) return true; // removed or restored meanwhile
    await store.writeFile(id, res.bodyBytes);
    await store.putLocal(l!..status = Status.available);
    return true;
  }

  Future<void> _downloadFiles() async {
    for (final l in store.locals.where((l) => l.status == Status.notDownloaded).toList()) {
      final pdf = store.get('pdf', l.id);
      if (pdf != null && !await _tooBigForNetwork(pdf.size)) await download(l.id);
    }
  }

  // ---- one sync at a time; retries back off up to 5 minutes ----
  Future<void>? _running;
  bool _again = false;
  int _failures = 0;
  Timer? _retry;

  Future<void> sync() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    _retry?.cancel();
    if (_url.isEmpty || _token.isEmpty) {
      error = 'Sync is off. Set it up in Settings.';
      notifyListeners();
      return Future.value();
    }
    running = true;
    notifyListeners();
    return _running = _run().whenComplete(() => _running = null);
  }

  Future<void> _run() async {
    try {
      do {
        _again = false;
        await _uploadFiles(); // files first, so the other device never sees a PDF it can't fetch for long
        await _push();
        await _pull();
        await _downloadFiles();
      } while (_again);
      _failures = 0;
      error = null;
      await store.setMeta('lastSynced', '${DateTime.now().millisecondsSinceEpoch}');
    } catch (e) {
      _failures++;
      final offline = e is SocketException || e is http.ClientException || e is TimeoutException || e is HandshakeException;
      error = 'Sync failed: ${offline ? 'offline or server unreachable' : e}';
      if (_failures == 1) onFirstFailure?.call('$error. Retrying automatically.');
      _retry = Timer(Duration(milliseconds: min(5 * 60000, 5000 * pow(2, _failures - 1).toInt())), sync);
    } finally {
      running = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    _client.close();
    super.dispose();
  }
}
