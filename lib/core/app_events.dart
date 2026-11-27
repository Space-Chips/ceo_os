import 'package:flutter/foundation.dart';

/// Bumped whenever the user creates something the onboarding guide or the rank
/// reward is waiting on — a blocked app, a blocked website, a finished Blackout
/// session.
///
/// It lives in `core` rather than in the first-run feature because the writes
/// happen in repositories, and a repository must not import a widget. One
/// counter, bumped at the source, keeps every watcher honest without anyone
/// having to know what the checklist contains.
///
/// Providers already notify their own listeners, so habits and tasks do not
/// need this — only the facts that live behind a repository with no provider in
/// front of it.
final ValueNotifier<int> appDataChanged = ValueNotifier<int>(0);

/// Call after writing something a guide step or a reward depends on.
void reportAppDataChange() => appDataChanged.value++;

/// Bumped whenever the control centre's configuration is written: the apps and
/// shortcuts in its slots, and its widgets.
///
/// The God home draws its menu from that configuration, and what writes it (the
/// God setup, run over the home; the Screen time repair, run beside it) never
/// hands control back to the home in a way it can hear: closing a pushed route
/// tells no route listener anything. So the home listens for the write itself.
final ValueNotifier<int> centreConfigurationChanged = ValueNotifier<int>(0);

/// Call after writing the control centre's configuration.
void reportCentreConfigurationChange() => centreConfigurationChanged.value++;

/// Bumped when the user asks to replay the onboarding.
///
/// Same reasoning as [appDataChanged], for the opposite direction: the three
/// things that remember the onboarding — the checklist, the rank packs and the
/// Blackout briefing — live in three widgets that never meet, two of them
/// mounted in the app shell and the trigger sitting in the profile. A counter
/// they can all watch is cheaper than threading a controller through the tree
/// for something that happens once in a blue moon.
final ValueNotifier<int> onboardingReset = ValueNotifier<int>(0);

/// Call after clearing what the onboarding remembers.
void reportOnboardingReset() => onboardingReset.value++;
