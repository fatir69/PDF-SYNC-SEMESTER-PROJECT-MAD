import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'main.dart';
import 'reader_page.dart';
import 'store.dart';

String formatSize(int bytes) =>
    bytes < 1024 * 1024 ? '${(bytes / 1024).ceil()} KB' : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  String _error = '';
  bool _adding = false;

  Future<void> _add() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    if (files.isEmpty) return;
    setState(() { _adding = true; _error = ''; });
    for (final f in files) {
      try {
        await store.importPdf(await f.readAsBytes(), f.name);
      } catch (e) {
        setState(() => _error = e is FormatException ? e.message : '$e');
      }
    }
    if (mounted) setState(() => _adding = false);
  }

  void _open(Rec pdf) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReaderPage(pdf: pdf)));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final pdfs = store.all('pdf').where((p) => store.local(p.id)?.status != Status.removedHere).toList()
          ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        return Scaffold(
          appBar: AppBar(title: const Text('Library'), actions: const [ThemeToggle()]),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _adding ? null : _add,
            icon: _adding ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add),
            label: Text(_adding ? 'Adding…' : 'Add PDF'),
          ),
          body: Column(children: [
            if (_error.isNotEmpty)
              MaterialBanner(
                content: Text(_error, style: TextStyle(color: scheme.error)),
                actions: [TextButton(onPressed: () => setState(() => _error = ''), child: const Text('Dismiss'))],
              ),
            Expanded(
              child: pdfs.isEmpty
                  ? Center(child: Text('No PDFs yet. Tap “Add PDF” to import one.', style: TextStyle(color: scheme.onSurfaceVariant)))
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 96), // keep the last row clear of the button
                      itemCount: pdfs.length,
                      separatorBuilder: (_, _) => const Divider(),
                      itemBuilder: (context, i) {
                        final pdf = pdfs[i];
                        final l = store.local(pdf.id);
                        final available = l?.status == Status.available;
                        return ListTile(
                          key: ValueKey(pdf.id),
                          minTileHeight: 64,
                          title: Text(pdf.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${available ? 'Page ${l!.page}' : 'Not downloaded yet'} · ${formatSize(pdf.size)}'),
                          enabled: available,
                          onTap: available ? () => _open(pdf) : null,
                        );
                      },
                    ),
            ),
          ]),
        );
      },
    );
  }
}
