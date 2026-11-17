import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../logic/outfits.dart';
import '../logic/shop.dart';
import '../logic/weather.dart';
import '../models.dart';
import '../nav.dart';
import '../store/app_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'import.dart' show importQueue;

class Note {
  final String id, title, body, when, route;
  final IconData icon;
  final Tone tone;
  Note(this.id, this.title, this.body, this.when, this.icon, this.tone, this.route);
}

List<Note> notificationsFor(AppStore s) {
  final out = <Note>[];
  final c = s.catalog;
  if (c != null) {
    for (final w in s.wishlist.values) {
      final p = c.product(w.productId);
      if (p == null || !w.alert) continue;
      final o = bestOffer(p);
      if (o.price < w.savedPrice) {
        out.add(
          Note(
            'drop-${p.id}${o.price}',
            'Price drop: ${p.title}',
            'Now ${money(o.price)} at ${o.store}, down ${money(w.savedPrice - o.price)} since you saved it.',
            'Today',
            I.trend,
            Tone.ok,
            '/product/${p.id}',
          ),
        );
      }
    }
  }
  final tom = s.weather?.dayOf(addDays(todayISO(), 1));
  if (tom != null) {
    out.add(
      Note(
        'wx-${tom.date}',
        'Tomorrow will be ${tom.max.round()}°${tom.rain > 0.5 ? ' with rain' : ''}',
        'Plan an outfit that suits it.',
        'Today',
        I.sun,
        Tone.warn,
        'tab:planner',
      ),
    );
  }
  final arriving = s.items.where((i) => i.arriving).toList();
  if (arriving.isNotEmpty) {
    out.add(
      Note(
        'arr-${arriving.length}',
        '${plural(arriving.length, 'item')} on the way',
        'Add a photo when it arrives for a real cutout.',
        'Today',
        I.photo,
        Tone.accent,
        '/item/${arriving.first.id}',
      ),
    );
  }
  final sleeping = s.items.where((i) => s.idleDays(i) >= 90).toList();
  if (sleeping.isNotEmpty) {
    out.add(
      Note(
        'sleep-${sleeping.first.id}',
        'Your ${sleeping.first.name.toLowerCase()} misses you',
        'Not worn in 3 months${sleeping.length > 1 ? ', with ${sleeping.length - 1} more pieces' : ''}. Here are outfits with it.',
        'This week',
        I.moon,
        Tone.grey,
        '/builder?with=${sleeping.first.id}',
      ),
    );
  }
  if (c != null && s.pieces.length >= 2) {
    final looks = s.looksFor(s.occasions.take(1).toList()) ?? const <Look>[];
    if (looks.isNotEmpty) {
      final l = looks.first;
      out.add(
        Note(
          'look-${l.id}',
          'New look built on your closet',
          '“${l.title}” — you own ${l.owned.length} of ${l.outfit.pieces.length} pieces.',
          'This week',
          I.bag,
          Tone.accent,
          '/look?ids=${l.outfit.pieces.map((p) => p.key).join(',')}',
        ),
      );
    }
  }
  return out;
}

const _neutralNames = ['Black', 'Navy', 'Beige', 'White', 'Grey', 'Charcoal', 'Denim', 'Cream', 'Camel', 'Light grey', 'Brown', 'Olive'];

