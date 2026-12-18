import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'main.dart';
import 'reader_page.dart';
import 'settings_page.dart';
import 'store.dart';

String formatSize(int bytes) =>
    bytes < 1024 * 1024 ? '${(bytes / 1024).ceil()} KB' : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

String _ago(int t) {
  final min = (DateTime.now().millisecondsSinceEpoch - t) ~/ 60000;
  if (min < 1) return 'just now';
  if (min < 60) return '$min min ago';
  final d = DateTime.fromMillisecondsSinceEpoch(t);
  return '${d.day}/${d.month} ${d.hour}:${d.minute.toString().padLeft(2, '0')}';
}

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  String _error = '';
  bool _adding = false;
  String _busy = ''; // id being downloaded
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {})); // keeps "N min ago" fresh
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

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
    syncer.sync();
  }

  Future<void> _download(String id) async {
    setState(() { _busy = id; _error = ''; });
    try {
      if (!await syncer.download(id)) _error = 'The other device has not uploaded this PDF yet. Try again once it is online.';
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _busy = '');
  }

  /// Removes the file from this device only; the server and the other device keep it, highlights are kept.
  Future<void> _removeHere(Rec pdf, Local l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove from this device?'),
        content: Text(l.uploaded
            ? '“${pdf.title}” stays on your other device and can be restored from “Removed from this device”.'
            : '“${pdf.title}” has not reached the server yet. Removing it now deletes the only copy.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: Text(l.uploaded ? 'Remove' : 'Remove anyway'),
          ),
        ],
      ),
    );
    if (ok == true) await store.removeHere(pdf.id);
  }

  Future<void> _restore(Local l) async {
    await store.putLocal(l..status = Status.notDownloaded);
    syncer.sync();
  }

  void _open(Rec pdf) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReaderPage(pdf: pdf)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([store, syncer]),
      builder: (context, _) {
        final all = store.all('pdf').toList()..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        final pdfs = [for (final p in all) if (store.local(p.id) case final l? when l.status != Status.removedHere) (p, l)];
        final hidden = [for (final p in all) if (store.local(p.id) case final l? when l.status == Status.removedHere) (p, l)];
        final last = syncer.lastSynced;
        return Scaffold(
          appBar: AppBar(title: const Text('Library'), actions: [
            const ThemeToggle(),
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
            ),
          ]),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _adding ? null : _add,
            icon: _adding ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add),
            label: Text(_adding ? 'Adding…' : 'Add PDF'),
          ),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
              child: Row(children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      syncer.running ? 'Syncing…' : syncer.error ?? (last != null ? 'Last synced ${_ago(last)}' : 'Not synced yet'),
                      style: theme.textTheme.bodySmall?.copyWith(color: syncer.error != null && !syncer.running ? scheme.error : scheme.onSurfaceVariant),
                    ),
                  ),
                ),
                IconButton(tooltip: 'Sync now', icon: const Icon(Icons.sync), onPressed: syncer.running ? null : syncer.sync),
              ]),
            ),
            const Divider(),
            if (_error.isNotEmpty)
              MaterialBanner(
                content: Text(_error, style: TextStyle(color: scheme.error)),
                actions: [TextButton(onPressed: () => setState(() => _error = ''), child: const Text('Dismiss'))],
              ),
            Expanded(
              child: pdfs.isEmpty && hidden.isEmpty
                  ? Center(child: Text('No PDFs yet. Tap “Add PDF” to import one.', style: TextStyle(color: scheme.onSurfaceVariant)))
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 96), // keep the last row clear of the button
                      children: [
                        for (final (pdf, l) in pdfs) ...[_row(pdf, l), const Divider()],
                        if (hidden.isNotEmpty)
                          ExpansionTile(
                            title: Text('Removed from this device (${hidden.length})'),
                            subtitle: const Text('These stay on your other device. Their highlights and notes are kept and come back on restore.'),
                            children: [
                              for (final (pdf, l) in hidden)
                                ListTile(
                                  title: Text(pdf.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  trailing: TextButton(onPressed: () => _restore(l), child: const Text('Restore')),
                                ),
                            ],
                          ),
                      ],
                    ),
            ),
          ]),
        );
      },
    );
  }

  Widget _row(Rec pdf, Local l) {
    final available = l.status == Status.available;
    return ListTile(
      key: ValueKey(pdf.id),
      minTileHeight: 64,
      title: Text(pdf.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${available ? 'Page ${l.page}' : 'Not downloaded yet'} · ${formatSize(pdf.size)}'),
      onTap: available ? () => _open(pdf) : null,
      trailing: available
          ? IconButton(tooltip: 'Remove ${pdf.title} from this device', icon: const Icon(Icons.delete_outline), onPressed: () => _removeHere(pdf, l))
          : TextButton(onPressed: _busy.isEmpty ? () => _download(pdf.id) : null, child: Text(_busy == pdf.id ? 'Downloading…' : 'Download')),
    );
  }
}
