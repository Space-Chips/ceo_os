import '../notifications/notification_center.dart';
import '../providers/ceo_mode_provider.dart';
import '../providers/habit_provider.dart';
import '../providers/language_provider.dart';
import '../providers/task_provider.dart';
import '../services/home_widget_service.dart';
import '../utils/app_logger.dart';
import 'access_tier.dart';
import 'entitlement_controller.dart';

/// Makes the God-only surfaces outside the screens follow the plan: the agenda,
/// task and habit notifications, and the God home widgets.
///
/// Losing God switches them off. Nothing is deleted: the data stays where it is
/// and the surfaces come back with the plan. The screens are kept out by the
/// router and the home entry; this is the part of the app that runs without them.
class GodSurfaces {
  GodSurfaces({
    required EntitlementController entitlements,
    required TaskProvider tasks,
    required HabitProvider habits,
    required LanguageProvider language,
    required CeoModeProvider ceoMode,
  }) : _entitlements = entitlements,
       _tasks = tasks,
       _habits = habits,
       _language = language,
       _ceoMode = ceoMode;

  final EntitlementController _entitlements;
  final TaskProvider _tasks;
  final HabitProvider _habits;
  final LanguageProvider _language;
  final CeoModeProvider _ceoMode;

  /// The plan the surfaces were last switched to. Null until the plan is known.
  bool? _applied;
  bool _disposed = false;

  /// Each switch runs after the previous one, so a quick downgrade then upgrade
  /// cannot leave the schedule or the widgets half of each.
  Future<void> _queue = Future.value();

  void start() {
    _entitlements.addListener(_onPlanChanged);
    _onPlanChanged();
  }

  void dispose() {
    _disposed = true;
    _entitlements.removeListener(_onPlanChanged);
  }

  void _onPlanChanged() {
    if (_disposed || !_entitlements.isResolved) return;
    final god = _entitlements.tier.atLeast(AccessTier.god);
    if (god == _applied) return;
    _applied = god;
    _queue = _queue.then((_) => _apply(god));
  }

  Future<void> _apply(bool god) async {
    try {
      // Upgrading: the data is read first, so the schedule and the widgets are
      // built from the user's real tasks and habits, not from an empty list.
      if (god) await _loadGodData();
      await NotificationCenter.instance.setSourcesEnabled({
        ..._tasks.notificationSources,
        ..._habits.notificationSources,
      }, enabled: god);
      await CeoHomeWidgetService.renderAndUpdateAll(
        tasks: _tasks,
        habits: _habits,
        language: _language,
        godUnlocked: god,
        ceoMode: _ceoMode,
      );
    } catch (error) {
      AppLogger.error('switching the God surfaces', error);
    }
  }

  Future<void> _loadGodData() async {
    try {
      await Future.wait([
        _tasks.loadTasksWithCompleted(includeCompleted: true),
        _tasks.loadEvents(),
        _habits.loadData(),
      ]);
    } catch (error) {
      AppLogger.error('reading the God data for the surfaces', error);
    }
  }
}