class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final items = s.items;
    final seen = s.setting<List<String>>('notifSeen', []);
    final unread = notificationsFor(s).where((n) => !seen.contains(n.id)).length;
    // colour mix
    final mixMap = <String, (String, double)>{};
    for (final it in items) {
      for (final c in it.colours) {
        final e = mixMap[c.name];
        mixMap[c.name] = (e?.$1 ?? c.hex, (e?.$2 ?? 0) + c.share);
      }
    }
    final total = mixMap.values.fold<double>(0, (a, b) => a + b.$2);
    final mix = mixMap.entries.map((e) => (e.key, e.value.$1, total > 0 ? e.value.$2 / total : 0.0)).toList()..sort((a, b) => b.$3.compareTo(a.$3));
    final top3 = mix.take(3).map((m) => m.$1.toLowerCase()).toList();
    final insight = mix.length < 2
        ? 'Add more clothes to see your colour mix.'
        : mix.take(3).every((m) => _neutralNames.contains(m.$1))
        ? 'Mostly ${top3.sublist(0, top3.length - 1).join(', ')} and ${top3.last} — easy to mix. One brighter piece would add more outfits than another dark one.'
        : 'Your closet leans ${top3.join(', ')}. Neutral bottoms make these easier to wear together.';
    final counts = s.wearCounts;
    final most = items.isEmpty ? null : items.reduce((a, b) => (counts[b.id] ?? 0) > (counts[a.id] ?? 0) ? b : a);
    final mostN = most == null ? 0 : (counts[most.id] ?? 0);
    final sleeping = items.where((i) => s.idleDays(i) >= 90).length;
    final name = s.name;
    return Screen(
      children: [
        Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: T.accent, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: Text((name.isEmpty ? 'Me' : name).substring(0, 1).toUpperCase(), style: T.d(22, color: Colors.white)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name.isEmpty ? 'Your profile' : name, style: T.d(24)),
                  Text('${plural(items.length, 'item')} · ${plural(s.outfits.length, 'saved outfit')}', style: T.smallMuted),
                ],
              ),
            ),
            IconBtn(
              I.bell,
              label: 'Notifications${unread > 0 ? ', $unread new' : ''}',
              onTap: () => context.go('/notifications'),
              badge: unread > 0
                  ? Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(color: T.accent, shape: BoxShape.circle),
                    )
                  : null,
            ),
            const SizedBox(width: 8),
            IconBtn(I.gear, label: 'Settings', onTap: () => context.go('/settings')),
          ],
        ),
        FCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text('Your colours', style: T.b15),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text('by share of your clothes', style: T.tinyMuted, textAlign: TextAlign.end, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Semantics(
                label: mix.take(6).map((m) => '${m.$1} ${(m.$3 * 100).round()}%').join(', '),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: SizedBox(
                    height: 14,
                    child: Row(
                      children: [
                        for (final (i, m) in mix.take(8).indexed) ...[
                          if (i > 0) const SizedBox(width: 2),
                          Expanded(
                            flex: (m.$3 * 1000).round().clamp(1, 1000),
                            // a hairline keeps black visible on the dark card, and white on the light one
                            child: Container(
                              decoration: BoxDecoration(
                                color: hexColor(m.$2),
                                border: T.dark
                                    ? Border.all(color: const Color(0x40FFFFFF), width: 0.5)
                                    : (hexColor(m.$2).computeLuminance() > 0.8 ? Border.all(color: T.border, width: 0.5) : null),
                              ),
                            ),
                          ),
                        ],
                        if (mix.isEmpty) Expanded(child: Container(color: T.line)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(insight, style: T.small.copyWith(color: T.ink2, height: 1.45)),
            ],
          ),
        ),
        const _WearHistory(),
        const _ClosetValue(),
        if (items.isNotEmpty)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: FCard(
                  onTap: () => most != null ? context.go('/item/${most.id}') : openTab(context, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Most worn', style: T.tinyMuted.copyWith(fontWeight: FontWeight.w500)),
                      Text(most != null && mostN > 0 ? most.name : '—', style: T.d(18), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        most != null && mostN > 0
                            ? '${plural(mostN, 'time')}${most.price != null ? ' · ${money(most.price! / mostN)} per wear' : ''}'
                            : 'Log what you wear',
                        style: T.tinyMuted,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FCard(
                  color: sleeping == 0 ? T.okSoft : T.warnSoft,
                  onTap: () => context.go('/search'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sleeping == 0 ? 'All in rotation' : 'Sleeping',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: sleeping == 0 ? T.okInk : T.warnInk),
                      ),
                      Text(sleeping == 0 ? 'Nothing idle' : plural(sleeping, 'item'), style: T.d(18), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        sleeping == 0 ? 'every piece worn or new' : 'not worn in 90 days',
                        style: TextStyle(fontSize: 12, color: sleeping == 0 ? T.okInk : T.warnInk),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        if (_versatile(s) case (final v, final n))
          FCard(
            onTap: () => context.go('/builder?with=${v.key}'),
            child: Row(
              children: [
                Tile(
                  width: 56,
                  height: 64,
                  radius: 14,
                  color: tileBg(v.item),
                  child: PieceArt(piece: v, size: 44),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Most versatile', style: T.tinyMuted.copyWith(fontWeight: FontWeight.w500)),
                      Text(v.name, style: T.b15, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text('Goes with $n of your other pieces', style: T.tinyMuted),
                    ],
                  ),
                ),
                Icon(I.chevron, color: T.hint),
              ],
            ),
          ),
        ListGroup([
          ListRow(icon: I.heart, title: 'Wishlist & price alerts', chevron: true, onTap: () => context.go('/wishlist')),
          ListRow(icon: I.layers, title: 'Saved outfits', chevron: true, onTap: () => openTab(context, 1, view: 2)),
          ListRow(icon: I.lock, title: 'Privacy & settings', chevron: true, onTap: () => context.go('/settings')),
        ]),
      ],
    );
  }
}

/// The most versatile piece, worked out once per closet change (it compares every pair).
int _versatileFor = -1;
(Piece, int)? _versatileCache;
(Piece, int)? _versatile(AppStore s) {
  if (_versatileFor != s.version) {
    _versatileCache = mostVersatile(s.pieces);
    _versatileFor = s.version;
  }
  return _versatileCache;
}

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final notes = notificationsFor(s);
    final seen = s.setting<List<String>>('notifSeen', []);
    final tones = {Tone.ok: (T.okSoft, T.okInk), Tone.warn: (T.warnSoft, T.warnInk), Tone.accent: (T.accentSoft, T.accentText), Tone.grey: (T.fill, T.ink2)};
    return Screen(
      gap: 8,
      children: [
        Row(
          children: [
            const BackBtn(),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Notifications',
                style: TextStyle(fontFamily: T.display, fontSize: 26, fontWeight: FontWeight.w700),
              ),
            ),
            IconBtn(Icons.done_all_rounded, label: 'Mark all read', onTap: () => s.setSetting('notifSeen', {...seen, ...notes.map((n) => n.id)}.toList())),
          ],
        ),
        const SizedBox(height: 8),
        if (notes.isEmpty) const EmptyState(icon: I.bell, text: 'Nothing new. Price drops, weather changes and forgotten pieces show up here.'),
        for (final n in notes)
          Builder(
            builder: (context) {
              final unread = !seen.contains(n.id);
              final tone = tones[n.tone]!;
              return FCard(
                radius: 18,
                padding: const EdgeInsets.all(12),
                color: unread ? T.card : T.readBg,
                border: Border.all(color: unread ? T.card : T.line2),
                onTap: () {
                  s.setSetting('notifSeen', {...seen, n.id}.toList());
                  if (n.route == 'tab:planner') {
                    // straight to tomorrow's picker, if tomorrow isn't planned yet
                    final tomorrow = addDays(todayISO(), 1);
                    if (!s.plans.containsKey(tomorrow)) planDayRequest.value = tomorrow;
                    openTab(context, 1, view: 1);
                  } else {
                    context.go(n.route);
                  }
                },
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(color: tone.$1, borderRadius: BorderRadius.circular(14)),
                      child: Icon(n.icon, color: tone.$2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(n.title, style: T.b14),
                          const SizedBox(height: 3),
                          Text(n.body, style: T.small.copyWith(color: T.greyPillInk)),
                          const SizedBox(height: 3),
                          Text(n.when, style: TextStyle(fontSize: 12, color: T.muted)),
                        ],
                      ),
                    ),
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: unread ? T.accent : Colors.transparent),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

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
            ListRow(title: 'Product feed', subtitle: feed.isEmpty ? 'Built-in sample catalog' : feed, chevron: true, onTap: () => _feedSheet(feed)),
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
            const ListRow(title: 'Cutout models', subtitle: 'Built into the app (about 130 MB) — work offline, nothing uploaded'),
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
          Text('URL of a catalog JSON in the same format as the built-in one. Leave empty to use the built-in sample.', style: T.smallMuted),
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

/// Last five weeks of logged outfits, as a small calendar, with streak and monthly count.
const _wdNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _moNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _dayName(String d) {
  if (d == todayISO()) return 'Today';
  if (d == addDays(todayISO(), -1)) return 'Yesterday';
  final x = parseISO(d);
  return '${_wdNames[x.weekday - 1]} ${x.day} ${_moNames[x.month - 1]}';
}

/// What was worn on a logged day: the pieces, why they work, or take the day off the log.
void _showDay(BuildContext context, AppStore s, String d) {
  final log = s.wearOn(d);
  if (log == null) return;
  final ids = List<String>.of(log.itemIds);
  final pieces = s.resolve(ids);
  final complete = pieces.any((p) => p.category == Category.top || p.category == Category.dress);
  showFSheet(
    context,
    (c) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_dayName(d), style: T.h2),
        const SizedBox(height: 4),
        Text(pieces.isEmpty ? 'Those pieces are no longer in your closet.' : pieces.map((p) => p.name).join(' · '), style: T.smallMuted),
        if (pieces.isNotEmpty) ...[const SizedBox(height: 14), Collage(pieces: pieces, height: 200)],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Btn(
                'Remove',
                kind: BtnKind.ghost,
                block: true,
                onTap: () {
                  Navigator.pop(c);
                  final saved = WearLog(log.id, log.date, List.of(log.itemIds));
                  s.unlogWear(ids, d);
                  context.toast(
                    'Taken off the log for ${const {'Today', 'Yesterday'}.contains(_dayName(d)) ? _dayName(d).toLowerCase() : _dayName(d)}',
                    undo: () => s.restoreWear(saved),
                  );
                },
              ),
            ),
            if (complete) ...[
              const SizedBox(width: 10),
              Expanded(
                child: Btn(
                  'Why it worked',
                  block: true,
                  onTap: () {
                    Navigator.pop(c);
                    context.go('/why?ids=${pieces.map((p) => p.key).join(',')}');
                  },
                ),
              ),
            ],
          ],
        ),
      ],
    ),
  );
}

