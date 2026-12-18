import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'geometry.dart';
import 'main.dart';
import 'store.dart';
import 'theme.dart';

class ReaderPage extends StatefulWidget {
  const ReaderPage({super.key, required this.pdf});
  final Rec pdf;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  final _controller = PdfViewerController();
  late final _searcher = PdfTextSearcher(_controller)..addListener(_refresh);
  final _query = TextEditingController();
  bool _findOpen = false;
  bool _restored = false; // pdfrx reports page 1 while loading; don't save that over the real position
  bool _selecting = false;
  Rec? _resume; // the other device's newer position
  int _page = 1;
  int _pages = 0;

  String get _id => widget.pdf.id;
  void _refresh() => setState(() {});

  @override
  void initState() {
    super.initState();
    store.addListener(_refresh);
    // Opening a PDF pulls first, then offers the other device's page if it is the newest position.
    syncer.sync().then((_) {
      final pos = store.get('position', _id);
      if (mounted && pos != null && pos.deviceId != store.deviceId && pos.page != store.local(_id)?.page) setState(() => _resume = pos);
    });
  }

  @override
  void dispose() {
    store.removeListener(_refresh);
    _searcher.removeListener(_refresh);
    _searcher.dispose();
    _query.dispose();
    syncer.sync(); // closing a PDF pushes its position and highlights
    super.dispose();
  }

  void _toggleFind() {
    setState(() => _findOpen = !_findOpen);
    if (!_findOpen) _searcher.resetTextSearch();
  }

  Future<void> _continue(int page) async {
    final l = store.local(_id)!;
    await store.putLocal(l..page = page); // the viewer restores this page if it is still opening
    if (_pages > 0) await _controller.goToPage(pageNumber: page);
    setState(() => _resume = null);
  }

  Future<void> _addHighlight(String color) async {
    final selection = _controller.textSelectionDelegate;
    for (final r in await selection.getSelectedTextRanges()) {
      final rects = lineRects([for (final c in r.pageText.charRects.sublist(r.start, r.end)) (left: c.left, top: c.top, right: c.right, bottom: c.bottom)]);
      if (rects.isEmpty) continue;
      await store.save('highlight', uuid(),
          {'pdfId': _id, 'page': r.pageNumber, 'rects': rects, 'text': r.text.trim(), 'color': color, 'note': '', 'deleted': false});
    }
    await selection.clearTextSelection();
    setState(() => _selecting = false);
  }

