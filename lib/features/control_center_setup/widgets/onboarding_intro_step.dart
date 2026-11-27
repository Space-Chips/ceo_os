import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../components/liquid_button.dart';
import '../../../components/typing_narrator.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../screen_time_manager/screen_time_hub.dart' show durationLabel;
import '../control_center_setup_models.dart';
import '../control_center_setup_view_model.dart';

/// What the intro is waiting on, if anything.
enum _Ask { none, name, hours }

/// One moment of the opening script.
class _Beat {
  final NarratedLine? line;
  final _Ask ask;
  final Duration pauseAfter;

  const _Beat.say(this.line, {this.pauseAfter = Duration.zero})
    : ask = _Ask.none;

  const _Beat.askFor(this.ask, this.line)
    : pauseAfter = Duration.zero;
}

/// The opening of the onboarding — now a step of it rather than a screen before
/// it.
///
/// It used to be a separate route with its own typing engine, its own settled
/// lines and its own reply bubbles: a second narrator, which is why arriving at
/// the control centre felt like starting a new conversation with someone else.
/// This owns only the script and the two questions; the narrator upstairs does
/// the talking, and the conversation simply carries on into the next step.
class OnboardingIntroStep extends StatefulWidget {
  /// Adds an utterance to the shared conversation.
  final void Function(String key, NarratedLine line, {bool fromUser}) onNarrate;

  /// The script has run out: the user confirmed, and setup proper begins.
  final VoidCallback onContinue;

  /// True once the newest line has finished being written. The script waits on
  /// it rather than on a timer, so a long line is never cut off by the next.
  final bool lineSettled;

  const OnboardingIntroStep({
    super.key,
    required this.onNarrate,
    required this.onContinue,
    required this.lineSettled,
  });

  @override
  State<OnboardingIntroStep> createState() => _OnboardingIntroStepState();
}

