import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'main.dart';
import 'reader_page.dart';
import 'search.dart';
import 'settings_page.dart';
import 'store.dart';
import 'theme.dart';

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
  String _query = '';
  String _folder = ''; // '' = all
  String _tag = '';
  List<Hit> _hits = const [];
  int _searchRun = 0; // drops results of a query that was typed over
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {})); // keeps "N min ago" fresh
    store.addListener(_onStoreChange);
    _onStoreChange();
  }

  @override
  void dispose() {
    _tick.cancel();
    store.removeListener(_onStoreChange);
    super.dispose();
  }

  void _onStoreChange() {
    // While a PDF is open on top, every page turn changes the store; searching all PDFs' text each time stutters the reader.
    if (mounted && ModalRoute.of(context)?.isCurrent == false) return;
    indexMissing(store).then((_) => _search()); // new PDFs become searchable once their text is in
    _search();
  }

  Future<void> _search() async {
    final run = ++_searchRun;
    final hits = await search(store, _query);
    if (run == _searchRun && mounted) setState(() => _hits = hits);
  }

  Future<void> _openHit(Hit hit) async {
    final l = store.local(hit.pdfId)!;
    if (l.status != Status.available) return setState(() => _error = 'Download “${hit.title}” first to open it.');
    await store.putLocal(l..page = hit.page); // the reader opens at the saved page
    _open(store.get('pdf', hit.pdfId)!);
  }

  void _editPdf(Rec pdf, List<String> folders) =>
      showDialog<void>(context: context, builder: (_) => EditPdfDialog(pdf: pdf, folders: folders));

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

  void _open(Rec pdf) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReaderPage(pdf: pdf))).then((_) => _onStoreChange()); // catch up on return

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([store, syncer]),
      builder: (context, _) {
        final all = store.all('pdf').toList()..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        final onDevice = [for (final p in all) if (store.local(p.id) case final l? when l.status != Status.removedHere) (p, l)];
        final folders = {for (final (p, _) in onDevice) if (p.folder.isNotEmpty) p.folder}.toList()..sort();
        final tags = {for (final (p, _) in onDevice) ...p.tags}.toList()..sort();
        final folder = folders.contains(_folder) ? _folder : '', tag = tags.contains(_tag) ? _tag : ''; // a renamed filter falls back to all
        final pdfs = [for (final e in onDevice) if ((folder.isEmpty || e.$1.folder == folder) && (tag.isEmpty || e.$1.tags.contains(tag))) e];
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(labelText: 'Search PDFs, highlights and notes', prefixIcon: Icon(Icons.search), isDense: true),
                onChanged: (q) {
                  _query = q;
                  _search();
                },
              ),
            ),
            if (_query.trim().isEmpty && (folders.isNotEmpty || tags.isNotEmpty))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(spacing: 16, children: [
                  if (folders.isNotEmpty) _filter('Folder', 'All folders', folders, folder, (v) => setState(() => _folder = v)),
                  if (tags.isNotEmpty) _filter('Tag', 'All tags', tags, tag, (v) => setState(() => _tag = v)),
                ]),
              ),
            if (_error.isNotEmpty)
              MaterialBanner(
                content: Text(_error, style: TextStyle(color: scheme.error)),
                actions: [TextButton(onPressed: () => setState(() => _error = ''), child: const Text('Dismiss'))],
              ),
            Expanded(
              child: _query.trim().isNotEmpty
                  ? _results(theme)
                  : onDevice.isEmpty && hidden.isEmpty
                  ? Center(child: Text('No PDFs yet. Tap “Add PDF” to import one.', style: TextStyle(color: scheme.onSurfaceVariant)))
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 96), // keep the last row clear of the button
                      children: [
                        for (final (pdf, l) in pdfs) ...[_row(pdf, l, folders), const Divider()],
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

  Widget _filter(String label, String all, List<String> values, String value, void Function(String) onChanged) => DropdownButton<String>(
        value: value,
        hint: Text(label),
        underline: const SizedBox(),
        items: [
          DropdownMenuItem(value: '', child: Text(all)),
          for (final v in values) DropdownMenuItem(value: v, child: Text(label == 'Tag' ? '#$v' : v)),
        ],
        onChanged: (v) => onChanged(v ?? ''),
      );

  Widget _results(ThemeData theme) {
    if (_hits.isEmpty) return Center(child: Text('No matches', style: TextStyle(color: theme.colorScheme.onSurfaceVariant)));
    const kinds = {'title': 'Title', 'text': 'Text', 'highlight': 'Highlight', 'note': 'Note'};
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: _hits.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, i) {
        final h = _hits[i];
        return ListTile(
          leading: h.color == null
              ? null
              : Container(width: 6, decoration: BoxDecoration(color: highlightColors[h.color], borderRadius: BorderRadius.circular(3))),
          title: Text(h.snippet, maxLines: 3, overflow: TextOverflow.ellipsis),
          subtitle: Text('${kinds[h.kind]} · ${h.title} · page ${h.page}', maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => _openHit(h),
        );
      },
    );
  }

  Widget _row(Rec pdf, Local l, List<String> folders) {
    final available = l.status == Status.available;
    final labels = [if (pdf.folder.isNotEmpty) pdf.folder, for (final t in pdf.tags) '#$t'];
    return ListTile(
      key: ValueKey(pdf.id),
      minTileHeight: 64,
      title: Text(pdf.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text([available ? 'Page ${l.page}' : 'Not downloaded yet', formatSize(pdf.size), ...labels].join(' · '),
          maxLines: 2, overflow: TextOverflow.ellipsis),
      onTap: available ? () => _open(pdf) : null,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(tooltip: 'Edit ${pdf.title}', icon: const Icon(Icons.edit_outlined), onPressed: () => _editPdf(pdf, folders)),
        available
            ? IconButton(tooltip: 'Remove ${pdf.title} from this device', icon: const Icon(Icons.delete_outline), onPressed: () => _removeHere(pdf, l))
            : TextButton(onPressed: _busy.isEmpty ? () => _download(pdf.id) : null, child: Text(_busy == pdf.id ? 'Downloading…' : 'Download')),
      ]),
    );
  }
}