  void _edit(Rec h) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => NoteSheet(highlight: h),
      );

  List<Widget> _highlightOverlays(BuildContext context, Rect pageRect, PdfPage page) => [
        for (final h in store.highlightsFor(_id).where((h) => h.page == page.pageNumber))
          for (final r in h.rects)
            Positioned.fromRect(
              // stored as [x1, y1, x2, y2] in PDF points, y up — the same anchor the web app draws from
              // shortcut: assumes the crop box starts at (0, 0) like almost every PDF; offset crop boxes need pdfium's bbLeft/bbBottom.
              rect: PdfRect(r[0], r[3], r[2], r[1]).toRect(page: page, scaledPageSize: pageRect.size),
              child: PdfOverlayInteractionRegion(
                onTap: (_) {
                  _edit(h);
                  return true;
                },
                child: Semantics(
                  button: true,
                  label: 'Highlight: ${h.text}',
                  child: ColoredBox(color: highlightColors[h.color]!.withValues(alpha: 0.4)),
                ),
              ),
            ),
      ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.pdf.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_pages > 0) Center(child: Text('$_page / $_pages', style: theme.textTheme.bodySmall)),
          IconButton(tooltip: 'Find in PDF', isSelected: _findOpen, icon: const Icon(Icons.search), onPressed: _toggleFind),
          const ThemeToggle(),
        ],
      ),
      body: Column(children: [
        if (_resume case final pos?)
          MaterialBanner(
            content: Text('Continue from page ${pos.page} on your ${pos.data['deviceName'] as String? ?? 'other device'}?'),
            actions: [
              TextButton(onPressed: () { store.savePage(_id, _page); setState(() => _resume = null); }, child: const Text('Stay here')),
              FilledButton(onPressed: () => _continue(pos.page), child: const Text('Continue')),
            ],
          ),
        if (_findOpen) _findBar(theme),
        Expanded(
          child: PdfViewer.file(
            store.filePath(_id),
            controller: _controller,
            params: PdfViewerParams(
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              pageImageColorFilter: dark ? const ColorFilter.matrix(nightMatrix) : null,
              pagePaintCallbacks: [_searcher.pageTextMatchPaintCallback],
              pageOverlaysBuilder: _highlightOverlays,
              textSelectionParams: PdfTextSelectionParams(
                onTextSelectionChange: (s) {
                  if (s.hasSelectedText != _selecting) setState(() => _selecting = s.hasSelectedText);
                },
              ),
              onViewerReady: (doc, controller) async {
                final page = store.local(_id)?.page ?? 1;
                if (page > 1) await controller.goToPage(pageNumber: page, duration: Duration.zero);
                setState(() { _pages = doc.pages.length; _page = page; _restored = true; });
              },
              onPageChanged: (n) {
                if (n == null) return;
                setState(() => _page = n);
                // unchanged page = the restore jump; saving it would hide the other device's newer position
                if (_restored && n != store.local(_id)?.page) store.savePage(_id, n);
              },
            ),
          ),
        ),
        if (_selecting)
          Material(
            color: theme.colorScheme.surface,
            elevation: 3,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(children: [
                  // the label gives way first, so large system text never pushes the swatches off screen
                  Expanded(child: Text('Highlight', style: theme.textTheme.labelLarge, overflow: TextOverflow.ellipsis)),
                  Swatches(onPick: _addHighlight, labelPrefix: 'Highlight '),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _findBar(ThemeData theme) {
    final total = _searcher.isSearchComplete ? _searcher.matches.length : null;
    return Material(
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _query,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(labelText: 'Find in PDF', isDense: true),
              onSubmitted: (q) => q.trim().isEmpty ? _searcher.resetTextSearch() : _searcher.startTextSearch(q.trim()),
            ),
          ),
          const SizedBox(width: 8),
          if (_query.text.isNotEmpty && total != null)
            Text(total == 0 ? 'No matches' : '${(_searcher.currentIndex ?? 0) + 1}/$total', style: theme.textTheme.bodySmall),
          IconButton(tooltip: 'Previous match', icon: const Icon(Icons.keyboard_arrow_up), onPressed: _searcher.hasMatches ? _searcher.goToPrevMatch : null),
          IconButton(tooltip: 'Next match', icon: const Icon(Icons.keyboard_arrow_down), onPressed: _searcher.hasMatches ? _searcher.goToNextMatch : null),
        ]),
      ),
    );
  }
}

/// The five highlight colors as 48 px touch targets.
class Swatches extends StatelessWidget {
  const Swatches({super.key, required this.onPick, this.selected, this.labelPrefix = ''});
  final void Function(String color) onPick;
  final String? selected;
  final String labelPrefix;

  @override
  Widget build(BuildContext context) {
    final ring = Theme.of(context).colorScheme.onSurface;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (final MapEntry(key: name, value: color) in highlightColors.entries)
        Semantics(
          button: true,
          selected: selected == null ? null : name == selected,
          label: '$labelPrefix$name',
          excludeSemantics: true,
          child: InkResponse(
            onTap: () => onPick(name),
            radius: 24,
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: name == selected ? Border.all(color: ring, width: 3) : null,
                  ),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Color, note and delete for one highlight. Changes are saved when the sheet closes.
class NoteSheet extends StatefulWidget {
  const NoteSheet({super.key, required this.highlight});
  final Rec highlight;

  @override
  State<NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<NoteSheet> {
  Rec get h => widget.highlight;
  late String _color = h.color;
  late final _note = TextEditingController(text: h.note);
  bool _deleted = false;

  @override
  void dispose() {
    // swiping the sheet away saves too, so a note is never lost
    if (!_deleted && (_note.text != h.note || _color != h.color)) {
      store.save('highlight', h.id, {...h.data, 'color': _color, 'note': _note.text});
    }
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Highlight · page ${h.page}', style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: highlightColors[_color]!, width: 4))),
          child: Text(h.text, maxLines: 6, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
        ),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerLeft, child: Swatches(selected: _color, onPick: (c) => setState(() => _color = c))),
        const SizedBox(height: 8),
        TextField(controller: _note, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'Note', hintText: 'Optional note')),
        const SizedBox(height: 16),
        Row(children: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete'),
            onPressed: () {
              _deleted = true;
              store.save('highlight', h.id, {...h.data, 'deleted': true});
              Navigator.pop(context);
            },
          ),
          const Spacer(),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
        ]),
      ]),
    );
  }
}
