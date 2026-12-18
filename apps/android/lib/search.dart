import 'package:pdfrx/pdfrx.dart';

import 'store.dart';

typedef Hit = ({String pdfId, String title, int page, String kind, String snippet, String? color});

String _snippet(String text, int at, int len) {
  final end = at + len + 60;
  return '${at > 40 ? '…' : ''}${text.substring(at > 40 ? at - 40 : 0, end < text.length ? end : text.length).trim()}${end < text.length ? '…' : ''}';
}

/// Search titles, PDF text, highlights and notes, like the web app. PDFs removed from this device are left out.
Future<List<Hit>> search(Store store, String query, {int limit = 50}) async {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return [];
  final pdfs = {for (final p in store.all('pdf')) if (store.local(p.id) case final l? when l.status != Status.removedHere) p.id: p};
  final hits = <Hit>[];
  void add(Hit h) {
    if (hits.length < limit) hits.add(h);
  }

  for (final p in pdfs.values) {
    if (p.title.toLowerCase().contains(q)) add((pdfId: p.id, title: p.title, page: 1, kind: 'title', snippet: p.title, color: null));
  }
  for (final h in store.all('highlight').where((h) => !h.deleted && pdfs.containsKey(h.pdfId))) {
    final title = pdfs[h.pdfId]!.title;
    final inNote = h.note.toLowerCase().indexOf(q), inText = h.text.toLowerCase().indexOf(q);
    if (inNote >= 0) {
      add((pdfId: h.pdfId, title: title, page: h.page, kind: 'note', snippet: _snippet(h.note, inNote, q.length), color: h.color));
    } else if (inText >= 0) {
      add((pdfId: h.pdfId, title: title, page: h.page, kind: 'highlight', snippet: _snippet(h.text, inText, q.length), color: h.color));
    }
  }
  // shortcut: linear scan over every page; fine for ~50 PDFs, switch to SQLite FTS5 if it gets slow
  for (final p in pdfs.values) {
    final pages = await store.texts(p.id) ?? const [];
    for (var i = 0; i < pages.length; i++) {
      final at = pages[i].toLowerCase().indexOf(q);
      if (at >= 0) add((pdfId: p.id, title: p.title, page: i + 1, kind: 'text', snippet: _snippet(pages[i], at, q.length), color: null));
    }
  }
  return hits;
}

bool _indexing = false;
final _indexed = <String>{}; // checked already this run, so frequent calls stay cheap

/// Extract the text of PDFs on this device that have none yet, one at a time, in the background.
Future<void> indexMissing(Store store) async {
  if (_indexing) return;
  _indexing = true;
  try {
    for (final l in store.locals.where((l) => l.status == Status.available && !_indexed.contains(l.id)).toList()) {
      _indexed.add(l.id);
      if (await store.texts(l.id) != null) continue;
      try {
        final doc = await PdfDocument.openFile(store.filePath(l.id));
        try {
          // one space between words, like pdf.js on the web, so a phrase across a line break still matches
          await store.putTexts(l.id, [for (final page in doc.pages) ((await page.loadText())?.fullText ?? '').replaceAll(RegExp(r'\s+'), ' ').trim()]);
        } finally {
          await doc.dispose();
        }
      } catch (_) {
        await store.putTexts(l.id, const []); // unreadable PDF: don't retry on every launch
      }
    }
  } finally {
    _indexing = false;
  }
}
