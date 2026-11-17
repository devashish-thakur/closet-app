part of '../profile.dart';

// In-app notifications: price drops, tomorrow's weather, arriving and forgotten pieces.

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