/// Rename a PDF and set its folder and tags; synced like any other edit.
class EditPdfDialog extends StatefulWidget {
  const EditPdfDialog({super.key, required this.pdf, required this.folders});
  final Rec pdf;
  final List<String> folders;

  @override
  State<EditPdfDialog> createState() => _EditPdfDialogState();
}

class _EditPdfDialogState extends State<EditPdfDialog> {
  late final _title = TextEditingController(text: widget.pdf.title);
  late final _folder = TextEditingController(text: widget.pdf.folder);
  late final _tags = TextEditingController(text: widget.pdf.tags.join(', '));

  @override
  void dispose() {
    for (final c in [_title, _folder, _tags]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final tags = {for (final t in _tags.text.split(',')) if (t.trim().isNotEmpty) t.trim()}.toList();
    final title = _title.text.trim();
    store.save('pdf', widget.pdf.id, {...widget.pdf.data, 'title': title.isEmpty ? widget.pdf.title : title, 'folder': _folder.text.trim(), 'tags': tags});
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Edit PDF'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Title')),
          const SizedBox(height: 16),
          TextField(controller: _folder, decoration: const InputDecoration(labelText: 'Folder', hintText: 'None')),
          if (widget.folders.isNotEmpty)
            Wrap(spacing: 8, children: [
              for (final f in widget.folders) ActionChip(label: Text(f), onPressed: () => setState(() => _folder.text = f)),
            ]),
          const SizedBox(height: 16),
          TextField(
            controller: _tags,
            decoration: const InputDecoration(labelText: 'Tags', helperText: 'Separate with commas, e.g. physics, exam, to-read'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}
