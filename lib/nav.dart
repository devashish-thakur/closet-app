import 'package:material_ui/material_ui.dart';

final navigatorKey = GlobalKey<NavigatorState>();

/// Which tab the home shell shows (0 closet, 1 outfits, 2 shop, 3 profile) and the outfits view
/// (0 today, 1 planner, 2 saved).
final shellTab = ValueNotifier<int>(0);
final outfitsView = ValueNotifier<int>(0);

/// A day the planner should open the outfit picker for when it next shows (e.g. "Plan tomorrow").
final planDayRequest = ValueNotifier<String?>(null);

/// Jump to a tab from anywhere (pops pushed screens first).
void openTab(BuildContext context, int tab, {int? view}) {
  if (view != null) outfitsView.value = view;
  shellTab.value = tab;
  Navigator.of(context).popUntil((r) => r.settings.name == '/home' || r.isFirst);
}

/// After onboarding: replace everything with the home shell.
void goHome(BuildContext context, {int tab = 0}) {
  shellTab.value = tab;
  Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
}
