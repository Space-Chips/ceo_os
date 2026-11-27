import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:provider/provider.dart';

import '../../core/notifications/notification_catalog.dart';
import '../../core/notifications/notification_center.dart';
import '../../core/notifications/notification_scheduler.dart';
import '../../core/providers/language_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// Answers the two questions the notification system cannot answer from the
/// code alone: **is it actually scheduled**, and **for when**.
///
/// The app's own schedule and the schedule iOS holds are different things, and
/// only the second one ever wakes anybody up. Everything above this screen —
/// the sources, the selection, the cap — decides what *should* be pending; this
/// reads back what *is*, straight from the platform.
///
/// It also fires one of each kind on demand. Most notifications here are due at
/// 08:00, at 20:00, or five minutes before the end of a session, so checking
/// their wording on a real lock screen would otherwise mean waiting for the
/// clock.
class NotificationsDebugScreen extends StatefulWidget {
  const NotificationsDebugScreen({super.key});

  @override
  State<NotificationsDebugScreen> createState() =>
      _NotificationsDebugScreenState();
}

class _NotificationsDebugScreenState extends State<NotificationsDebugScreen> {
  final _center = NotificationCenter.instance;

  List<PendingNotificationRequest> _pending = const [];
  bool _osEnabled = false;
  bool _loading = true;
  String? _lastAction;

