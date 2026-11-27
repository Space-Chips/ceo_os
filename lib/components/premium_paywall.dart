import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/access/access_tier.dart';
import '../core/access/entitlement_controller.dart';
import '../core/access/paid_feature.dart';
import '../core/providers/language_provider.dart';
import '../core/providers/theme_provider.dart';
import '../core/services/app_environment_service.dart';
import '../core/services/billing_service.dart';
import '../core/services/trial_offer.dart';
import '../core/theme/app_colors.dart';
import 'legal_document_sheet.dart';
import 'night_texture.dart';
import 'skeleton.dart';
import 'trial_timeline_card.dart';

/// The plan the paywall opens on: the cheapest plan that opens the feature that
/// was refused, or God for a plain upgrade.
///
/// Pro is the plan WakeApp sells first (L31): God is shown beside it, with its
/// price, as the plan that does everything. A feature only God has opens God.
AccessTier paywallInitialTier(PaidFeature? feature) =>
    feature?.requiredTier ?? AccessTier.pro;

/// Opens the one paywall. Callers go through `showPaywall` in
/// `paywall_launcher.dart`; this is the sheet behind it.
Future<void> showPremiumPaywallSheet({
  required BuildContext context,
  PaidFeature? feature,
  bool fullScreen = false,
}) {
  return showCupertinoModalPopup<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: AppColors.overlayScrim.withValues(alpha: 0.76),
    builder: (_) =>
        PremiumPaywallSheet(feature: feature, fullScreen: fullScreen),
  );
}

class PremiumPaywallSheet extends StatelessWidget {
  final PaidFeature? feature;
  final bool fullScreen;

  const PremiumPaywallSheet({super.key, this.feature, this.fullScreen = false});

  @override
  Widget build(BuildContext context) {
    // Ensure paywall updates when the user switches themes while the sheet is open.
    context.watch<ThemeProvider>();
    final entitlements = context.watch<EntitlementController>();

    final content = PremiumPaywallContent(
      tier: entitlements.tier,
      resolved: entitlements.isResolved,
      feature: feature,
      // Full screen (the onboarding upsell), the sky takes the height the
      // offer leaves.
      centered: fullScreen,
      onClose: () => Navigator.of(context).maybePop(),
    );

    // Full screen (onboarding upsell): the night from edge to edge.
    if (fullScreen) return PaywallFullScreen(child: content);

    // Sheet card (absorbs taps so it doesn't bubble to the backdrop), hugging
    // the bottom.
    final sheet = GestureDetector(
      onTap: () {},
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
        child: PaywallSurface(child: content),
      ),
    );

    return Stack(
      children: [
        // Backdrop layer: blurs background + tap-outside-to-dismiss
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).maybePop(),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        SafeArea(
          child: Align(alignment: Alignment.bottomCenter, child: sheet),
        ),
      ],
    );
  }
}

/// The paywall's own surface: night, the same in every theme, with the grain
/// and the lit edge of the Blackout card. The sunrise is drawn by the content,
/// under its title, so it follows the title wherever it wraps.
class PaywallSurface extends StatelessWidget {
  const PaywallSurface({
    super.key,
    required this.child,
    this.fullBleed = false,
  });

  final Widget child;

  /// The whole screen: no corners, no shadow, no lit rim, the night running
  /// under the status bar.
  final bool fullBleed;

  static const double radius = 28;

  @override
  Widget build(BuildContext context) {
    final night = DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.paywallSky, AppColors.paywallGround],
          stops: [0, 0.35],
        ),
      ),
      child: Stack(
        children: [
          const Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(painter: NightGrainPainter()),
            ),
          ),
          child,
        ],
      ),
    );
    if (fullBleed) return night;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withValues(alpha: 0.5),
            blurRadius: 40,
            offset: const Offset(0, 18),
            spreadRadius: -12,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: CustomPaint(
          foregroundPainter: const NightRimPainter(
            radius: radius,
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          child: night,
        ),
      ),
    );
  }
}

/// The paywall over the whole screen (the onboarding upsell): its night from
/// edge to edge, under the status bar and the home indicator, the offer kept
/// inside the safe area. It absorbs every tap: there is nothing behind it to
/// dismiss onto.
class PaywallFullScreen extends StatelessWidget {
  const PaywallFullScreen({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {},
      behavior: HitTestBehavior.opaque,
      child: SizedBox.expand(
        child: PaywallSurface(fullBleed: true, child: SafeArea(child: child)),
      ),
    );
  }
}

class _PaywallCloseButton extends StatelessWidget {
  final VoidCallback onTap;
  final String label;

  const _PaywallCloseButton({required this.onTap, required this.label});

