part of '../outfits.dart';

// The week planner: plan my week, a day's picker, trips and later plans.

class PlannerView extends StatefulWidget {
  final Widget header;
  const PlannerView({super.key, required this.header});
  @override
  State<PlannerView> createState() => _PlannerViewState();
}

class _PlannerViewState extends State<PlannerView> {
  String sel = todayISO();

  @override
  void initState() {
    super.initState();
    planDayRequest.addListener(_openRequested);
    _openRequested();
  }

  @override
  void dispose() {
    planDayRequest.removeListener(_openRequested);
    super.dispose();
  }

  /// Open the picker for a day another screen asked for — once navigation has settled and the
  /// planner's page is the one on top (a request made from Notifications waits for it to close).
  void _openRequested([int tries = 0]) {
    if (planDayRequest.value == null || !mounted) return;
    // (never look up the route from initState: wait a frame first)
    final onTop = tries > 0 && ModalRoute.of(context)?.isCurrent == true && shellTab.value == 1 && outfitsView.value == 1;
    if (!onTop) {
      if (tries < 20) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _openRequested(tries + 1));
        WidgetsBinding.instance.scheduleFrame(); // a post-frame callback alone doesn't bring a frame
      }
      return;
    }
    final d = planDayRequest.value!;
    planDayRequest.value = null;
    final s = context.storeRead, ctx = s.outfitContext;
    setState(() => sel = d);
    final label = d == addDays(todayISO(), 1) ? 'Tomorrow' : _wdLong[parseISO(d).weekday - 1];
    _pick(context, s, d, label, s.weather?.dayOf(d)?.max ?? ctx.temp, ctx.occasion);
  }

  /// Fill the open days of the coming week; days already planned or worn are left alone.
  bool _planning = false;

  Future<void> _planWeek(BuildContext context, AppStore s) async {
    if (_planning) return;
    final today = todayISO();
    final base = s.outfitContext;
    final work = s.occasions.where((o) => o != 'Weekend').firstOrNull ?? base.occasion;
    final days = [for (var k = 0; k < 7; k++) addDays(today, k)];
    final fixed = <int, List<String>>{
      for (var k = 0; k < 7; k++)
        if (s.wearOn(days[k]) != null) k: s.wearOn(days[k])!.itemIds else if (s.plans.containsKey(days[k])) k: s.plans[days[k]]!.itemIds,
    };
    if (fixed.length == 7) {
      context.toast('This week is already planned');
      return;
    }
    final ctxs = [
      for (final d in days)
        base.copyWith(
          temp: s.weather?.dayOf(d)?.max ?? base.temp,
          rain: s.weather?.dayOf(d)?.rain ?? 0,
          occasion: parseISO(d).weekday >= 6 && s.occasions.contains('Weekend') ? 'Weekend' : work,
        ),
    ];
    // worked out off the main thread so the screen stays smooth on big closets
    setState(() => _planning = true);
    final avail = s.available;
    final List<ScoredOutfit?> week;
    try {
      week = await _planWeekInBackground(avail, ctxs, fixed);
    } finally {
      if (mounted) setState(() => _planning = false);
    }
    if (!context.mounted) return;
    final free = days;
    final added = <String>[];
    for (var i = 0; i < free.length; i++) {
      final o = week[i];
      // a day planned or worn while this was working out is left as it is
      if (o == null || s.plans.containsKey(free[i]) || s.wearOn(free[i]) != null || isHiddenOutfit(s.hiddenOutfits, o.pieces)) continue;
      s.setPlan(Plan(free[i], o.pieces.map((p) => p.key).toList(), ctxs[i].occasion));
      added.add(free[i]);
    }
    if (added.isEmpty) {
      context.toast('Add a few more clothes to plan the week');
      return;
    }
    context.toast(
      'Planned ${plural(added.length, 'day')}',
      undo: () {
        for (final d in added) {
          s.clearPlan(d);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final ctx = s.outfitContext;
    final today = todayISO();
    final days = List.generate(7, (k) => addDays(today, k));
    double temp(String d) => s.weather?.dayOf(d)?.max ?? ctx.temp;
    String label(String d) => d == today ? 'Today' : (d == addDays(today, 1) ? 'Tomorrow' : _wdLong[parseISO(d).weekday - 1]);
    final later = s.plans.keys.where((d) => d.compareTo(days.last) > 0).toList()..sort();
    String laterLabel(String d) {
      final x = parseISO(d);
      return '${_wd[x.weekday - 1]} ${x.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][x.month - 1]}';
    }

    return Screen(
      children: [
        widget.header,
        Row(
          children: [
            Expanded(
              child: Btn(
                _planning ? 'Planning…' : 'Plan my week',
                small: true,
                icon: Icons.auto_awesome_outlined,
                onTap: _planning ? null : () => _planWeek(context, s),
              ),
            ),
          ],
        ),
        FCard(
          radius: 18,
          color: T.accentSoft,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => context.go('/trip'),
          child: Row(
            children: [
              Icon(Icons.luggage_outlined, color: T.accentInk),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pack for a trip',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: T.accentInk),
                    ),
                    Text('Fewest pieces, a new outfit every day', style: TextStyle(fontSize: 12, color: T.accentText)),
                  ],
                ),
              ),
              Icon(I.chevron, color: T.accentText),
            ],
          ),
        ),
        Row(
          children: [
            for (final (k, d) in days.indexed) ...[
              if (k > 0) const SizedBox(width: 4),
              Expanded(
                child: Pressable(
                  selected: d == sel,
                  onTap: () => setState(() => sel = d),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 82),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(color: d == sel ? T.primary : T.card, borderRadius: BorderRadius.circular(16)),
                    child: DefaultTextStyle(
                      style: TextStyle(color: d == sel ? T.onPrimary : T.ink, fontFamily: T.body),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Opacity(
                            opacity: 0.75,
                            child: Text(_wd[parseISO(d).weekday - 1], style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                          Text('${int.parse(d.substring(8))}', style: T.d(17, color: d == sel ? T.onPrimary : T.ink)),
                          Opacity(
                            opacity: 0.75,
                            child: (s.weather?.dayOf(d)?.rain ?? 0) > 0.5
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.umbrella_outlined, size: 11, color: d == sel ? T.onPrimary : T.ink),
                                      Text('${temp(d).round()}°', style: const TextStyle(fontSize: 12)),
                                    ],
                                  )
                                : Text('${temp(d).round()}°', style: const TextStyle(fontSize: 12)),
                          ),
                          const SizedBox(height: 2),
                          Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: (s.plans.containsKey(d) || s.wearOn(d) != null) ? (d == sel ? T.onPrimary : T.accent) : Colors.transparent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        for (final d in days) _dayRow(context, s, d, label(d), temp(d), ctx),
        // plans further ahead (a trip next month) are listed too
        if (later.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text('Later', style: T.h3),
          ),
          for (final d in later) _dayRow(context, s, d, laterLabel(d), temp(d), ctx),
        ],
      ],
    );
  }

  Widget _dayRow(BuildContext context, AppStore s, String d, String label, double t, OutfitContext ctx) {
    final plan = s.plans[d];
    final worn = s.wearOn(d);
    final ps = s.resolve(worn?.itemIds ?? plan?.itemIds ?? []);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
      decoration: BoxDecoration(
        color: ps.isNotEmpty ? T.card : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: d == sel ? T.accent : (ps.isNotEmpty ? T.card : T.borderStrong), width: d == sel ? 2 : 1.5),
      ),
      child: Row(
        children: [
          Tile(
            width: 64,
            height: 64,
            radius: 14,
            color: ps.isNotEmpty ? tint(ps.first.colour.hex) : T.card,
            onTap: () {
              setState(() => sel = d);
              _pick(context, s, d, label, t, plan?.occasion ?? ctx.occasion);
            },
            child: ps.isNotEmpty
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final p in ps.where((p) => p.category != Category.shoes && p.category != Category.accessory).take(2)) PieceArt(piece: p, size: 30),
                    ],
                  )
                : Icon(I.plus, color: T.muted),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$label · ${t.round()}°', style: T.tinyMuted.copyWith(fontWeight: FontWeight.w600)),
                Text(plan?.occasion ?? (worn != null ? 'Worn' : 'Nothing planned'), style: T.b15),
                Text(
                  ps.isNotEmpty ? ps.map((p) => p.name).join(' · ') : 'Tap + to get a pick for that day',
                  style: T.tinyMuted,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Pill(worn != null ? 'Worn' : (plan != null ? 'Planned' : 'Plan'), tone: worn != null ? Tone.ok : (plan != null ? Tone.accent : Tone.grey)),
        ],
      ),
    );
  }

  void _pick(BuildContext context, AppStore s, String d, String label, double t, String initialOcc) {
    var occ = initialOcc;
    showFSheet(
      context,
      (c) => StatefulBuilder(
        builder: (c, set) {
          final ctx = s.outfitContext.copyWith(occasion: occ, temp: t, rain: s.weather?.dayOf(d)?.rain ?? 0);
          final hidden = s.hiddenOutfits;
          final options = generate(s.available, ctx, 12).where((o) => !isHiddenOutfit(hidden, o.pieces)).take(6).toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('$label · ${t.round()}°', style: T.h2),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final x in {...s.occasions, ...occasionsAll.take(4)}) FChip(x, on: occ == x, onTap: () => set(() => occ = x)),
                ],
              ),
              const SizedBox(height: 14),
              if (options.isEmpty) Text('Add more clothes to get picks.', style: T.smallMuted),
              for (final o in options.take(4)) ...[
                FCard(
                  border: Border.all(color: T.line),
                  onTap: () {
                    s.setPlan(Plan(d, o.pieces.map((p) => p.key).toList(), occ));
                    Navigator.pop(c);
                    context.toast('Planned for ${label.toLowerCase()}');
                  },
                  child: Row(
                    children: [
                      SizedBox(width: 110, child: Collage(pieces: o.pieces, height: 92)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(o.pieces.map((p) => p.name).join(' · '), style: T.small.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(o.reasons.first.text, style: T.tinyMuted),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (s.plans.containsKey(d) && d == todayISO()) ...[
                Btn(
                  'Wear today’s plan',
                  block: true,
                  onTap: () {
                    final ids = s.plans[d]!.itemIds.where((k) => !k.startsWith('p:')).toList();
                    Navigator.pop(c);
                    logOutfit(context, s, s.resolve(ids));
                  },
                ),
                const SizedBox(height: 10),
              ],
              if (s.plans.containsKey(d))
                Btn(
                  'Clear this day',
                  kind: BtnKind.ghost,
                  block: true,
                  onTap: () {
                    s.clearPlan(d);
                    Navigator.pop(c);
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}
