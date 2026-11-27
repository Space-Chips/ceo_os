import 'dart:async';
import 'dart:math';

import 'package:flutter/cupertino.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';

/// A line the narrator has not said yet, held as a function of the language
/// rather than as a finished sentence.
///
/// A conversation that accumulates rendered text cannot follow a language
/// switch: everything already on screen stays in the language it was written
/// in and only the next line moves. Keeping the *unsaid* form — a key, or this
/// — means the whole conversation re-reads itself the moment the toggle is
/// used, mid-sentence included.
typedef NarratedLine = String Function(bool isFr);

/// A single line of text that types itself out character by character at a
/// deliberately uneven, human pace (with a small extra beat after punctuation).
/// When [text] changes, it re-types the new line from scratch — so a caller
/// can drive a "narrator" across steps by simply feeding it the current line —
/// unless [speechId] says it is the same line in another language, in which
/// case it carries on from where it was. Tap to reveal the full line instantly.
///
/// This is the reusable extraction of the welcome-intro "conversation that
/// types itself" engine, so the same narrator voice can accompany the user
/// through onboarding, the control-center setup, and the per-app demos.
class TypingNarrator extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final int minCharMs;
  final int maxCharMs;
  final bool showCaret;

  /// Which utterance this is, independent of the language it is said in.
  ///
  /// [text] changing means one of two very different things, and the narrator
  /// cannot tell them apart on its own:
  ///
  ///  * a *new* line — the step advanced, the demo moved on. Type it from the
  ///    first character.
  ///  * the *same* line, re-said in another language, because the user just
  ///    used the language toggle mid-sentence. Starting over there would throw
  ///    away what they already read and stall the conversation.
  ///
  /// So a caller that narrates keyed lines passes the key here: same
  /// [speechId] + different [text] means "rephrased", and the narrator picks
  /// the new line up at the same fraction it had reached in the old one — the
  /// sentence changes language under the reader without losing its place or
  /// its rhythm. Left null, every text change is a new line, as before.
  final Object? speechId;

  /// Called once the current [text] has finished typing.
  final VoidCallback? onComplete;

  /// Called on every character. Lets a scrolling parent follow the text as it
  /// is written instead of jumping to the end of a finished paragraph.
  final VoidCallback? onProgress;

  const TypingNarrator({
    super.key,
    required this.text,
    this.style,
    // Reading pace, not typing pace. This is a spoken presentation: too fast
    // and it stops being clear, too slow and it drags. 32–68 lands at roughly
    // twenty characters a second — quicker than the original 38–82, but the
    // fix for the dead air was cutting the silence *after* a line, not
    // hurrying the line itself.
    this.minCharMs = 32,
    this.maxCharMs = 68,
    // Off by default. The blinking block reads as a terminal, not as someone
    // speaking — and once the text is already appearing character by character
    // it adds nothing but a flicker to follow. Callers that genuinely want the
    // terminal look ask for it.
    this.showCaret = false,
    this.speechId,
    this.onComplete,
    this.onProgress,
  });

  @override
  State<TypingNarrator> createState() => _TypingNarratorState();

  /// The extra beat left after a punctuation mark, so it reads like speech
  /// rather than a machine spitting characters.
  static int pauseAfter(String character) => switch (character) {
    '.' || '!' || '?' => 380,
    ',' || ':' || '—' => 200,
    _ => 0,
  };

  /// How long [line] takes to say, in milliseconds.
  ///
  /// Exposed because the demos size their phases from it: a phase exists to
  /// carry one gesture and one sentence, and holding past both is exactly the
  /// dead air the demos kept being accused of. Deriving it here means the
  /// pacing can never drift from the narrator's real speed — change the
  /// constants above and every phase length follows.
  static Duration speechDuration(String line) {
    var ms = 0;
    for (final character in line.split('')) {
      ms += (32 + 68) ~/ 2;
      ms += pauseAfter(character);
    }
    return Duration(milliseconds: ms);
  }
}

class _TypingNarratorState extends State<TypingNarrator> {
  final _random = Random();
  Timer? _typeTimer;
  Timer? _caretTimer;
  int _typed = 0;
  bool _caretOn = true;

  @override
  void initState() {
    super.initState();
    _startTyping();
    // No timer at all when there is no caret: it used to rebuild this widget
    // every 480ms forever, which is also why `pumpAndSettle` never converged on
    // any screen carrying a narrator.
    if (widget.showCaret) {
      _caretTimer = Timer.periodic(const Duration(milliseconds: 480), (_) {
        if (mounted) setState(() => _caretOn = !_caretOn);
      });
    }
  }