  @override
  Widget build(BuildContext context) {
    // The visible disc is 30 pt; the hit area is the 44 pt touch target.
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.white.withValues(alpha: 0.08),
                border: Border.all(
                  color: AppColors.white.withValues(alpha: 0.12),
                  width: 0.6,
                ),
              ),
              child: const Icon(
                CupertinoIcons.xmark,
                size: 13,
                color: AppColors.paywallSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the main button does for the plan selected on the page.
enum _PrimaryAction { current, manage, buy }

/// The whole paywall, on one screen: the promise under a sunrise, what the
/// plan gives, the two plans, the period, the trial, the button and the
/// terms. It fits an iPhone SE (667 pt) as a sheet without scrolling; the
/// scroll view only catches very large text sizes.
///
/// How it is built to sell honestly, after the paywalls that convert best:
/// - one picture, the light coming back over the horizon: WakeApp wakes you
///   up, and Blackout's eclipse is the light going out;
/// - one accent, the amber of that light, for what is chosen and for the
///   button; everything else stays in the greys of the night;
/// - what the plan gives as a checklist, one mark for every line;
/// - the choice that matters as two cards, Pro (recommended) and God (what
///   it adds), both priced for the period; the period is a small switch
///   under them, the month marked with what it saves against the week;
/// - the trial as three days on a line: today, the reminder, the first charge
///   with its real price, then "nothing to pay today" under the button; an
///   offer with no trial shows its charges on a line of the same height, so
///   nothing above the button moves when the period changes.
class PremiumPaywallContent extends StatefulWidget {
  /// The plan the user has now (the server's answer, or the store's).
  final AccessTier tier;

  /// False until the plan is known: the page waits rather than offering a
  /// purchase to someone who may already pay.
  final bool resolved;

  /// The feature that opened the page, if any. Its plan is preselected and its
  /// benefit comes first in the list.
  final PaidFeature? feature;

  /// Closes the sheet. Null when the page sits inside another screen (the
  /// upgrade tab), which has its own navigation.
  final VoidCallback? onClose;

  /// Where the purchasable options come from. Defaults to the live store via
  /// [BillingService]; a test supplies fixed options.
  final Future<List<BillingPackageOption>> Function()? loadOptions;

  /// "Now", for the dates of the trial. Injectable for the same reason.
  final DateTime Function()? clock;

  /// Full screen: the offer is set in the middle of the height it is given.
  final bool centered;

  const PremiumPaywallContent({
    super.key,
    required this.tier,
    this.resolved = true,
    this.feature,
    this.onClose,
    this.loadOptions,
    this.clock,
    this.centered = false,
  });

  @override
  State<PremiumPaywallContent> createState() => _PremiumPaywallContentState();
}

class _PremiumPaywallContentState extends State<PremiumPaywallContent> {
  late Future<List<BillingPackageOption>> _packageOptionsFuture =
      _loadOptions();

  /// The store has answered once, prices or not. Asking again after "no
  /// price" keeps the page and spins the retry button; the bones are for the
  /// first answer only.
  bool _storeAnswered = false;

  Future<List<BillingPackageOption>> _loadOptions() {
    final future =
        widget.loadOptions?.call() ?? BillingService().getPackageOptions();
    return future.whenComplete(() => _storeAnswered = true);
  }

  /// Asks the store for its prices again, after it sent none.
  void _retryOptions() =>
      setState(() => _packageOptionsFuture = _loadOptions());
  late AccessTier _selectedTier = paywallInitialTier(widget.feature);

  /// The period chosen under the plan cards. It holds across both plans: the
  /// cards are priced for it, and switching plan keeps it.
  BillingCadence _selectedCadence = BillingCadence.month;

  bool _purchaseInFlight = false;
  bool _restoreInFlight = false;

  AccessTier get _currentTier => widget.tier;

  _PrimaryAction get _primaryAction {
    final current = _currentTier;
    if (current == _selectedTier) return _PrimaryAction.current;
    // A God subscriber looking at Pro is changing plan down. That is done in
    // the store's subscription settings, never by a second purchase.
    if (current == AccessTier.god && _selectedTier == AccessTier.pro) {
      return _PrimaryAction.manage;
    }
    return _PrimaryAction.buy;
  }

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  String get _storeName => _isAndroid ? 'Google Play' : 'App Store';

  DateTime _now() => widget.clock?.call() ?? DateTime.now();

  void _selectTier(AccessTier tier) {
    if (tier == _selectedTier) return;
    setState(() => _selectedTier = tier);
  }

  void _selectCadence(BillingCadence cadence) {
    if (cadence == _selectedCadence) return;
    setState(() => _selectedCadence = cadence);
  }

  Future<void> _alert(String title, String message, String ok) {
    return showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(ok),
          ),
        ],
      ),
    );
  }

  Future<void> _openManageSubscriptions(String Function(String) t) async {
    // iOS 15+: present Apple's native manage-subscriptions sheet in-app so the
    // user never leaves WakeApp. Falls through to the store URL otherwise.
    if (!_isAndroid) {
      final shownInApp = await AppEnvironmentService.showManageSubscriptions();
      if (shownInApp) return;
    }

    final Uri uri = _isAndroid
        ? Uri.parse('https://play.google.com/store/account/subscriptions')
        : Uri.parse('https://apps.apple.com/account/subscriptions');
    final launched = await launchUrl(uri, mode: LaunchMode.platformDefault);
    if (launched || !mounted) return;
    await _alert(
      t('paywall_manage_title'),
      t('paywall_manage_body'),
      t('paywall_ok'),
    );
  }

  Future<void> _openTerms(bool isFr) async {
    await LegalDocumentSheet.showTermsOfUse(context, isFr: isFr);
  }

  Future<void> _openPrivacy(bool isFr) async {
    await LegalDocumentSheet.showPrivacyPolicy(context, isFr: isFr);
  }

  Future<void> _restorePurchases(String Function(String) t) async {
    if (_restoreInFlight) return;
    setState(() => _restoreInFlight = true);
    try {
      final result = await BillingService().restorePurchases();
      if (!mounted) return;
      if (result.succeeded) {
        await _alert(
          t('paywall_restored_title'),
          t('paywall_restored_body'),
          t('paywall_ok'),
        );
      } else if (result.status == BillingPurchaseStatus.failed ||
          result.status == BillingPurchaseStatus.unavailable) {
        await _alert(
          t('paywall_restore_failed_title'),
          t('paywall_restore_failed_body'),
          t('paywall_ok'),
        );
      } else {
        await _alert(
          t('paywall_restore_none_title'),
          t('paywall_restore_none_body').replaceAll('{store}', _storeName),
          t('paywall_ok'),
        );
      }
    } finally {
      if (mounted) setState(() => _restoreInFlight = false);
    }
  }

  Future<void> _purchase(
    BillingPackageOption selected,
    String Function(String) t,
  ) async {
    setState(() => _purchaseInFlight = true);
    try {
      final result = await BillingService().purchasePremium(
        packageIdentifier: selected.identifier,
      );
      if (!mounted) return;
      if (result.succeeded) {
        // A trial was just bought: ask for notification permission now, while
        // the reason is on screen, and schedule the pre-charge reminder.
        if (selected.trialDaysToShow != null) {
          unawaited(BillingService().armTrialReminder());
        }
        _goToMenu();
      } else if (result.status != BillingPurchaseStatus.userCancelled) {
        await _alert(
          t('paywall_purchase_failed_title'),
          t('paywall_purchase_failed_body'),
          t('paywall_ok'),
        );
      }
    } finally {
      if (mounted) setState(() => _purchaseInFlight = false);
    }
  }

  /// A purchase made, the buyer lands on the menu with the plan just bought
  /// (L44): the paywall has nothing left to sell them, and it used to stay open
  /// saying "your current plan". The plan is already published when the store
  /// answers, so the menu opens on it. The sheet closes first; then the menu
  /// replaces whatever page the paywall was opened from (a locked page, the
  /// upgrade page).
  void _goToMenu() {
    final router = GoRouter.maybeOf(context);
    widget.onClose?.call();
    router?.go('/home');
  }

  /// The option the button buys: the plan's option for the chosen period, or
  /// its first one when the store does not sell the plan for that period.
  BillingPackageOption? _resolveSelected(List<BillingPackageOption> options) {
    if (options.isEmpty) return null;
    for (final option in options) {
      if (option.cadence == _selectedCadence) return option;
    }
    return options.first;
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    final t = language.t;
    final isFr = language.languageCode.trim().toLowerCase() == 'fr';

    return FutureBuilder<List<BillingPackageOption>>(
      future: _packageOptionsFuture,
      initialData: widget.loadOptions == null
          ? BillingService().cachedPackageOptions
          : null,
      builder: (context, snapshot) {
        final all = snapshot.data ?? const <BillingPackageOption>[];
        // Only the options of the plan on the page: a Pro page never sells God.
        final options = [
          for (final option in all)
            if (option.tier == _selectedTier) option,
        ];
        final selected = _resolveSelected(options);
        final loadingOptions =
            snapshot.connectionState == ConnectionState.waiting;
        // Until the plan is known and the store has answered, the page is
        // drawn whole with its prices, button and terms as bones: nothing is
        // offered to someone who may already pay, and nothing jumps when the
        // prices land.
        final pricesPending =
            !_storeAnswered && loadingOptions && options.isEmpty;
        final pending = !widget.resolved || pricesPending;
        final action = pending ? _PrimaryAction.buy : _primaryAction;

        // The trial of the plan in view, whichever it is, and only when the
        // store says this user can still take it (L32: Pro has one too).
        final trialDays = action == _PrimaryAction.buy && !pending
            ? selected?.trialDaysToShow
            : null;

        // The two plan cards, each at its price for the period chosen under
        // them. Their prices are bones until the store first answers.
        final cardsPending = !_storeAnswered && loadingOptions && all.isEmpty;
        final cadence = selected?.cadence ?? _selectedCadence;
        final proOffer = _offerOf(all, AccessTier.pro, cadence);
        final godOffer = _offerOf(all, AccessTier.god, cadence);
        // A trial is flagged on its plan's card only when the other plan has
        // none: when both have one, it is no reason to pick either, and the
        // button says it.
        final proTrialDays = proOffer?.trialDaysToShow;
        final godTrialDays = godOffer?.trialDaysToShow;
        // What the month saves against the week, on the plan in view.
        final saving = monthlySavingPercent(options);
        // The period is a choice only where the store sells both; before it
        // answers, every plan is drawn as sold by the month and by the week.
        final showPeriod = cardsPending || _sellsBothCadences(all);

        // The word beside each plan's name. To someone who pays nothing yet,
        // Pro is recommended, and a trial only one plan has is named on it;
        // to a subscriber, their own plan is marked.
        final current = _currentTier;
        String trialTag(int days) =>
            t('paywall_trial_badge').replaceAll('{days}', '$days');
        final String? proTag;
        final String? godTag;
        if (current == AccessTier.free) {
          final proOnlyTrial =
              proTrialDays != null && godOffer != null && godTrialDays == null;
          final godOnlyTrial =
              godTrialDays != null && proOffer != null && proTrialDays == null;
          proTag = proOnlyTrial
              ? trialTag(proTrialDays)
              : t('l42_pw_recommended');
          godTag = godOnlyTrial ? trialTag(godTrialDays) : null;
        } else {
          proTag = current == AccessTier.pro ? t('cmp_current') : null;
          godTag = current == AccessTier.god ? t('cmp_current') : null;
        }

        // What happens after the button, for an offer on sale: the trial's
        // three days, or the charges themselves for someone who pays from
        // today (an upgrade from a paid plan is prorated by the store, so it
        // shows no schedule).
        final schedule =
            selected != null &&
            !pending &&
            action == _PrimaryAction.buy &&
            (trialDays != null || current == AccessTier.free);

        final purchaseEnabled =
            action == _PrimaryAction.buy &&
            !_purchaseInFlight &&
            selected != null;

        // The store sent no price for this plan: the page says so, and its
        // button asks again rather than sit switched off.
        final noPrice =
            !pending && action == _PrimaryAction.buy && options.isEmpty;

        final String primaryLabel = switch (action) {
          _PrimaryAction.current => t('paywall_cta_current'),
          _PrimaryAction.manage => t('paywall_manage'),
          _PrimaryAction.buy =>
            trialDays != null
                ? t('paywall_cta_trial').replaceAll('{days}', '$trialDays')
                : (_currentTier == AccessTier.free
                          ? t('paywall_cta_access')
                          : t('paywall_cta_upgrade'))
                      .replaceAll('{plan}', _planName(_selectedTier)),
        };

        // On an iPhone SE the sheet has about 625 points: the gaps tighten so
        // the whole offer still fits without scrolling.
        // 1. The promise, in the sky above the horizon. Full screen, the sky
        // takes the height the offer leaves and the sun rises in it.
        Widget header(bool dense, {bool large = false, bool hero = false}) =>
            _SunriseHeader(
              dense: dense,
              large: large,
              hero: hero,
              title: t('paywall_title'),
              onClose: widget.onClose,
              closeLabel: t('paywall_close'),
            );

        // [stable]: the list keeps the height of the longer plan's, so the sky
        // above it does not move when the plan changes (full screen).
        Widget body(bool dense, {bool stable = false}) {
          final gap = dense ? 12.0 : 16.0;
          Widget benefits(AccessTier plan) => _Benefits(
            plan: plan,
            feature: widget.feature,
            t: t,
            rowGap: dense ? 7 : 10,
          );
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, dense ? 2 : 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 2. What the plan gives, the feature that opened the page
                // first.
                if (stable)
                  // The shorter list sits on the plans; the room it leaves
                  // goes under the horizon.
                  Stack(
                    alignment: AlignmentDirectional.bottomStart,
                    children: [
                      for (final plan in const [AccessTier.pro, AccessTier.god])
                        Visibility(
                          visible: plan == _selectedTier,
                          maintainState: true,
                          maintainAnimation: true,
                          maintainSize: true,
                          child: benefits(plan),
                        ),
                    ],
                  )
                else
                  benefits(_selectedTier),
                SizedBox(height: dense ? gap : gap + 4),
                // 3. The choice that matters: Pro or God, each at its price.
                // Pro is the plan WakeApp recommends; God, under it, says
                // what it adds.
                _PlanCards(
                  selected: _selectedTier,
                  pricesPending: cardsPending,
                  pro: proOffer,
                  god: godOffer,
                  dense: dense,
                  proTag: proTag,
                  godTag: godTag,
                  t: t,
                  onChanged: _selectTier,
                ),
                // 4. The period, a smaller choice under the plans. The
                // toggle carries its own 44 pt touch target, 4 pt over and
                // under what it draws.
                if (showPeriod) ...[
                  SizedBox(height: dense ? 4 : 6),
                  _PeriodToggle(
                    selected: cadence,
                    saving: cardsPending ? null : saving,
                    monthEnabled:
                        cardsPending ||
                        options.isEmpty ||
                        options.any((o) => o.cadence == BillingCadence.month),
                    weekEnabled:
                        cardsPending ||
                        options.isEmpty ||
                        options.any((o) => o.cadence == BillingCadence.week),
                    t: t,
                    onChanged: _selectCadence,
                  ),
                  SizedBox(height: dense ? 10 : 14),
                ] else
                  SizedBox(height: gap),
                if (noPrice && !loadingOptions) ...[
                  // Where the plan's price would be, in the voice of the
                  // list above.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          CupertinoIcons.exclamationmark_circle,
                          size: 18,
                          color: AppColors.paywallSecondary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          t('l30_pw_no_price'),
                          style: const TextStyle(
                            fontSize: 15,
                            height: 1.3,
                            fontWeight: FontWeight.w500,
                            color: AppColors.paywallSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: gap),
                ],
                // 5. What happens next: the trial when the store offers one,
                // otherwise the charges as they will fall, on a line of the
                // same height, so nothing above the button moves when the
                // period changes.
                if (pending || schedule) ...[
                  BoneSwap(
                    pending: pending,
                    bone: const TrialTimelineBone(),
                    child: selected == null
                        ? const SizedBox.shrink()
                        : trialDays != null
                        ? TrialTimelineCard(
                            timeline: TrialTimeline.plan(_now(), trialDays),
                            priceLabel: selected.priceLabel,
                            cadence: selected.cadence,
                            t: t,
                          )
                        : _ChargeLine(
                            now: _now(),
                            priceLabel: selected.priceLabel,
                            cadence: selected.cadence,
                            isFr: isFr,
                            t: t,
                          ),
                  ),
                  SizedBox(height: dense ? gap - 2 : gap),
                ],
                // 6. The button.
                noPrice
                    ? _PaywallButton(
                        label: t('l30_pw_retry'),
                        loading: loadingOptions,
                        quiet: true,
                        onPressed: _retryOptions,
                      )
                    : _PaywallButton(
                        label: pending ? '' : primaryLabel,
                        labelPending: pending,
                        loading: _purchaseInFlight,
                        quiet: action == _PrimaryAction.current,
                        onPressed: pending
                            ? null
                            : switch (action) {
                                _PrimaryAction.current => null,
                                _PrimaryAction.manage =>
                                  () => _openManageSubscriptions(t),
                                _PrimaryAction.buy =>
                                  selected != null && purchaseEnabled
                                      ? () => _purchase(selected, t)
                                      : null,
                              },
                      ),
                if (pending || schedule) ...[
                  SizedBox(height: dense ? 7 : 9),
                  BoneSwap(
                    pending: pending,
                    alignment: Alignment.topCenter,
                    bone: Center(
                      child: Bone.text(
                        const TextStyle(fontSize: 13, height: 1.2),
                        width: 168,
                      ),
                    ),
                    child: trialDays != null
                        ? _Reassurance(text: t('l29_pw_no_charge'))
                        // No trial: said in the greys of the charge line.
                        : _Reassurance(
                            text: t('l42_pw_no_commitment'),
                            lit: false,
                          ),
                  ),
                ],
                if (action == _PrimaryAction.current) ...[
                  const SizedBox(height: 4),
                  Center(
                    child: CupertinoButton(
                      key: const Key('paywall-manage'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: const Size(44, 44),
                      onPressed: () => _openManageSubscriptions(t),
                      // A plain link: amber stays for the choice and the
                      // button.
                      child: Text(
                        t('paywall_manage'),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.paywallLabel.withValues(alpha: 0.75),
                        ),
                      ),
                    ),
                  ),
                ],
                SizedBox(height: dense ? 6 : 10),
                // 7. Renewal terms, next to the button (App Store 3.1.2),
                // then one row of links.
                BoneSwap(
                  pending: pending,
                  alignment: Alignment.topCenter,
                  bone: const _DisclosureBone(),
                  child: Text(
                    _renewalDisclosure(selected, trialDays, _now(), t, isFr),
                    key: const Key('paywall-renewal-disclosure'),
                    textAlign: TextAlign.center,
                    style: _disclosureStyle,
                  ),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // Apple App Store Guideline 3.1.1 requires a visible
                    // restore path; Google Play has no such requirement, so
                    // it's hidden there.
                    if (!_isAndroid) ...[
                      _FooterLink(
                        key: const Key('paywall-restore'),
                        onTap: _restoreInFlight
                            ? null
                            : () => _restorePurchases(t),
                        child: _restoreInFlight
                            ? const CupertinoActivityIndicator(radius: 8)
                            : Text(t('paywall_restore'), style: _linkStyle),
                      ),
                      const _LinkSeparator(),
                    ],
                    _FooterLink(
                      onTap: () => _openTerms(isFr),
                      child: Text(t('paywall_terms'), style: _linkStyle),
                    ),
                    const _LinkSeparator(),
                    _FooterLink(
                      onTap: () => _openPrivacy(isFr),
                      child: Text(t('paywall_privacy'), style: _linkStyle),
                    ),
                  ],
                ),
              ],
            ),
          );
        }

        return Skeleton(
          active: pending,
          ink: AppColors.paywallLabel,
          dark: true,
          child: LayoutBuilder(
            builder: (context, box) {
              final dense = box.maxHeight < 660;
              // Full screen: the sky takes the height the offer leaves and the
              // sun rises in it, the title at its top; the offer stays in one
              // block under the horizon, the button near the thumb. The page
              // fills the screen, and scrolls only when the text is too large
              // to fit.
              if (widget.centered && box.maxHeight.isFinite) {
                // The larger title and the risen sun only where they leave
                // the whole offer, button included, on the first screen.
                final tall = box.maxHeight >= 720;
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: header(dense, large: tall, hero: tall),
                          ),
                          body(dense, stable: true),
                        ],
                      ),
                    ),
                  ),
                );
              }
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [header(dense), body(dense)],
                ),
              );
            },
          ),
        );
      },
    );
  }

  static const TextStyle _disclosureStyle = TextStyle(
    fontSize: 11.5,
    height: 1.35,
    color: AppColors.paywallTertiary,
  );

  static const TextStyle _linkStyle = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: AppColors.paywallSecondary,
  );

  /// The auto-renewal disclosure under the button. With a trial it names the
  /// actual first-charge date and amount, as the store's rules require the
  /// terms to be visible before purchase.
  String _renewalDisclosure(
    BillingPackageOption? selected,
    int? trialDays,
    DateTime now,
    String Function(String) t,
    bool isFr,
  ) {
    if (selected != null && trialDays != null) {
      final charge = TrialTimeline.plan(now, trialDays).chargeAt;
      final amount =
          '${selected.priceLabel}${_cadenceSuffix(selected.cadence, t)}';
      // A date that ends on its abbreviation's point ("4 déc.") ends the
      // sentence too: never two points in a row.
      return t('paywall_disclosure_trial')
          .replaceAll('{days}', '$trialDays')
          .replaceAll('{amount}', amount)
          .replaceAll('{date}', shortDate(charge, isFr: isFr))
          .replaceAll('..', '.');
    }
    return t('paywall_disclosure_renewal');
  }
}

