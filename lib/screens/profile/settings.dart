part of '../profile.dart';

// Settings: backup and restore, weather, appearance, shopping, feed, data.

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final city = TextEditingController();
  late final TextEditingController temp;

  @override
  void dispose() {
    city.dispose();
    temp.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    temp = TextEditingController(text: context.storeRead.setting<double>('manualTemp', 28).round().toString());
  }

  bool _backingUp = false;

  Future<void> _backup() async {
    if (_backingUp) return;
    setState(() => _backingUp = true);
    try {
      final s = context.storeRead;
      final anchor = shareAnchor(context);
      final (zip, bytes) = await s.exportBackup();
      final path = zip ?? (bytes == null ? null : await s.storage.exportFile('fitted-closet-${todayISO()}.json', bytes));
      if (path == null) {
        if (mounted) context.toast('Backups are available in the phone app');
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: path.endsWith('.zip') ? 'application/zip' : 'application/json')],
          subject: 'Fitted closet backup',
          sharePositionOrigin: anchor,
        ),
      );
    } catch (e) {
      if (mounted) context.toast('Could not make the backup — check free space and try again');
    } finally {
      if (mounted) setState(() => _backingUp = false);
    }
  }

  Future<void> _restore() async {
    try {
      final store = context.storeRead;
      final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['zip', 'json']);
      if (r.isEmpty) return;
      final f = r.single;
      if (f.path != null && f.path!.toLowerCase().endsWith('.zip')) {
        await store.importBackup(path: f.path);
      } else {
        await store.importBackup(bytes: await f.readAsBytes());
      }
      // the restored pieces may have been checked for straightness by an older version
      unawaited(recheckStraight(store));
      if (mounted) context.toast('Closet restored');
    } catch (e) {
      if (mounted) context.toast(e is FormatException ? e.message : 'Could not read that file');
    }
  }

  Future<void> _setCity() async {
    try {
      final p = await findPlace(city.text.trim());
      if (!mounted) return;
      if (p != null) {
        context.storeRead.setSetting('place', p.toJson());
        context.toast('Weather for ${p.name}');
      } else {
        context.toast('City not found');
      }
    } catch (_) {
      if (mounted) context.toast('Could not look that up — check your connection');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final place = Place.fromJson(s.settings['place']);
    final feed = s.setting<String>('catalogUrl', '');
    Widget section(String t, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(t, style: T.smallMuted.copyWith(fontWeight: FontWeight.w600)),
        ),
        child,
      ],
    );
    return Screen(
      children: [
        const Row(
          children: [
            BackBtn(),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Settings',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: T.display, fontSize: 26, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const Banner2('Cutouts and outfit picks are worked out on this phone. Photos are never uploaded.', icon: I.lock),
        section(
          'Closet',
          ListGroup([
            ListRow(
              icon: I.download,
              title: _backingUp ? 'Packing your closet…' : 'Back up my closet',
              subtitle: 'One file with every item and photo — keep it in your own cloud',
              onTap: _backingUp ? null : _backup,
            ),
            ListRow(icon: I.upload, title: 'Restore from a backup', onTap: _restore),
            if (s.tryOnBody != null)
              ListRow(
                icon: Icons.accessibility_new_rounded,
                title: 'Try-on photo',
                subtitle: 'Kept on this phone to try outfits on',
                trailing: Btn(
                  'Delete',
                  kind: BtnKind.link,
                  color: T.danger,
                  onTap: () async {
                    if (!await confirm(context, 'Delete your try-on photo?', 'You can take a new one any time.')) return;
                    await s.setTryOnBody(null);
                  },
                ),
              ),
            ListRow(icon: I.user, title: 'Sizes, occasions & stores', chevron: true, onTap: () => context.go('/setup?next=back')),
          ]),
        ),
        section(
          'Outfits',
          ListGroup([
            ListRow(
              icon: I.pin,
              title: 'Weather location',
              subtitle: place?.name ?? 'Not set — using the temperature below',
              trailing: place != null
                  ? Btn('Clear', kind: BtnKind.link, onTap: () => s.setSetting('place', null))
                  : Btn(
                      'Locate',
                      kind: BtnKind.link,
                      onTap: () async {
                        try {
                          s.setSetting('place', (await placeFromDevice()).toJson());
                        } catch (_) {
                          if (context.mounted) context.toast('Location is off — type a city');
                        }
                      },
                    ),
            ),
            if (place == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: city,
                        decoration: const InputDecoration(hintText: 'Type a city'),
                        onSubmitted: (_) => _setCity(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Btn('Set', small: true, onTap: _setCity),
                  ],
                ),
              ),
            if (place == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('Temperature to plan for', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                    ),
                    SizedBox(
                      width: 80,
                      child: TextField(
                        controller: temp,
                        keyboardType: const TextInputType.numberWithOptions(signed: true),
                        onChanged: (v) => s.setSetting('manualTemp', (double.tryParse(v.replaceAll(RegExp(r'[^\d.-]'), '')) ?? 0).clamp(-40.0, 55.0)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('°C', style: T.small),
                  ],
                ),
              ),
            if (s.hiddenOutfits.isNotEmpty)
              ListRow(
                title: 'Hidden outfits',
                subtitle: '${plural(s.hiddenOutfits.length, 'outfit')} you asked not to see',
                trailing: Btn(
                  'Show again',
                  kind: BtnKind.link,
                  small: true,
                  onTap: () {
                    final before = s.hiddenOutfits.toList();
                    s.setSetting('hiddenOutfits', <String>[]);
                    context.toast('${plural(before.length, 'outfit')} back in your picks', undo: () => s.setSetting('hiddenOutfits', before));
                  },
                ),
              ),
            if (s.setting<Map<String, int>>('votes', {}).values.any((v) => v != 0))
              ListRow(
                title: 'Your taste',
                subtitle: 'Learned from “More like this” and “Not my style”',
                trailing: Btn(
                  'Reset',
                  kind: BtnKind.link,
                  small: true,
                  onTap: () {
                    final before = s.setting<Map<String, int>>('votes', {});
                    s.setSetting('votes', <String, int>{});
                    context.toast('Taste reset', undo: () => s.setSetting('votes', before));
                  },
                ),
              ),
          ]),
        ),
        section(
          'Appearance',
          Seg(
            options: const ['Light', 'Dark', 'Match phone'],
            index: const ['light', 'dark', 'system'].indexOf(s.setting<String>('appearance', 'light')).clamp(0, 2),
            onChanged: (i) {
              Haptics.tap();
              s.setSetting('appearance', const ['light', 'dark', 'system'][i]);
            },
          ),
        ),
        section(
          'Shopping',
          ListGroup([
            ListRow(
              title: 'Shopping suggestions',
              subtitle: 'Only for pieces that go with your clothes',
              trailing: FSwitch(
                value: s.setting<bool>('shopSuggestions', true),
                onChanged: (v) => s.setSetting('shopSuggestions', v),
                label: 'Shopping suggestions',
              ),
            ),
            ListRow(
              title: 'Product feed',
              subtitle: feed.isNotEmpty ? feed : (AppStore.defaultFeedUrl.isNotEmpty ? 'Real products from the stores (updated daily)' : 'Built-in sample catalog'),
              chevron: true,
              onTap: () => _feedSheet(feed),
            ),
            ListRow(title: 'How we make money', chevron: true, onTap: _moneySheet),
          ]),
        ),
        section(
          'On this phone',
          ListGroup([
            FutureBuilder<int>(
              future: context.storeRead.photoBytes(),
              builder: (context, snap) => ListRow(
                title: 'Your closet',
                subtitle: snap.hasData
                    ? '${plural(context.store.items.length, 'item')} · ${(snap.data! / (1024 * 1024)).toStringAsFixed(snap.data! < 10 * 1024 * 1024 ? 1 : 0)} MB of photos'
                    : 'Working it out…',
              ),
            ),
            const ListRow(title: 'Cutout and try-on models', subtitle: 'Built into the app (about 145 MB) — work offline, nothing uploaded'),
          ]),
        ),
        Btn(
          'Delete my closet and data',
          kind: BtnKind.danger,
          block: true,
          onTap: () async {
            if (!await confirm(
              context,
              'Delete everything?',
              'Every item, outfit and setting on this phone will be deleted. Make a backup first if you want to keep them.',
            )) {
              return;
            }
            importQueue.clear();
            await s.deleteAll();
            if (!context.mounted) return;
            shellTab.value = 0;
            Navigator.of(context).pushNamedAndRemoveUntil('/welcome', (_) => false);
          },
        ),
        Text('Fitted 1.0 · weather by Open-Meteo', textAlign: TextAlign.center, style: T.tinyMuted),
        Center(
          child: Btn(
            'Open-source licences',
            kind: BtnKind.link,
            color: T.muted,
            onTap: () => showLicensePage(context: context, applicationName: 'Fitted', applicationVersion: '1.0'),
          ),
        ),
      ],
    );
  }

  void _moneySheet() => showFSheet(
    context,
    (c) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('How we make money', style: T.h2),
        const SizedBox(height: 14),
        const Text(
          'The app is free. When you tap Buy, we send you to the store with an affiliate link. If you buy, the store pays us a small commission. You pay the same price.',
          style: TextStyle(fontSize: 13, height: 1.5),
        ),
        const SizedBox(height: 12),
        const Text(
          'We only suggest pieces that go with clothes you already own, and we never suggest something you already have. Your photos and closet never leave your phone; the store only sees that you came from us.',
          style: TextStyle(fontSize: 13, height: 1.5),
        ),
        const SizedBox(height: 16),
        Btn('Got it', block: true, onTap: () => Navigator.pop(c)),
      ],
    ),
  );

  void _feedSheet(String feed) {
    final ctrl = TextEditingController(text: feed);
    showFSheet(
      context,
      (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Product feed', style: T.h2),
          const SizedBox(height: 10),
          Text(
            AppStore.defaultFeedUrl.isNotEmpty
                ? 'URL of a catalog JSON in the same format as the built-in one. Leave empty for the stores\' products, updated daily.'
                : 'URL of a catalog JSON in the same format as the built-in one. Leave empty to use the built-in sample.',
            style: T.smallMuted,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: 'https://…/catalog.json'),
          ),
          const SizedBox(height: 14),
          Btn(
            'Save',
            block: true,
            onTap: () async {
              final s = context.storeRead;
              s.setSetting('catalogUrl', ctrl.text.trim());
              Navigator.pop(c);
              final cat = await s.loadCatalog(force: true);
              if (mounted) context.toast(cat != null && s.catalogError.isEmpty ? 'Feed loaded' : 'Could not load that feed');
            },
          ),
        ],
      ),
    );
  }
}