class _WearHistory extends StatelessWidget {
  const _WearHistory();
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final today = todayISO();
    final perDay = <String, int>{for (final w in s.wears) w.date: w.itemIds.length};
    // grid starts on the Monday four weeks before this week's Monday
    final start = addDays(today, -(parseISO(today).weekday - 1) - 28);
    final month = today.substring(0, 7);
    final thisMonth = s.wears.where((w) => w.date.startsWith(month)).length;
    var streak = 0;
    // a streak isn't broken until today ends without a log
    for (var d = perDay.containsKey(today) ? today : addDays(today, -1); perDay.containsKey(d); d = addDays(d, -1)) {
      streak++;
    }
    return FCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('What you wore', style: T.b15)),
              Text(streak > 1 ? '$streak-day streak' : 'last 5 weeks', style: T.tinyMuted),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Center(child: Text(d, style: T.tinyMuted.copyWith(fontSize: 11))),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var w = 0; w < 5; w++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  for (var k = 0; k < 7; k++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final d = addDays(start, w * 7 + k);
                          final n = perDay[d] ?? 0;
                          final future = d.compareTo(today) > 0;
                          final cell = AspectRatio(
                            aspectRatio: 1.6,
                            child: Container(
                              decoration: BoxDecoration(
                                color: future ? Colors.transparent : (n == 0 ? T.bg : (n < 3 ? const Color(0xFFB9AEFF) : T.accent)),
                                borderRadius: BorderRadius.circular(6),
                                border: d == today ? Border.all(color: T.ink, width: 1.5) : null,
                              ),
                            ),
                          );
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: n == 0 ? cell : Pressable(label: 'What you wore on ${_dayName(d)}', onTap: () => _showDay(context, s, d), child: cell),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Text(
            thisMonth == 0 ? 'Log what you wear to see your habits here.' : '${plural(thisMonth, 'outfit')} logged this month.',
            style: T.small.copyWith(color: T.ink2),
          ),
        ],
      ),
    );
  }
}

