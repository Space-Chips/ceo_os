import '../../core/app_events.dart';
import '../../core/providers/ceo_mode_provider.dart';

/// Walks the user back to the start of the guided first run.
///
/// Three things remember the onboarding and none of them can reach the others:
/// the checklist (a controller owned by the app shell), the rank packs (a
/// widget in the same shell), and the Blackout briefing (a flag on the CEO mode
/// provider). Two are reached through [reportOnboardingReset]; the provider is
/// in scope wherever this is called from, so it is asked directly.
///
/// **Nothing the user made is touched.** Habits, tasks, events, blocked apps,
/// sessions and the rank itself all stay exactly as they are — this resets what
/// the app *remembers having shown*, not what the user has done. Which is also
/// why the packs come back: the ranks being re-celebrated are ranks the user
/// genuinely holds.
Future<void> resetOnboarding(CeoModeProvider ceoMode) async {
  await ceoMode.resetBriefing();
  reportOnboardingReset();
}