/// The option a plan's card shows: the plan for the period chosen, otherwise
/// its month, otherwise its first option (its card then says that period).
/// Null when the store sent none for the plan.
BillingPackageOption? _offerOf(
  List<BillingPackageOption> options,
  AccessTier tier,
  BillingCadence cadence,
) {
  BillingPackageOption? month;
  BillingPackageOption? first;
  for (final option in options) {
    if (option.tier != tier) continue;
    if (option.cadence == cadence) return option;
    if (option.cadence == BillingCadence.month) month ??= option;
    first ??= option;
  }
  return month ?? first;
}

/// The store sells a month and a week, on one plan or the other: the period
/// is then a choice on the page.
bool _sellsBothCadences(List<BillingPackageOption> options) =>
    options.any((o) => o.cadence == BillingCadence.month) &&
    options.any((o) => o.cadence == BillingCadence.week);

/// What the monthly price saves against paying by the week for the same
/// month, in whole percent, rounded down so it never says more than it saves.
/// Null when the plan lacks either price, or when the saving is too small to
/// be worth saying.
@visibleForTesting
int? monthlySavingPercent(List<BillingPackageOption> options) {
  BillingPackageOption? of(BillingCadence cadence) {
    for (final option in options) {
      if (option.cadence == cadence) return option;
    }
    return null;
  }

  final month = of(BillingCadence.month)?.price;
  final week = of(BillingCadence.week)?.price;
  if (month == null || week == null || month <= 0 || week <= 0) return null;
  final percent = ((1 - month / (week * 52 / 12)) * 100).floor();
  return percent >= 5 ? percent : null;
}