  @override
  void didUpdateWidget(covariant TypingNarrator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text) return;
    final rephrased =
        widget.speechId != null && widget.speechId == oldWidget.speechId;
    if (rephrased && oldWidget.text.isNotEmpty) {
      // Same sentence, other language. Keep the *proportion* read rather than
      // the character count: French runs about a fifth longer than English, so
      // carrying the raw index over would jump backwards mid-line one way and
      // overshoot the other.
      final read = _typed / oldWidget.text.length;
      _typed = (read * widget.text.length).round().clamp(0, widget.text.length);
    } else {
      _typed = 0;
    }
    _startTyping();
  }

  void _startTyping() {
    _typeTimer?.cancel();
    if (_typed >= widget.text.length) {
      // A finished line that was rephrased is finished in the new language
      // too — but the caller is waiting on this inside its own build, so it
      // cannot be told until the frame is out.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _typed >= widget.text.length) widget.onComplete?.call();
      });
      return;
    }
    _tick();
  }

  void _tick() {
    if (!mounted) return;
    if (_typed >= widget.text.length) {
      widget.onComplete?.call();
      return;
    }
    setState(() => _typed += 1);
    widget.onProgress?.call();
    final base =
        widget.minCharMs +
        _random.nextInt(max(1, widget.maxCharMs - widget.minCharMs));
    _typeTimer = Timer(
      Duration(
        milliseconds: base + TypingNarrator.pauseAfter(widget.text[_typed - 1]),
      ),
      _tick,
    );
  }

  void _completeInstantly() {
    if (_typed >= widget.text.length) return;
    _typeTimer?.cancel();
    setState(() => _typed = widget.text.length);
    widget.onComplete?.call();
  }

  @override
  void dispose() {
    _typeTimer?.cancel();
    _caretTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style =
        widget.style ??
        AppTypography.headline.copyWith(
          fontSize: 19,
          height: 1.32,
          fontWeight: FontWeight.w700,
          color: AppColors.label,
          letterSpacing: -0.2,
        );
    final shown = widget.text.substring(0, _typed.clamp(0, widget.text.length));
    final typing = _typed < widget.text.length;
    return GestureDetector(
      onTap: typing ? _completeInstantly : null,
      behavior: HitTestBehavior.opaque,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: shown),
            if (widget.showCaret && typing && _caretOn)
              TextSpan(
                text: ' ▍',
                style: style.copyWith(color: AppColors.primaryOrange),
              ),
          ],
        ),
        style: style,
      ),
    );
  }
}

/// An accumulating narrator "conversation": previous lines settle and stay
/// (dimmed), the newest types itself, and the view scrolls to follow — the same
/// feel as the welcome intro, but driven by a growing [lines] list so the same
/// voice can accompany a whole multi-step flow. Give it a capped [maxHeight] so
/// it shares the screen with interactive content below.
/// Who said it.
enum NarratorVoice { narrator, user }

/// One utterance in the conversation.
///
/// The conversation carries both voices because it is one conversation. The
/// welcome intro used to keep its own typing engine and its own reply bubbles
/// purely so the user could answer back; that was a second narrator living
/// beside this one, and the two drifted. There is one now, and it can hear.
class NarratorEntry {
  final String text;
  final NarratorVoice voice;

  const NarratorEntry.narrator(this.text) : voice = NarratorVoice.narrator;
  const NarratorEntry.user(this.text) : voice = NarratorVoice.user;
}

class NarratorConversation extends StatefulWidget {
  final List<NarratorEntry> entries;
  final double maxHeight;
  final TextStyle? activeStyle;

  /// Called when the newest line has finished typing — so a caller can hold
  /// back the next line, or a button, until the narrator has actually spoken.
  final VoidCallback? onLineComplete;

  const NarratorConversation({
    super.key,
    required this.entries,
    // Roughly six lines of the active style: enough that a long sentence is
    // written *inside* the visible area instead of appearing as a finished
    // block once the scroll catches up.
    this.maxHeight = 210,
    this.activeStyle,
    this.onLineComplete,
  });

  @override
  State<NarratorConversation> createState() => _NarratorConversationState();
}

class _NarratorConversationState extends State<NarratorConversation> {
  final ScrollController _scroll = ScrollController();

  /// The narrator that is speaking now, so a tap anywhere in the conversation can
  /// finish its line.
  final GlobalKey<_TypingNarratorState> _narratorKey =
      GlobalKey<_TypingNarratorState>();