/// What the closet cost, what each wear costs, and what is sitting unworn.
class _ClosetValue extends StatelessWidget {
  const _ClosetValue();
  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final priced = s.items.where((i) => (i.price ?? 0) > 0).toList();
    if (priced.isEmpty) return const SizedBox.shrink();
    final counts = s.wearCounts;
    final total = priced.fold<int>(0, (a, i) => a + i.price!);
    final wears = priced.fold<int>(0, (a, i) => a + (counts[i.id] ?? 0));
    final unworn = priced.where((i) => (counts[i.id] ?? 0) == 0).toList();
    final unwornValue = unworn.fold<int>(0, (a, i) => a + i.price!);
    Widget stat(String v, String l) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(v, style: T.d(18)),
          ),
          Text(l, style: T.tinyMuted),
        ],
      ),
    );
    return FCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Closet value', style: T.b15),
              const SizedBox(width: 12),
              Expanded(
                child: Text('${plural(priced.length, 'piece')} with a price', style: T.tinyMuted, textAlign: TextAlign.end),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              stat(money(total), 'paid in all'),
              stat(wears == 0 ? '—' : money(total / wears), 'per wear so far'),
              stat(money(unwornValue), 'never worn'),
            ],
          ),
          if (unworn.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '${unworn.length == 1 ? 'One piece hasn’t' : '${unworn.length} pieces haven’t'} been worn yet — wearing ${unworn.length == 1 ? 'it' : 'them'} brings the cost per wear down fastest.',
              style: T.small.copyWith(color: T.ink2),
            ),
          ],
        ],
      ),
    );
  }
}