/// The promise, in the sky: the title, the plan line and the close button,
/// over a sunrise whose horizon runs under the plan line, from edge to edge.
class _SunriseHeader extends StatelessWidget {
  const _SunriseHeader({
    required this.dense,
    required this.title,
    required this.onClose,
    required this.closeLabel,
    this.large = false,
    this.hero = false,
  });

  final bool dense;
  final String title;
  final VoidCallback? onClose;
  final String closeLabel;

  /// Full screen: a larger title and more sky under it.
  final bool large;

  /// Full screen: takes all the height it is given, the words at the top of
  /// the sky and the close button in its corner, and the sun rising on the
  /// horizon at its foot.
  final bool hero;

  @override
  Widget build(BuildContext context) {
    // One line, brought down to the width rather than leaving its last word
    // alone on a second line. The plans are named by their cards below.
    final words = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        title,
        maxLines: 1,
        style: TextStyle(
          fontSize: large ? 32 : 27,
          height: 1.1,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.7,
          color: AppColors.paywallLabel,
        ),
      ),
    );
    final close = onClose == null
        ? null
        : _PaywallCloseButton(onTap: onClose!, label: closeLabel);
    // Under the title, the room the horizon needs to curve down to the edges
    // without touching the offer below it. Full screen, the rounder horizon
    // needs a little more, and the sky grows above it with the height the
    // offer leaves.
    final underWords = hero ? 68.0 : (dense ? 32.0 : 42.0);

    return CustomPaint(
      painter: _SunrisePainter(hero: hero),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          dense ? 11 : 18,
          // The close disc (30 pt in its 44 pt target) ends on the content's
          // 20 pt margin.
          close == null ? 20 : 13,
          underWords,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: words),
            if (close != null) ...[
              // With the target's own inset, at least 16 pt of night between
              // the title and the disc; a longer title is brought down.
              const SizedBox(width: 9),
              Transform.translate(offset: const Offset(0, -6), child: close),
            ],
          ],
        ),
      ),
    );
  }
}

