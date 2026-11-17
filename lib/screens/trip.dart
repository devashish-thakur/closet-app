import 'package:material_ui/material_ui.dart';

import '../logic/outfits.dart';
import '../models.dart';
import '../nav.dart';
import '../store/app_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// Pack for a trip: the fewest pieces that make a different outfit every day.
class TripScreen extends StatefulWidget {
  const TripScreen({super.key});
  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  int days = 4;
  String occasion = 'Travel';
  double? temp; // the slider, live
  String _planKey = '';
  TripPlan? _plan;
  double? planTemp; // what the plan uses (set when the slider is let go, so dragging stays smooth)
  String? leave; // first day away (ISO); tomorrow unless picked

  static const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String _label(String iso) {
    if (iso == addDays(todayISO(), 1)) return 'Tomorrow';
    if (iso == todayISO()) return 'Today';
    final d = parseISO(iso);
    return '${_wd[d.weekday - 1]} ${d.day} ${_mo[d.month - 1]}';
  }

  Future<void> _pickLeave(String current) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: parseISO(current),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Leaving on',
    );
    if (d != null) setState(() => leave = todayISO(d));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final t = temp ?? s.outfitContext.temp;
    final ctx = s.outfitContext.copyWith(occasion: occasion, temp: planTemp ?? s.outfitContext.temp, rain: 0);
    final key = '${s.version}|$days|$occasion|${ctx.temp}';
    if (key != _planKey) {
      _plan = planTrip(s.available, ctx, days);
      _planKey = key;
    }
    final plan = _plan!;
    final start = leave ?? addDays(todayISO(), 1);
    return Screen(
      bottom: plan.days.isEmpty
          ? null
          : ActionBar(
              children: [
                Expanded(
                  child: Btn(
                    'Add ${plural(plan.days.length, 'day')} to my planner',
                    block: true,
                    onTap: () async {
                      final days = [for (var d = 0; d < plan.days.length; d++) addDays(start, d)];
                      final before = {for (final d in days) d: s.plans[d]};
                      final taken = before.values.whereType<Plan>().length;
                      if (taken > 0 &&
                          !await confirm(
                            context,
                            'Replace ${plural(taken, 'planned day')}?',
                            'The trip outfits take the place of what you planned for those days.',
                            ok: 'Replace',
                          )) {
                        return;
                      }
                      for (var i = 0; i < days.length; i++) {
                        s.setPlan(Plan(days[i], plan.days[i].pieces.map((p) => p.key).toList(), occasion));
                      }
                      if (!context.mounted) return;
                      context.toast(
                        'Planned from ${start == addDays(todayISO(), 1) || start == todayISO() ? _label(start).toLowerCase() : _label(start)}',
                        undo: () {
                          for (final e in before.entries) {
                            e.value == null ? s.clearPlan(e.key) : s.setPlan(e.value!);
                          }
                        },
                      );
                      openTab(context, 1, view: 1);
                    },
                  ),
                ),
              ],
            ),
      children: [
        Row(
          children: [
            const BackBtn(),
            const SizedBox(width: 12),
            Expanded(child: Text('Pack for a trip', style: T.h2)),
          ],
        ),
        FCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Leaving', style: T.b15)),
                  Btn(_label(start), small: true, kind: BtnKind.ghost, icon: Icons.event_outlined, onTap: () => _pickLeave(start)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: Text('Days away', style: T.b15)),
                  IconBtn(Icons.remove_rounded, label: 'Fewer days', size: 38, onTap: days > 1 ? () => setState(() => days--) : null),
                  SizedBox(
                    width: 44,
                    child: Text('$days', textAlign: TextAlign.center, style: T.d(22)),
                  ),
                  IconBtn(Icons.add_rounded, label: 'More days', size: 38, onTap: days < 14 ? () => setState(() => days++) : null),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: Text('Weather there', style: T.b15)),
                  Text('${t.round()}°', style: T.d(18)),
                ],
              ),
              Slider(
                value: t.clamp(-5, 45),
                min: -5,
                max: 45,
                divisions: 50,
                label: '${t.round()}°',
                onChanged: (v) => setState(() => temp = v),
                onChangeEnd: (v) => setState(() => planTemp = v),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final o in {'Travel', ...s.occasions, 'Casual'}) FChip(o, on: occasion == o, onTap: () => setState(() => occasion = o)),
                ],
              ),
            ],
          ),
        ),
        if (plan.days.isEmpty)
          const EmptyState(icon: I.bag, text: 'Add a few tops and bottoms (or dresses) to plan a trip.')
        else ...[
          FCard(
            color: T.inverse,
            child: Row(
              children: [
                Text('${plan.pack.length}', style: T.d(34, color: Colors.white)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'pieces make ${plural(plan.days.length, 'outfit')} — ${plural(plan.days.map((o) => o.pieces.map((p) => p.key).join()).toSet().length, 'different look')}',
                    style: TextStyle(color: T.onDark, fontSize: 14, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
          Text('Your bag', style: T.h3),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final p in plan.pack)
                SizedBox(
                  width: 76,
                  child: Column(
                    children: [
                      Tile(
                        width: 76,
                        height: 76,
                        radius: 16,
                        color: tint(p.colour.hex),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: PieceArt(piece: p, size: 52),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(p.name, style: T.tinyMuted, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
            ],
          ),
          Text('Day by day', style: T.h3),
          for (final (d, o) in plan.days.indexed)
            FadeIn(
              index: d,
              child: FCard(
                padding: const EdgeInsets.all(10),
                onTap: () => context.go('/why?ids=${o.pieces.map((p) => p.key).join(',')}'),
                child: Row(
                  children: [
                    SizedBox(width: 110, child: Collage(pieces: o.pieces, height: 92)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Day ${d + 1} · ${_label(addDays(start, d))}', style: T.tinyMuted.copyWith(fontWeight: FontWeight.w600)),
                          Text(
                            o.pieces.map((p) => p.name).join(' · '),
                            style: T.small.copyWith(fontWeight: FontWeight.w600),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(relationLabel[o.relation]!, style: T.tinyMuted),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
