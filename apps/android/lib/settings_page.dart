import 'package:material_ui/material_ui.dart';

import 'main.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _form = GlobalKey<FormState>();
  late final _url = TextEditingController(text: store.meta('serverUrl'));
  late final _token = TextEditingController(text: store.meta('token'));
  late final _name = TextEditingController(text: store.deviceName);
  late final _limit = TextEditingController(text: '${syncer.cellularLimitMB}');

  @override
  void dispose() {
    for (final c in [_url, _token, _name, _limit]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await store.setMeta('serverUrl', _url.text.trim());
    await store.setMeta('token', _token.text.trim());
    await store.setMeta('deviceName', _name.text.trim().isEmpty ? 'phone' : _name.text.trim());
    await store.setMeta('cellularLimitMB', _limit.text.trim());
    await requestNotificationPermission(); // sync failures are reported as notifications
    syncer.sync();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(
              controller: _url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Server address', hintText: 'https://yourname.duckdns.org'),
              validator: (v) {
                final u = Uri.tryParse(v?.trim() ?? '');
                return u != null && (u.scheme == 'https' || u.scheme == 'http') && u.host.isNotEmpty ? null : 'Enter the full address, starting with https://';
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _token,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Access token', helperText: 'The TOKEN value from the server’s .env file'),
              validator: (v) => (v?.trim().length ?? 0) < 16 ? 'The token is at least 16 characters' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'This device’s name', helperText: 'Shown on your other device: “Continue from page 12 on your phone?”')),
            const SizedBox(height: 16),
            TextFormField(
              controller: _limit,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'On mobile data, wait for Wi-Fi for PDFs larger than (MB)'),
              validator: (v) => int.tryParse(v?.trim() ?? '') == null || int.parse(v!.trim()) < 0 ? 'Enter a whole number of MB' : null,
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: _save, child: const Text('Save')),
          ]),
        ),
      );
}