  /// Far enough out to lock the phone and watch it land, close enough not to
  /// lose patience.
  static const Duration _previewDelay = Duration(seconds: 10);

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final enabled = await _center.areNotificationsEnabled();
    final pending = await _center.pending();
    if (!mounted) return;
    setState(() {
      _osEnabled = enabled;
      _pending = pending;
      _loading = false;
    });
  }

  /// Rebuilds the whole schedule from the live sources, exactly as coming back
  /// to the foreground does — then shows what that produced.
  Future<void> _resync() async {
    setState(() => _loading = true);
    await _center.sync();
    _lastAction = 'Schedule rebuilt from the live sources';
    await _reload();
  }

  Future<void> _fire(NotifKind kind) async {
    final t = context.read<LanguageProvider>().t;
    final sample = _sampleFor(kind, t);
    await _center.scheduleOne(
      NotifRequest(
        kind: kind,
        // Distinct from any real entity, so firing a preview can never replace
        // a genuine pending notification: the id is derived from this key.
        entityKey: 'debug-preview',
        title: sample.$1,
        body: sample.$2,
        when: DateTime.now().add(_previewDelay),
      ),
    );
    _lastAction =
        '${kind.name} due in ${_previewDelay.inSeconds}s — lock the phone';
    await _reload();
  }

  /// A representative example per kind, using the shipped copy so what lands on
  /// the lock screen is what a user would really read — placeholders filled with
  /// plausible values rather than left raw.
  (String, String) _sampleFor(NotifKind kind, String Function(String) t) {
    switch (kind) {
      case NotifKind.agendaMorning:
        return (
          t('notif_agenda_morning_first')
              .replaceAll('{time}', '09:30')
              .replaceAll('{title}', 'Réunion client'),
          '${t('notif_agenda_count_event_many').replaceAll('{count}', '2')}'
              ' · ${t('notif_agenda_count_task_one')}',
        );
      case NotifKind.agendaEventSoon:
        return (
          'Réunion client',
          t('notif_agenda_event_soon_body').replaceAll('{time}', '14:30'),
        );
      case NotifKind.agendaEventCluster:
        return (
          t('notif_agenda_cluster_title').replaceAll('{count}', '3'),
          '• Réunion client\n• Appel Léa\n• Point produit',
        );
      case NotifKind.agendaEveningSummary:
        return (
          t('notif_agenda_tomorrow_title_many').replaceAll('{count}', '2'),
          '• 09:00  Réunion client\n• 14:30  Appel Léa',
        );
      case NotifKind.habitDue:
        return (
          'Lecture',
          t('notif_habit_due_body_target').replaceAll('{target}', '10 pages'),
        );
      case NotifKind.taskStale:
        // The many-form: one forgotten task is a slip, several is the pattern
        // the product exists to interrupt, so that is what is worth reading.
        return (
          t('notif_task_stale_title_many').replaceAll('{count}', '3'),
          'Relancer le fournisseur',
        );
      case NotifKind.habitCatchUp:
        return (
          t('notif_habit_catchup_title_many').replaceAll('{count}', '2'),
          t('notif_habit_catchup_body'),
        );
      case NotifKind.activationNudge:
        // The recurring ask rather than day 1: it is the one that keeps coming
        // for as long as the account stays silent, so it is the one worth
        // reading on a lock screen.
        return (
          t('notif_activation_again_1_title').replaceAll('{days}', '21'),
          t('notif_activation_again_1_body').replaceAll('{days}', '21'),
        );
      case NotifKind.blackoutEnded:
        return (
          t('notif_blackout_ended_title'),
          t('notif_blackout_ended_body_held').replaceAll(
            '{duration}',
            t('notif_duration_min').replaceAll('{minutes}', '45'),
          ),
        );
      case NotifKind.pauseEnding:
        return (
          t('notif_pause_ending_title'),
          t('notif_pause_ending_body').replaceAll('{minutes}', '5'),
        );
      case NotifKind.streakAtRisk:
        return (
          t('notif_streak_at_risk_title').replaceAll('{days}', '7'),
          t('notif_streak_at_risk_body').replaceAll('{hours}', '4'),
        );
      case NotifKind.trialEnding:
        return (
          t('notif_trial_ending_title'),
          t('notif_trial_ending_body')
              .replaceAll('{price}', '6,99 €/mois')
              .replaceAll('{date}', '14 oct.'),
        );
    }
  }

  /// Maps a pending OS notification back to the kind that created it, using the
  /// payload the scheduler writes. Falls back to the id ranges, which are the
  /// only clue left on anything scheduled by an older build.
  String _kindOf(PendingNotificationRequest request) {
    final payload = request.payload;
    if (payload != null && payload.isNotEmpty) {
      try {
        final decoded = jsonDecode(payload);
        if (decoded is Map && decoded['kind'] is String) {
          return decoded['kind'] as String;
        }
      } catch (_) {
        // Not ours, or written by a build that framed it differently.
      }
    }
    for (final entry in kNotifCatalog.entries) {
      final base = entry.value.idBase;
      if (request.id >= base && request.id < base + 0x800000) {
        return entry.key.name;
      }
    }
    return 'inconnu';
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _center.prefs;

    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Notifications'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _loading ? null : _reload,
          child: const Icon(CupertinoIcons.refresh, size: 20),
        ),
      ),
      child: SafeArea(
        child: _loading
            ? const Center(child: CupertinoActivityIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _guardrails(prefs),
                  const SizedBox(height: 20),
                  _pendingSection(),
                  const SizedBox(height: 20),
                  _fireSection(),
                  if (_lastAction != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _lastAction!,
                      style: AppTypography.footnote.copyWith(
                        color: AppColors.secondaryLabel,
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _guardrails(dynamic prefs) {
    final muted = NotifChannel.values
        .where((c) => !_center.prefs.isChannelEnabled(c))
        .map((c) => c.name)
        .toList();

    return _card(
      title: 'Garde-fous',
      children: [
        _row(
          'Autorisation iOS',
          _osEnabled ? 'accordée' : 'REFUSÉE — rien ne partira',
          alert: !_osEnabled,
        ),
        _row(
          'Heures silencieuses',
          '${prefs.quietStartHour}h → ${prefs.quietEndHour}h '
              '(hors P0)',
        ),
        _row('Plafond quotidien', '${prefs.dailyCap} par jour (hors P0)'),
        _row(
          'Budget total',
          '${NotificationScheduler.totalBudget} créneaux · '
              'fenêtre ${NotificationScheduler.window.inHours} h',
        ),
        _row(
          'Canaux coupés',
          muted.isEmpty ? 'aucun' : muted.join(', '),
          alert: muted.isNotEmpty,
        ),
      ],
    );
  }

  Widget _pendingSection() {
    final sorted = [..._pending]..sort((a, b) => a.id.compareTo(b.id));
    final byKind = <String, int>{};
    for (final r in sorted) {
      byKind.update(_kindOf(r), (n) => n + 1, ifAbsent: () => 1);
    }
    // iOS keeps only the 64 soonest and drops the rest without a word, so the
    // budget is the one number worth watching now that the volume is up.
    final saturated =
        _pending.length >= NotificationScheduler.totalBudget * 0.85;

    return _card(
      title: 'Programmées auprès d\'iOS '
          '(${_pending.length}/${NotificationScheduler.totalBudget})',
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: _resync,
        child: const Text('Resynchroniser', style: TextStyle(fontSize: 13)),
      ),
      children: [
        if (saturated)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Budget presque plein. Au-delà, les moins prioritaires sont '
              'écartées — iOS n\'en garde que 64 et jette le reste sans rien dire.',
              style: AppTypography.footnote.copyWith(color: AppColors.error),
            ),
          ),
        if (byKind.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              byKind.entries.map((e) => '${e.key} ×${e.value}').join('  ·  '),
              style: AppTypography.caption1.copyWith(
                color: AppColors.secondaryLabel,
              ),
            ),
          ),
        if (sorted.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Rien de programmé.\nSi tu attends quelque chose : crée la donnée, '
              'quitte l\'app, rouvre-la, puis Resynchroniser.',
              style: AppTypography.footnote.copyWith(
                color: AppColors.secondaryLabel,
              ),
            ),
          )
        else
          for (final request in sorted)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _kindOf(request),
                    style: AppTypography.footnote.copyWith(
                      color: AppColors.primaryOrange,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    request.title ?? '(sans titre)',
                    style: AppTypography.callout.copyWith(
                      color: AppColors.label,
                    ),
                  ),
                  if ((request.body ?? '').isNotEmpty)
                    Text(
                      request.body!,
                      style: AppTypography.footnote.copyWith(
                        color: AppColors.secondaryLabel,
                      ),
                    ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _fireSection() {
    return _card(
      title: 'Déclencher (dans ${_previewDelay.inSeconds} s)',
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'La vraie copie, dans la langue active. Verrouille le téléphone '
            'après avoir appuyé.',
            style: AppTypography.footnote.copyWith(
              color: AppColors.secondaryLabel,
            ),
          ),
        ),
        for (final kind in NotifKind.values)
          CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 6),
            onPressed: () => _fire(kind),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    kind.name,
                    style: AppTypography.callout.copyWith(
                      color: AppColors.label,
                    ),
                  ),
                ),
                Text(
                  kNotifCatalog[kind]!.tier.name.toUpperCase(),
                  style: AppTypography.caption1.copyWith(
                    color: AppColors.secondaryLabel,
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(CupertinoIcons.play_circle, size: 18),
              ],
            ),
          ),
      ],
    );
  }

  Widget _card({
    required String title,
    required List<Widget> children,
    Widget? trailing,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardBase,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AppTypography.headline.copyWith(
                    color: AppColors.label,
                  ),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool alert = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.footnote.copyWith(
                color: AppColors.secondaryLabel,
              ),
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppTypography.footnote.copyWith(
                color: alert ? AppColors.error : AppColors.label,
                fontWeight: alert ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
