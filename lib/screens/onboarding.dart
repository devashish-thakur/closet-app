import 'dart:async';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../logic/outfits.dart';
import '../logic/shop.dart';
import '../logic/weather.dart';
import '../models.dart';
import '../nav.dart';
import '../store/app_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class Welcome extends StatelessWidget {
  const Welcome({super.key});

  static const _collage = [
    ('polo', Category.top, '#23304f', 30.0, 70.0, -6.0),
    ('jacket', Category.outer, '#cdbb9c', 200.0, 50.0, 5.0),
    ('dress', Category.dress, '#b5562f', 62.0, 262.0, 4.0),
    ('jeans', Category.bottom, '#4c6a92', 212.0, 238.0, -4.0),
  ];

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final topH = math.min(470.0, h * 0.46);
    final k = topH / 470;
    return Scaffold(
      backgroundColor: T.inverse,
      body: Column(
        children: [
          SizedBox(
            height: topH,
            child: LayoutBuilder(
              builder: (context, c) {
                final cx = c.maxWidth / 2;
                return Stack(
                  children: [
                    for (final t in _collage)
                      Positioned(
                        left: cx - 195 * k + t.$4 * k,
                        top: t.$5 * k + MediaQuery.of(context).padding.top * 0.5,
                        child: Transform.rotate(
                          angle: t.$6 * math.pi / 180,
                          child: Tile(
                            width: 140 * k,
                            height: 168 * k,
                            radius: 28,
                            color: tint(t.$3, 0.82),
                            child: Silhouette(style: t.$1, category: t.$2, hex: t.$3, size: 112 * k),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: T.card,
                borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
              ),
              padding: EdgeInsets.fromLTRB(24, 30, 24, 24 + MediaQuery.of(context).padding.bottom),
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Your whole closet, from photos you already have', style: T.h1),
                          const SizedBox(height: 14),
                          Text(
                            'Pick a few outfit photos. Every piece is cut out on your phone, and you can see any outfit on you before you wear or buy it — private, and free.',
                            style: TextStyle(fontSize: 15, color: T.muted, height: 1.5),
                          ),
                          const Spacer(),
                          Btn('Choose photos', block: true, onTap: () => context.go('/setup?next=import')),
                          const SizedBox(height: 12),
                          Btn('Add items one by one', block: true, kind: BtnKind.ghost, onTap: () => context.go('/setup?next=scan')),
                          const SizedBox(height: 4),
                          Btn(
                            'Explore with sample clothes',
                            kind: BtnKind.link,
                            onTap: () async {
                              final s = context.storeRead;
                              final n = await seedSample(s);
                              if (!context.mounted) return;
                              if (n == 0) {
                                context.toast('Could not load the sample clothes — add your own photos instead');
                                return;
                              }
                              s.setSetting('onboarded', true);
                              context.toast('Sample closet added — replace it with your own photos any time');
                              goHome(context);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class Setup extends StatefulWidget {
  final String next;
  const Setup({super.key, required this.next});
  @override
  State<Setup> createState() => _SetupState();
}

class _SetupState extends State<Setup> {
  final city = TextEditingController();
  late final TextEditingController name;

  @override
  void dispose() {
    city.dispose();
    name.dispose();
    super.dispose();
  }

  bool busy = false;

  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: context.storeRead.name);
  }

  void _finish() {
    final s = context.storeRead;
    s.setSetting('name', name.text.trim());
    s.setSetting('onboarded', true);
    if (widget.next == 'back') {
      Navigator.of(context).pop();
      return;
    }
    goHome(context);
    navigatorKey.currentState!.pushNamed(widget.next == 'scan' ? '/scan' : '/import?pick=1');
  }

  Future<void> _locate() async {
    setState(() => busy = true);
    try {
      context.storeRead.setSetting('place', (await placeFromDevice()).toJson());
    } catch (_) {
      if (mounted) context.toast('Location is off — type your city instead');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _searchCity() async {
    if (city.text.trim().isEmpty) return;
    setState(() => busy = true);
    try {
      final p = await findPlace(city.text.trim());
      if (!mounted) return;
      if (p != null) {
        context.storeRead.setSetting('place', p.toJson());
      } else {
        context.toast('City not found');
      }
    } catch (_) {
      if (mounted) context.toast('Could not look that up — check your connection');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final occ = s.occasions;
    final sizes = s.setting<Map<String, String>>('sizes', {'top': 'M', 'waist': '32', 'shoes': 'UK 9'});
    final budget = s.setting<int>('budget', 1);
    final stores = s.setting<List<String>>('stores', []);
    final place = Place.fromJson(s.settings['place']);
    List<String> toggle(List<String> a, String v) => a.contains(v) ? a.where((x) => x != v).toList() : [...a, v];
    return Screen(
      bg: T.card,
      bottom: ActionBar(
        children: [Expanded(child: Btn('Continue', block: true, onTap: _finish))],
      ),
      children: [
        Row(
          children: [
            const BackBtn(),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(
                        child: Container(
                          height: 5,
                          decoration: BoxDecoration(color: i < 2 ? T.accent : T.line, borderRadius: BorderRadius.circular(3)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Btn('Skip', kind: BtnKind.link, color: T.muted, onTap: _finish),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Make it yours',
              style: TextStyle(fontFamily: T.display, fontSize: 28, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 6),
            Text('Used to pick outfits and to show only things that fit you.', style: T.smallMuted),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FieldLabel('Your first name'),
            TextField(
              controller: name,
              decoration: const InputDecoration(hintText: 'Optional'),
              autofillHints: const [AutofillHints.givenName],
              onChanged: (v) => s.setSetting('name', v.trim()),
            ),
          ],
        ),
        _section(
          'What do you dress for?',
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final o in occasionsAll) FChip(o, on: occ.contains(o), onTap: () => s.setSetting('occasions', toggle(occ, o)))],
          ),
        ),
        _section(
          'Your sizes',
          Row(
            children: [
              for (final (i, e) in [
                ('top', 'Tops', ['XS', 'S', 'M', 'L', 'XL', 'XXL']),
                ('waist', 'Waist', ['26', '28', '30', '32', '34', '36', '38']),
                ('shoes', 'Shoes', ['UK 5', 'UK 6', 'UK 7', 'UK 8', 'UK 9', 'UK 10', 'UK 11']),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FieldLabel(e.$2),
                      Select<String>(
                        value: sizes[e.$1] ?? e.$3[2],
                        values: e.$3,
                        label: (v) => v,
                        onChanged: (v) => s.setSetting('sizes', {...sizes, e.$1: v}),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        _section(
          'Usual spend per piece',
          Seg(
            options: ['Under ${money(1000)}', '${money(1000)}–${money(3000).replaceAll(RegExp('[^0-9,]'), '')}', '${money(3000)}+'],
            index: budget,
            onChanged: (i) => s.setSetting('budget', i),
          ),
        ),
        _section(
          'Stores you like',
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final st in s.catalog?.stores.keys ?? const <String>[])
                FChip(st, on: stores.contains(st), onTap: () => s.setSetting('stores', toggle(stores, st))),
              FChip('Any store', on: stores.isEmpty, onTap: () => s.setSetting('stores', <String>[])),
            ],
          ),
        ),
        _section(
          'Weather for outfit picks',
          place != null
              ? Banner2(
                  place.name,
                  icon: I.pin,
                  trailing: Btn('Change', kind: BtnKind.link, onTap: () => s.setSetting('place', null)),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Btn('Use my location', kind: BtnKind.ghost, small: true, icon: I.pin, onTap: busy ? null : _locate),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: city,
                            decoration: const InputDecoration(hintText: 'or type your city'),
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) => _searchCity(),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Btn('Set', small: true, onTap: busy ? null : _searchCity),
                      ],
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _section(String title, Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: T.h3),
      const SizedBox(height: 10),
      child,
    ],
  );
}

/// A small closet made from catalog products, so the app can be explored before adding photos.
/// Fills the closet with sample pieces from the catalog; returns how many were added.
Future<int> seedSample(AppStore s) async {
  // (the shop's own feed may be real products: the sample pieces are the built-in sample's)
  final Catalog c;
  try {
    c = await s.sampleCatalog();
  } catch (_) {
    return 0;
  }
  unawaited(s.loadCatalog()); // the shop's feed, for the looks built on these pieces
  const pick = ['p005', 'p007', 'p002', 'p015', 'p018', 'p024', 'p028', 'p033', 'p038', 'p040', 'p013', 'p021', 'p044'];
  final items = <Item>[];
  var t = DateTime.now().millisecondsSinceEpoch;
  for (final id in pick) {
    final p = c.product(id);
    if (p == null) continue;
    final col = colourOf(name: p.colourName, hex: p.colourHex);
    items.add(
      Item(
        id: uid(),
        createdAt: t--,
        name: p.title,
        category: p.category,
        style: p.style,
        colours: [colourInfoOf(col)],
        occasions: List.of(p.occasions),
        warmth: p.warmth,
        price: p.offers.first.price,
        source: 'manual',
        notes: ['sample item'],
      ),
    );
  }
  s.putItems(items);
  if (items.length >= 5) {
    final today = todayISO();
    s.logWear([items[0].id, items[4].id], addDays(today, -1));
    s.logWear([items[1].id, items[3].id], addDays(today, -3));
    s.logWear([items[2].id, items[3].id], addDays(today, -8));
  }
  return items.length;
}