/// The light coming back: a wide bloom in the sky, the curve of the horizon
/// lit along its crest, and the sun just breaking it at the centre. Below the
/// line the ground is a shade darker, so the offer stands on it.
class _SunrisePainter extends CustomPainter {
  const _SunrisePainter({this.hero = false});

  /// Full screen: the sky is taller, so the light fills it: a deeper bloom, a
  /// rounder horizon whose rim catches the light, and a larger sun.
  final bool hero;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    // Full screen the line sits higher, so its rounder curve has come back
    // up before it meets the offer at the edges.
    final apex = Offset(w / 2, size.height - (hero ? 30 : 18));
    // A flat curve: the horizon falls about a thirtieth of the width at the
    // edges, so it stays clear of the offer under it. Full screen it is
    // rounder, the edge of the night seen from above.
    final radius = w * (hero ? 2.2 : 4);
    final center = Offset(apex.dx, apex.dy + radius);

    // The bloom, wider than it is tall. Its reach is the sky of the sheet,
    // even when the sky is taller; full screen it rises through the sky it
    // has, up to the title.
    final reach = hero
        ? math.min(size.height * 0.92, 330.0)
        : math.min(size.height, 150.0);
    canvas.save();
    canvas.translate(apex.dx, apex.dy);
    canvas.scale(hero ? 1.7 : 2.4, 1);
    final bloom = Rect.fromCircle(center: Offset.zero, radius: reach);
    canvas.drawCircle(
      Offset.zero,
      reach,
      Paint()
        ..shader = RadialGradient(
          colors: [
            AppColors.paywallAccent.withValues(alpha: hero ? 0.5 : 0.42),
            AppColors.paywallAccent.withValues(alpha: hero ? 0.16 : 0.12),
            AppColors.paywallAccent.withValues(alpha: 0),
          ],
          stops: const [0, 0.45, 1],
        ).createShader(bloom),
    );
    canvas.restore();

    // The ground, under the curve, and the faint light it catches.
    final ground = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(center, radius, Paint()..color = AppColors.paywallGround);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.topCenter,
          radius: hero ? 0.04 : 0.02,
          colors: [
            AppColors.paywallAccent.withValues(alpha: 0.14),
            AppColors.paywallAccent.withValues(alpha: 0),
          ],
        ).createShader(ground),
    );

    // The crest, lit at the centre and fading to the edges. Full screen the
    // light runs further along it, over a soft halo.
    final sweep = hero ? 0.62 : 0.4;
    final crestShader = LinearGradient(
      colors: [
        AppColors.paywallAccentLight.withValues(alpha: 0),
        AppColors.paywallAccentLight.withValues(alpha: 0.9),
        AppColors.paywallLabel,
        AppColors.paywallAccentLight.withValues(alpha: 0.9),
        AppColors.paywallAccentLight.withValues(alpha: 0),
      ],
      stops: const [0, 0.3, 0.5, 0.7, 1],
    ).createShader(Rect.fromLTWH(0, apex.dy - 20, w, 40));
    if (hero) {
      canvas.drawArc(
        ground,
        -math.pi / 2 - sweep / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6)
          ..shader = LinearGradient(
            colors: [
              AppColors.paywallAccent.withValues(alpha: 0),
              AppColors.paywallAccent.withValues(alpha: 0.55),
              AppColors.paywallAccent.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTWH(0, apex.dy - 20, w, 40)),
      );
    }
    canvas.drawArc(
      ground,
      -math.pi / 2 - sweep / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hero ? 1.5 : 1.3
        ..shader = crestShader,
    );

    // The sun, just breaking the line.
    canvas.drawCircle(
      apex,
      hero ? 40 : 26,
      Paint()
        ..color = AppColors.paywallAccent.withValues(alpha: 0.5)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, hero ? 26 : 18),
    );
    canvas.drawCircle(
      apex,
      hero ? 9 : 7,
      Paint()
        ..color = AppColors.paywallAccentLight
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, hero ? 5 : 4),
    );
    canvas.drawCircle(
      apex,
      hero ? 3.2 : 2.6,
      Paint()..color = AppColors.paywallLabel,
    );
  }

  @override
  bool shouldRepaint(_SunrisePainter oldDelegate) => oldDelegate.hero != hero;
}

