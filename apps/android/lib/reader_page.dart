import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'geometry.dart';
import 'main.dart';
import 'store.dart';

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
  int _page = 1;
  int _pages = 0;

  String get _id => widget.pdf.id;
  void _refresh() => setState(() {});

  @override
  void dispose() {
    _searcher.removeListener(_refresh);
    _searcher.dispose();
    _query.dispose();
    super.dispose();
  }

  void _toggleFind() {
    setState(() => _findOpen = !_findOpen);
    if (!_findOpen) _searcher.resetTextSearch();
  }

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
        if (_findOpen) _findBar(theme),
        Expanded(
          child: PdfViewer.file(
            store.filePath(_id),
            controller: _controller,
            params: PdfViewerParams(
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              pageImageColorFilter: dark ? const ColorFilter.matrix(nightMatrix) : null,
              pagePaintCallbacks: [_searcher.pageTextMatchPaintCallback],
              onViewerReady: (doc, controller) async {
                final page = store.local(_id)?.page ?? 1;
                if (page > 1) await controller.goToPage(pageNumber: page, duration: Duration.zero);
                setState(() { _pages = doc.pages.length; _page = page; _restored = true; });
              },
              onPageChanged: (n) {
                if (n == null) return;
                setState(() => _page = n);
                if (_restored) store.savePage(_id, n);
              },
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