  /// A tap on the conversation finishes the line being typed at once. The tap
  /// used to land only on the text itself, so the orb and the space beside a
  /// short line were dead, and a reply waited for the whole line to be written.
  void _completeLine() => _narratorKey.currentState?._completeInstantly();

  @override
  void didUpdateWidget(covariant NarratorConversation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entries.length != widget.entries.length) _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// Keeps the newest text glued to the bottom edge *while it is being typed*.
  /// Animating here would lag behind the characters and the tail of a long line
  /// would land as a block the user never saw appear.
  void _pinToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      if (_scroll.position.pixels < max) _scroll.jumpTo(max);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entries.isEmpty) return const SizedBox.shrink();
    final active =
        widget.activeStyle ??
        AppTypography.headline.copyWith(
          fontSize: 21,
          height: 1.3,
          fontWeight: FontWeight.w800,
          color: AppColors.label,
          letterSpacing: -0.3,
        );
    final settled = active.copyWith(
      color: AppColors.secondaryLabel.withValues(alpha: 0.5),
      fontWeight: FontWeight.w700,
    );
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _completeLine,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2, right: 12),
            child: NarratorMark(size: 32),
          ),
          Expanded(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: widget.maxHeight),
              child: SingleChildScrollView(
                controller: _scroll,
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int i = 0; i < widget.entries.length - 1; i++)
                      _SettledEntry(entry: widget.entries[i], style: settled),
                    // The user's own words are never typed out at them: they
                    // wrote them, so they land whole, the way a sent message
                    // does. Only the narrator speaks.
                    if (widget.entries.last.voice == NarratorVoice.user)
                      _SettledEntry(
                        entry: widget.entries.last,
                        style: settled,
                        dim: false,
                      )
                    else
                      TypingNarrator(
                        key: _narratorKey,
                        // Identity is the line's position in the conversation,
                        // not its text: reaching line 4 is a new utterance, line
                        // 4 switching to French is the same one, said
                        // differently.
                        speechId: widget.entries.length,
                        text: widget.entries.last.text,
                        style: active,
                        onProgress: _pinToBottom,
                        onComplete: () {
                          _scrollToBottom();
                          widget.onLineComplete?.call();
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One utterance that is no longer being spoken.
///
/// The narrator's past lines recede; the user's answers stay on their own side
/// and keep their weight, because they are the only thing in this conversation
/// the user actually decided.
class _SettledEntry extends StatelessWidget {
  final NarratorEntry entry;
  final TextStyle style;
  final bool dim;

  const _SettledEntry({
    required this.entry,
    required this.style,
    this.dim = true,
  });

  @override
  Widget build(BuildContext context) {
    if (entry.voice == NarratorVoice.narrator) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(entry.text, style: style),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: AppColors.white.withValues(alpha: dim ? 0.06 : 0.10),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            entry.text,
            style: style.copyWith(
              color: AppColors.label.withValues(alpha: dim ? 0.55 : 0.9),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// The narrator's face: the WakeApp mark, the app's own icon, so the voice
/// guiding the user is plainly the app's. It breathes slowly while on screen,
/// with no glow: a halo around a sparkle is the stock look of an AI assistant,
/// and the silver gradient behind it was the look taken off the buttons (L42).
class NarratorMark extends StatefulWidget {
  final double size;
  const NarratorMark({super.key, this.size = 30});

  /// A small copy of the app icon (assets/logo.png), enough for the largest
  /// mark at 3x.
  static const String asset = 'assets/brand/wakeapp_mark.png';

  /// Decodes the mark ahead of the first screen that shows the narrator.
  static Future<void> precache(BuildContext context) =>
      precacheImage(const AssetImage(asset), context);

  @override
  State<NarratorMark> createState() => _NarratorMarkState();
}

class _NarratorMarkState extends State<NarratorMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // The icon's own corner, a little under a quarter of its side.
    final radius = BorderRadius.circular(widget.size * 0.24);
    final mark = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: AppColors.label.withValues(alpha: 0.12),
          width: 0.5,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        // The icon's own dark ground stands in while the picture decodes, so
        // the first frame never shows an empty outline (it is also decoded
        // ahead, at launch: see [NarratorMark.precache]).
        child: ColoredBox(
          color: const Color(0xFF17181B),
          child: Image.asset(
            NarratorMark.asset,
            width: widget.size,
            height: widget.size,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
          ),
        ),
      ),
    );
    if (still) return SizedBox.square(dimension: widget.size, child: mark);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_controller.value);
        return SizedBox.square(
          dimension: widget.size,
          child: Center(
            child: Transform.scale(scale: 0.97 + 0.03 * t, child: child),
          ),
        );
      },
      child: mark,
    );
  }
}