String _planName(AccessTier tier) => switch (tier) {
  AccessTier.god => 'God',
  AccessTier.pro => 'Pro',
  AccessTier.free => 'WakeApp',
};

String _cadenceSuffix(BillingCadence cadence, String Function(String) t) =>
    switch (cadence) {
      BillingCadence.week => t('paywall_per_week'),
      BillingCadence.month => t('paywall_per_month'),
      BillingCadence.other => '',
    };

/// The choice that matters, as two cards one above the other: Pro, the plan
/// WakeApp recommends, then God, which says under its price what it adds.
/// Each card shows its plan at the price of the period chosen under them, so
/// the two prices are always read side by side.
class _PlanCards extends StatelessWidget {
  const _PlanCards({
    required this.selected,
    required this.pro,
    required this.god,
    required this.proTag,
    required this.godTag,
    required this.dense,
    required this.t,
    required this.onChanged,
    this.pricesPending = false,
  });

  final AccessTier selected;
  final BillingPackageOption? pro;
  final BillingPackageOption? god;

  /// The word beside each name: "Recommandé", a trial only that plan has,
  /// or the subscriber's own plan.
  final String? proTag;
  final String? godTag;
  final bool dense;
  final String Function(String) t;
  final ValueChanged<AccessTier> onChanged;

  /// The store has not answered yet: the cards are drawn whole, their prices
  /// as bones.
  final bool pricesPending;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PlanCard(
          key: const Key('paywall-plan-pro'),
          name: 'Pro',
          tag: proTag,
          // What Pro gives is the list above it: its card names no feature,
          // and keeps the height of God's, its row centred.
          heightOf: t('l42_pw_god_plus'),
          offer: pro,
          pricePending: pricesPending,
          selected: selected == AccessTier.pro,
          dense: dense,
          t: t,
          onTap: () => onChanged(AccessTier.pro),
        ),
        const SizedBox(height: 8),
        _PlanCard(
          key: const Key('paywall-plan-god'),
          name: 'God',
          tag: godTag,
          detail: t('l42_pw_god_plus'),
          offer: god,
          pricePending: pricesPending,
          selected: selected == AccessTier.god,
          dense: dense,
          t: t,
          onTap: () => onChanged(AccessTier.god),
        ),
      ],
    );
  }
}

/// One plan: its mark, its name and its price for the period on one
/// baseline, and under them one line, what the plan adds.
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    super.key,
    required this.name,
    required this.selected,
    required this.dense,
    required this.t,
    required this.onTap,
    this.offer,
    this.pricePending = false,
    this.tag,
    this.detail,
    this.heightOf,
  });

  final String name;
  final bool selected;
  final bool dense;
  final String Function(String) t;
  final VoidCallback onTap;
  final BillingPackageOption? offer;
  final bool pricePending;

  /// A word beside the name: "Recommandé" is WakeApp's own advice, never a
  /// crowd's.
  final String? tag;

  /// One line under the name: what the plan adds.
  final String? detail;

  /// With no [detail]: a line the card keeps the room of, unseen, so it
  /// stands as tall as a card that has one; its own row is centred in it.
  final String? heightOf;

  static const TextStyle _priceStyle = TextStyle(
    fontSize: 20,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    color: AppColors.paywallLabel,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle _suffixStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
    color: AppColors.paywallSecondary,
  );

  @override
  Widget build(BuildContext context) {
    final offer = this.offer;
    final tag = this.tag;
    final detail = this.detail;
    final heightOf = this.heightOf;
    final suffix = offer == null ? '' : _cadenceSuffix(offer.cadence, t);

    final price = BoneSwap(
      pending: pricePending && offer == null,
      alignment: AlignmentDirectional.centerEnd,
      // Set in a line of the price's own style, so the row keeps a text
      // baseline to align on while the price is a bone.
      bone: const Text.rich(
        TextSpan(
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: _PriceBone(),
            ),
          ],
        ),
        maxLines: 1,
        style: _priceStyle,
      ),
      child: offer == null
          // The store sent no price for this plan.
          ? Text(
              t('l42_pw_no_price_short'),
              maxLines: 1,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.paywallTertiary,
              ),
            )
          : Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: offer.priceLabel),
                  if (suffix.isNotEmpty)
                    TextSpan(text: suffix, style: _suffixStyle),
                ],
              ),
              maxLines: 1,
              // The brightest figure belongs to the plan chosen.
              style: selected
                  ? _priceStyle
                  : _priceStyle.copyWith(color: AppColors.paywallSecondary),
            ),
    );

    final row = Row(
      children: [
        _Radio(selected: selected),
        const SizedBox(width: 12),
        // The name, its tag and the price on one baseline.
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                name,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: selected
                      ? AppColors.paywallLabel
                      : AppColors.paywallSecondary,
                ),
              ),
              // Only the tag gives way when the line is short of room.
              Expanded(
                child: tag == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(left: 7),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: _Tag(text: tag, lit: selected),
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              price,
            ],
          ),
        ),
      ],
    );

    Widget line(String text) => Padding(
      // Under the name, past the mark.
      padding: const EdgeInsets.only(left: 34, top: 2),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          height: 1.25,
          fontWeight: FontWeight.w500,
          color: selected
              ? AppColors.paywallSecondary
              : AppColors.paywallTertiary,
        ),
      ),
    );

    final Widget content;
    if (detail != null) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [row, line(detail)],
      );
    } else if (heightOf != null) {
      content = Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [row, line(heightOf)],
            ),
          ),
          row,
        ],
      );
    } else {
      content = row;
    }

    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.fromLTRB(14, dense ? 10 : 13, 16, dense ? 10 : 13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: selected
            ? AppColors.paywallAccent.withValues(alpha: 0.09)
            : AppColors.white.withValues(alpha: 0.04),
        border: Border.all(
          color: selected
              ? AppColors.paywallAccent
              : AppColors.white.withValues(alpha: 0.1),
          width: selected ? 1.5 : 0.8,
        ),
      ),
      child: content,
    );

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      excludeSemantics: true,
      label: [
        name,
        ?tag,
        offer == null
            ? t('l42_pw_no_price_short')
            : '${offer.priceLabel}$suffix',
        ?detail,
      ].join(', '),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: card,
      ),
    );
  }
}