class _OnboardingIntroStepState extends State<OnboardingIntroStep> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _hours = TextEditingController();
  final FocusNode _nameFocus = FocusNode();
  final FocusNode _hoursFocus = FocusNode();

  /// The app's provider, not a new one: `t()` reads the live language, so the
  /// script's closures follow a mid-flow language switch the way every other
  /// line in this conversation does.
  LanguageProvider? _language;

  int _index = -1;
  _Ask _waitingOn = _Ask.none;
  bool _finished = false;
  Timer? _pause;

  double? _hoursValue;

  @override
  void initState() {
    super.initState();
    // After the first frame: on a cold launch the native splash is still up
    // until Flutter paints, and a script started before that plays out behind
    // it — the user only ever sees the finished state.
    WidgetsBinding.instance.addPostFrameCallback((_) => _advance());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _language = context.read<LanguageProvider>();
  }

  @override
  void didUpdateWidget(covariant OnboardingIntroStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.lineSettled && widget.lineSettled) _scheduleNext();
  }

  @override
  void dispose() {
    _pause?.cancel();
    _name.dispose();
    _hours.dispose();
    _nameFocus.dispose();
    _hoursFocus.dispose();
    super.dispose();
  }

  // ── The script ──────────────────────────────────────────────────────────

  String _t(String key) => _language?.t(key) ?? key;

  double get _safeHours => (_hoursValue ?? 0) <= 0 ? 3 : _hoursValue!;

  late final List<_Beat> _beats = [
    _Beat.say((_) => _t('welcome_line_1')),
    _Beat.say(
      (_) => _t('welcome_line_2'),
      pauseAfter: const Duration(milliseconds: 750),
    ),
    _Beat.say(
      (_) => _t('welcome_line_3'),
      pauseAfter: const Duration(milliseconds: 1300),
    ),
    _Beat.say((_) => _t('welcome_line_4')),
    _Beat.say((_) => _t('welcome_line_5')),
    _Beat.askFor(_Ask.name, (_) => _t('welcome_name_prompt')),
    _Beat.say(_greeting, pauseAfter: const Duration(milliseconds: 700)),
    _Beat.askFor(_Ask.hours, (_) => _t('welcome_screentime_prompt')),
    // From here to the hand-over, every pause is about 20% shorter than the
    // rest of the script. This stretch is the arithmetic — days, then years —
    // and it lands as a sequence: held as long as the opening lines, the user
    // has finished reading and is waiting on the app between each number.
    _Beat.say(
      (isFr) => isFr ? 'Ok. Petit calcul.' : 'Ok. Quick maths.',
      pauseAfter: const Duration(milliseconds: 560),
    ),
    _Beat.say(_yearLine, pauseAfter: const Duration(milliseconds: 1400)),
    _Beat.say(_lifeLine, pauseAfter: const Duration(milliseconds: 1500)),
    _Beat.say(
      (isFr) => isFr
          ? 'Ces années méritent mieux, non ?'
          : 'Those years deserve better, right?',
      pauseAfter: const Duration(milliseconds: 820),
    ),
    _Beat.say((_) => _lastLine()),
  ];

  /// The line that hands over to the walk: "Assez parlé. On construit ton app."
  String _lastLine() {
    final name = _name.text.trim();
    return name.isEmpty
        ? _t('l19_intro_last')
        : _t('l19_intro_last_named').replaceFirst('{name}', name);
  }

  /// Greets by the name just typed, and never "Nice to meet you, ."
  String _greeting(bool isFr) {
    final name = _name.text.trim();
    if (name.isEmpty) return isFr ? 'Enchanté.' : 'Nice to meet you.';
    return isFr ? 'Enchanté, $name.' : 'Nice to meet you, $name.';
  }

  /// The sum in the app's own duration format, the way the goal line after it
  /// writes the same amount. The language is in place before any line is said.
  String _yearLine(bool isFr) {
    final duration = durationLabel(_language!, (_safeHours * 60).round());
    final days = wakingDaysPerYear(_safeHours);
    return isFr
        ? '$duration par jour × 365 = $days jours entiers par an.'
        : '$duration a day × 365 = $days full days a year.';
  }

  String _lifeLine(bool isFr) {
    // The same day as the line above. Two definitions of "a day" one sentence
    // apart would make the second number look invented.
    final years = (75 * _safeHours / kWakingHoursPerDay).round();
    return isFr
        ? 'Sur une vie entière ? $years ans. Envolés.'
        : 'Over a lifetime? $years years. Gone.';
  }

  // ── Running it ──────────────────────────────────────────────────────────

  void _scheduleNext() {
    if (_index < 0 || _index >= _beats.length) return;
    final beat = _beats[_index];
    if (beat.ask != _Ask.none) {
      setState(() => _waitingOn = beat.ask);
      final focus = beat.ask == _Ask.name ? _nameFocus : _hoursFocus;
      WidgetsBinding.instance.addPostFrameCallback((_) => focus.requestFocus());
      return;
    }
    if (_index == _beats.length - 1) {
      setState(() => _finished = true);
      return;
    }
    _pause?.cancel();
    _pause = Timer(beat.pauseAfter, _advance);
  }

  void _advance() {
    if (!mounted) return;
    _index++;
    if (_index >= _beats.length) return;
    setState(() => _waitingOn = _Ask.none);
    widget.onNarrate('intro:$_index', _beats[_index].line!);
  }

  void _submitName() {
    final name = _name.text.trim();
    _nameFocus.unfocus();
    context.read<ControlCenterSetupViewModel>().setName(name);
    if (name.isNotEmpty) {
      widget.onNarrate('intro:reply-name', (_) => name, fromUser: true);
    }
    _advance();
  }

  void _submitHours() {
    final raw = _hours.text.trim();
    final match = RegExp(r'\d+([.,]\d+)?').firstMatch(raw);
    final parsed = match == null
        ? null
        : double.tryParse(match.group(0)!.replaceAll(',', '.'));
    if (parsed == null || parsed <= 0) return;
    _hoursValue = parsed;
    _hoursFocus.unfocus();
    // Pushed to the walk as well, so the goal step and the aperçu read the same
    // figure the intro just used.
    context.read<ControlCenterSetupViewModel>().setDeclaredHours(parsed);
    widget.onNarrate('intro:reply-hours', (_) => raw, fromUser: true);
    _advance();
  }

  // ── What the step shows under the conversation ──────────────────────────

  @override
  Widget build(BuildContext context) => Padding(
    // The step area runs edge to edge; the conversation above it carries its
    // own margin. Without this the answer field's send button sits half off
    // the screen.
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: _content(),
  );

  Widget _content() {
    if (_waitingOn == _Ask.name) {
      return _AnswerRow(
        controller: _name,
        focusNode: _nameFocus,
        placeholder: _t('welcome_name_placeholder'),
        onSubmit: _submitName,
      );
    }
    if (_waitingOn == _Ask.hours) {
      return _AnswerRow(
        controller: _hours,
        focusNode: _hoursFocus,
        placeholder: _t('welcome_screentime_placeholder'),
        onSubmit: _submitHours,
        keyboardType: TextInputType.number,
        capitalize: false,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          _MaxHoursFormatter(),
        ],
      );
    }
    if (_finished && widget.lineSettled) {
      return LiquidButton(
        label: _t('l19_intro_go'),
        fullWidth: true,
        onPressed: widget.onContinue,
      );
    }
    return const SizedBox.shrink();
  }
}

/// Nobody spends more than 24 hours a day on their phone.
class _MaxHoursFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) return newValue;
    final value = int.tryParse(newValue.text);
    if (value == null || value > 24) return oldValue;
    return newValue;
  }
}

class _AnswerRow extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final String placeholder;
  final VoidCallback onSubmit;
  final TextInputType? keyboardType;
  final bool capitalize;
  final List<TextInputFormatter>? inputFormatters;

  const _AnswerRow({
    required this.controller,
    required this.focusNode,
    required this.placeholder,
    required this.onSubmit,
    this.keyboardType,
    this.capitalize = true,
    this.inputFormatters,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: AppColors.surface.withValues(alpha: 0.28),
              border: Border.all(
                color: AppColors.primaryOrange.withValues(alpha: 0.4),
              ),
            ),
            child: CupertinoTextField(
              controller: controller,
              focusNode: focusNode,
              placeholder: placeholder,
              autocorrect: false,
              keyboardType: keyboardType,
              inputFormatters: inputFormatters,
              textCapitalization: capitalize
                  ? TextCapitalization.words
                  : TextCapitalization.none,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => onSubmit(),
              decoration: const BoxDecoration(),
              style: AppTypography.body.copyWith(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: AppColors.label,
              ),
              placeholderStyle: AppTypography.body.copyWith(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: AppColors.tertiaryLabel,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: onSubmit,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primaryOrange,
            ),
            child: const Icon(
              CupertinoIcons.arrow_right,
              color: CupertinoColors.black,
              size: 20,
            ),
          ),
        ),
      ],
    );
  }
}