/// The price of a plan card before the store answers.
class _PriceBone extends StatelessWidget {
  const _PriceBone();

  @override
  Widget build(BuildContext context) =>
      Bone.text(_PlanCard._priceStyle, width: 74);
}

/// What an offer with no trial costs, in the place of the trial's line and
/// at its exact height: the price today and how often it comes back, then
/// the date of the next charge. On the night, with no amber: nothing here is
/// free.
class _ChargeLine extends StatelessWidget {
  const _ChargeLine({
    required this.now,
    required this.priceLabel,
    required this.cadence,
    required this.isFr,
    required this.t,
  });

  final DateTime now;

  /// Store-formatted price of one period ("1,99 €").
  final String priceLabel;
  final BillingCadence cadence;
  final bool isFr;
  final String Function(String) t;

  // The trial line's measures (TrialTimelineCard), so the two swap in place.
  static const double _dot = 26;
  static const TextStyle _titleStyle = TextStyle(
    fontSize: 13,
    height: 1.2,
    fontWeight: FontWeight.w700,
    color: AppColors.paywallLabel,
  );
  static const TextStyle _subStyle = TextStyle(
    fontSize: 12,
    height: 1.25,
    fontWeight: FontWeight.w500,
    color: AppColors.paywallSecondary,
  );

  /// The day of the charge [periods] periods from today. A month bought on
  /// the 31st renews on the last day of a shorter month, as the stores do.
  DateTime _after(int periods) {
    if (cadence == BillingCadence.week) {
      return DateTime(now.year, now.month, now.day + 7 * periods);
    }
    final month = DateTime(now.year, now.month + periods);
    final lastDay = DateTime(month.year, month.month + 1, 0).day;
    return DateTime(month.year, month.month, math.min(now.day, lastDay));
  }

  @override
  Widget build(BuildContext context) {
    final title = t(
      cadence == BillingCadence.week
          ? 'l42_pw_charge_week'
          : 'l42_pw_charge_month',
    ).replaceAll('{price}', priceLabel);
    final next = t(
      'l42_pw_charge_next',
    ).replaceAll('{date}', shortDate(_after(1), isFr: isFr));

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$title. $next',
      child: Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          // The trial line's height: its mark, the gap, its two lines.
          const Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(height: _dot + 7),
                Text(' ', style: _titleStyle),
                Text(' ', style: _subStyle),
              ],
            ),
          ),
          Row(
            children: [
              Container(
                width: _dot,
                height: _dot,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.paywallGround,
                  border: Border.all(
                    color: AppColors.white.withValues(alpha: 0.2),
                    width: 1.2,
                  ),
                ),
                child: const Icon(
                  CupertinoIcons.creditcard_fill,
                  size: 12,
                  color: AppColors.paywallSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _titleStyle,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      next,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _subStyle,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A small word set beside a plan's name, in the greys of the night: the
/// amber stays for what is chosen and for the button.
class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.lit});

  final String text;

  /// On the card chosen: a shade brighter.
  final bool lit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: AppColors.white.withValues(alpha: lit ? 0.1 : 0.05),
        border: Border.all(
          color: AppColors.white.withValues(alpha: lit ? 0.18 : 0.1),
          width: 0.6,
        ),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: lit ? AppColors.paywallLabel : AppColors.paywallTertiary,
        ),
      ),
    );
  }
}

/// The period, a compact switch under the plans: by the month, with what it
/// saves against the week, or by the week. Drawn 36 pt high, it answers on
/// 44 pt.
class _PeriodToggle extends StatelessWidget {
  const _PeriodToggle({
    required this.selected,
    required this.saving,
    required this.monthEnabled,
    required this.weekEnabled,
    required this.t,
    required this.onChanged,
  });

  final BillingCadence selected;

  /// What the month saves on the plan in view, in percent; null hides it.
  final int? saving;

  /// The plan in view is sold for that period.
  final bool monthEnabled;
  final bool weekEnabled;
  final String Function(String) t;
  final ValueChanged<BillingCadence> onChanged;

  static const double _drawn = 36;

  @override
  Widget build(BuildContext context) {
    final month = selected != BillingCadence.week;
    final saving = this.saving;

    Widget label(String text, bool on, bool enabled, {String? extra}) =>
        Opacity(
          opacity: enabled ? 1 : 0.4,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  text,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    color: on
                        ? AppColors.paywallLabel
                        : AppColors.paywallSecondary,
                  ),
                ),
                if (extra != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    extra,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      // What the month saves is worth seeing from either
                      // side of the switch.
                      color: AppColors.paywallAccent,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );

    Widget hit(BillingCadence cadence, String text, bool enabled) => Semantics(
      button: true,
      enabled: enabled,
      selected: (cadence == BillingCadence.week) != month,
      inMutuallyExclusiveGroup: true,
      label: text,
      child: GestureDetector(
        key: Key(
          cadence == BillingCadence.week
              ? 'paywall-period-week'
              : 'paywall-period-month',
        ),
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged(cadence) : null,
        child: const SizedBox.expand(),
      ),
    );

    final monthText = t('paywall_cadence_month');
    final weekText = t('paywall_cadence_week');

    return Center(
      child: IntrinsicWidth(
        child: SizedBox(
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              ExcludeSemantics(
                child: Container(
                  height: _drawn,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(_drawn / 2),
                    color: AppColors.white.withValues(alpha: 0.04),
                    border: Border.all(
                      color: AppColors.white.withValues(alpha: 0.08),
                      width: 0.6,
                    ),
                  ),
                  child: Stack(
                    children: [
                      AnimatedAlign(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        alignment: month
                            ? Alignment.centerLeft
                            : Alignment.centerRight,
                        child: FractionallySizedBox(
                          widthFactor: 0.5,
                          heightFactor: 1,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                _drawn / 2 - 3,
                              ),
                              color: AppColors.white.withValues(alpha: 0.2),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Center(
                              child: label(
                                monthText,
                                month,
                                monthEnabled,
                                extra: saving == null
                                    ? null
                                    : t(
                                        'l42_pw_save_short',
                                      ).replaceAll('{n}', '$saving'),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Center(
                              child: label(weekText, !month, weekEnabled),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Positioned.fill(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: hit(
                        BillingCadence.month,
                        saving == null
                            ? monthText
                            : '$monthText, ${t('l29_pw_save').replaceAll('{n}', '$saving')}',
                        monthEnabled,
                      ),
                    ),
                    Expanded(
                      child: hit(BillingCadence.week, weekText, weekEnabled),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the chosen plan opens, as a checklist. A feature that opened the page
/// comes first.
class _Benefits extends StatelessWidget {
  final AccessTier plan;
  final PaidFeature? feature;
  final String Function(String) t;

  const _Benefits({
    required this.plan,
    required this.feature,
    required this.t,
    required this.rowGap,
  });

  final double rowGap;

  @override
  Widget build(BuildContext context) {
    if (plan == AccessTier.pro) {
      final rows = _featureFirst([
        (PaidFeature.blackoutUnlimited, t('paywall_gain_blackout')),
        (PaidFeature.advancedStats, t('paywall_gain_stats')),
        (PaidFeature.advancedThemes, t('paywall_gain_themes')),
      ], (row) => row.$1 == feature);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) SizedBox(height: rowGap),
            _Check(text: rows[i].$2, strong: rows[i].$1 == feature),
          ],
        ],
      );
    }

    // God: everything in Pro, then the modules, two by two.
    final modules = _featureFirst([
      (PaidFeature.notes, t('paywall_god_inc_notes')),
      (PaidFeature.tasks, t('paywall_god_inc_tasks')),
      (PaidFeature.habits, t('paywall_god_inc_habits')),
      (PaidFeature.schedule, t('paywall_god_inc_schedule')),
      (PaidFeature.dashboard, t('paywall_god_inc_dashboard')),
      (PaidFeature.godHomeWidgets, t('paywall_god_inc_widgets')),
    ], (module) => module.$1 == feature);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Check(
          text: t('paywall_gain_pro'),
          detail: t('l29_pw_pro_detail'),
          strong: true,
        ),
        for (var row = 0; row < modules.length; row += 2) ...[
          SizedBox(height: rowGap),
          Row(
            children: [
              for (var col = row; col < row + 2; col++)
                Expanded(
                  child: col < modules.length
                      ? _Check(
                          text: modules[col].$2,
                          strong: modules[col].$1 == feature,
                        )
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Moves the items that match [matches] to the front, keeping the rest in order.
List<T> _featureFirst<T>(List<T> items, bool Function(T) matches) => [
  ...items.where(matches),
  ...items.where((item) => !matches(item)),
];

/// One line of the checklist: the mark and the words.
class _Check extends StatelessWidget {
  const _Check({required this.text, this.detail, this.strong = false});

  final String text;

  /// What the line holds, said after it in grey.
  final String? detail;

  /// The line that matters most here: the feature that opened the page.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.white.withValues(alpha: 0.09),
          ),
          child: const Icon(
            CupertinoIcons.checkmark,
            size: 11,
            color: AppColors.paywallLabel,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            TextSpan(
              text: text,
              children: [
                if (detail != null)
                  TextSpan(
                    text: '  $detail',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0,
                      color: AppColors.paywallSecondary,
                    ),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              height: 1.2,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              letterSpacing: -0.1,
              color: AppColors.paywallLabel,
            ),
          ),
        ),
      ],
    );
  }
}

/// The renewal terms before the plan and price are known: two centred lines.
class _DisclosureBone extends StatelessWidget {
  const _DisclosureBone();

  @override
  Widget build(BuildContext context) {
    final style = _PremiumPaywallContentState._disclosureStyle;
    return Column(
      children: [
        FractionallySizedBox(widthFactor: 0.86, child: Bone.text(style)),
        FractionallySizedBox(widthFactor: 0.58, child: Bone.text(style)),
      ],
    );
  }
}

/// The round mark of a plan card.
class _Radio extends StatelessWidget {
  const _Radio({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? AppColors.paywallAccent : null,
        border: Border.all(
          color: selected
              ? AppColors.paywallAccent
              : AppColors.white.withValues(alpha: 0.28),
          width: 1.4,
        ),
      ),
      child: selected
          ? const Icon(
              CupertinoIcons.checkmark,
              size: 11,
              color: AppColors.paywallInk,
            )
          : null,
    );
  }
}

/// The main button: the brightest thing on the page, in the light's amber.
class _PaywallButton extends StatelessWidget {
  const _PaywallButton({
    required this.label,
    required this.loading,
    required this.onPressed,
    this.quiet = false,
    this.labelPending = false,
  });

  final String label;
  final bool loading;
  final VoidCallback? onPressed;

  /// The plan or the trial is not known yet: the key is drawn whole, lit, and
  /// only its words are a bone, in the key's own ink.
  final bool labelPending;

  /// The second voice: a plain key on the night, for an action that is not
  /// the purchase (asking the store again).
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: GestureDetector(
        onTap: enabled ? onPressed : null,
        behavior: HitTestBehavior.opaque,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: onPressed == null && !labelPending ? 0.45 : 1,
          child: Container(
            height: 56,
            decoration: quiet
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: AppColors.white.withValues(alpha: 0.08),
                    border: Border.all(
                      color: AppColors.white.withValues(alpha: 0.16),
                      width: 0.6,
                    ),
                  )
                : BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AppColors.paywallAccentLight,
                        AppColors.paywallAccent,
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.paywallAccent.withValues(alpha: 0.32),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                        spreadRadius: -8,
                      ),
                    ],
                  ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (!quiet)
                    Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        height: 1,
                        color: AppColors.white.withValues(alpha: 0.5),
                      ),
                    ),
                  Center(
                    child: loading
                        ? CupertinoActivityIndicator(
                            color: quiet
                                ? AppColors.paywallLabel
                                : AppColors.paywallInk,
                          )
                        : Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: BoneSwap(
                              pending: labelPending,
                              alignment: Alignment.center,
                              bone: Skeleton(
                                active: labelPending,
                                ink: quiet
                                    ? AppColors.paywallLabel
                                    : AppColors.paywallInk,
                                dark: quiet,
                                child: Bone.text(
                                  const TextStyle(fontSize: 17),
                                  width: 190,
                                ),
                              ),
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                  color: quiet
                                      ? AppColors.paywallLabel
                                      : AppColors.paywallInk,
                                ),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Nothing to pay today", under the trial's button.
class _Reassurance extends StatelessWidget {
  const _Reassurance({required this.text, this.lit = true});

  final String text;

  /// The trial's line is lit, in the light's amber; the line of an offer
  /// paid from today is not.
  final bool lit;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          CupertinoIcons.checkmark_shield_fill,
          size: 14,
          color: lit
              ? AppColors.paywallAccentLight
              : AppColors.paywallSecondary,
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.paywallLabel,
          ),
        ),
      ],
    );
  }
}

/// A footer link with a 44 pt touch target.
class _FooterLink extends StatelessWidget {
  final VoidCallback? onTap;
  final Widget child;

  const _FooterLink({super.key, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
        child: child,
      ),
    );
  }
}

class _LinkSeparator extends StatelessWidget {
  const _LinkSeparator();

  @override
  Widget build(BuildContext context) {
    return const Text(
      '·',
      style: TextStyle(fontSize: 12, color: AppColors.paywallTertiary),
    );
  }
}
