import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';

import 'package:provider/provider.dart';

import '../core/providers/language_provider.dart';
import '../core/theme/app_colors.dart';

/// Loading placeholders that take the shape of the page they stand in for.
///
/// The rules every page skeleton follows (L34):
///
/// - What is known before the data — background, header, section titles, the
///   frames of the cards — is drawn for real, with the page's own widgets.
///   Only what the data fills becomes a [Bone].
/// - A bone has the size of what it replaces. A text bone takes the line box of
///   the real text style, so stacked lines keep the page's rhythm.
/// - One light sweeps across the whole page rather than each bone on its own,
///   and it holds still when the system asks for reduced motion.
/// - The page fades from its skeleton to its content ([SkeletonSwap]); in a
///   page that is only partly known, each pending slot fades on its own
///   ([BoneSwap]) under one [Skeleton].
///
/// Spinners remain only inside a control that is busy with an action (a
/// button, a row being saved): there the wait belongs to the control, not to
/// the page.
class Skeleton extends StatefulWidget {
  const Skeleton({
    super.key,
    required this.child,
    this.active = true,
    this.ink,
    this.dark,
  });

  final Widget child;

  /// Whether the light moves. A page that is only partly known stays wrapped
  /// in one [Skeleton] and turns it off once nothing is left to wait for, so
  /// no frame is scheduled for bones that are gone.
  final bool active;

  /// The text colour the bones are drawn from, for a surface that does not
  /// follow the theme (the paywall's night). Defaults to the theme's text.
  final Color? ink;

  /// Whether that surface is dark. Defaults to the theme's.
  final bool? dark;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  /// The skeleton this one sits in, if any. A skeleton inside another (a
  /// component with its own, such as the screen-time hub, inside a page that
  /// has one) adds no light of its own: its bones take the page's, so one band
  /// still crosses the whole page.
  _SkeletonState? _outer;

  /// Whether this skeleton currently asks its outer one to keep the light on.
  bool _lending = false;

  /// Inner skeletons that still wait for their data.
  int _innerActive = 0;

  bool get _reduced => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  bool get _still => !(widget.active || _innerActive > 0) || _reduced;

  void _drive() {
    if (_outer != null || _still) {
      _sweep
        ..stop()
        ..value = 0;
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  void _innerChanged(int delta) {
    if (!mounted) return;
    setState(() => _innerActive += delta);
    _drive();
  }

  /// Tells the outer skeleton, after this frame, whether this one waits.
  void _syncLending() {
    final lend = widget.active && _outer != null;
    if (lend == _lending) return;
    _lending = lend;
    final outer = _outer;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      outer?._innerChanged(lend ? 1 : -1);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final outer = context
        .dependOnInheritedWidgetOfExactType<_SkeletonScope>()
        ?.owner;
    if (outer != _outer) {
      if (_lending) {
        final previous = _outer;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => previous?._innerChanged(-1),
        );
        _lending = false;
      }
      _outer = outer;
    }
    _syncLending();
    _drive();
  }

  @override
  void didUpdateWidget(Skeleton old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      _syncLending();
      _drive();
    }
  }

  @override
  void dispose() {
    if (_lending) {
      final outer = _outer;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => outer?._innerChanged(-1),
      );
    }
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = _BonePalette.of(
      ink: widget.ink ?? AppColors.label,
      dark: widget.dark ?? AppColors.isDark,
    );
    final outer = _outer;
    final Widget scope = outer != null
        // Inside another skeleton: its light and its frame, this palette.
        ? _SkeletonScope(
            owner: this,
            sweep: outer._sweep,
            still: !widget.active || outer._still,
            palette: palette,
            child: widget.child,
          )
        : _SkeletonScope(
            owner: this,
            sweep: _sweep,
            still: _still,
            palette: palette,
            child: _SweepFrame(child: widget.child),
          );
    // Always the same wrapper, only its label changes: swapping the widget
    // above the page would rebuild the whole page when the wait ends.
    return Semantics(
      container: widget.active,
      label: widget.active ? _loadingLabel(context) : null,
      child: scope,
    );
  }

  String _loadingLabel(BuildContext context) {
    final code = Provider.of<LanguageProvider?>(
      context,
      listen: false,
    )?.languageCode;
    return code == 'en' ? 'Loading' : 'Chargement';
  }
}

/// Fades a page from its skeleton to its content.
///
/// The skeleton is built only while [loading], the content only once it is
/// done; under reduced motion the swap is immediate.
class SkeletonSwap extends StatelessWidget {
  const SkeletonSwap({
    super.key,
    required this.loading,
    required this.skeleton,
    required this.child,
  });

  final bool loading;
  final WidgetBuilder skeleton;
  final WidgetBuilder child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedSwitcher(
      duration: still ? Duration.zero : const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      child: loading
          ? KeyedSubtree(
              key: const ValueKey('skeleton'),
              child: Skeleton(child: Builder(builder: skeleton)),
            )
          : KeyedSubtree(
              key: const ValueKey('content'),
              child: Builder(builder: child),
            ),
    );
  }
}

/// Fades one slot of a page that is partly known, from its bone to its
/// content. The page around it stays wrapped in a single [Skeleton], so the
/// light crosses every pending slot as one band.
class BoneSwap extends StatelessWidget {
  const BoneSwap({
    super.key,
    required this.pending,
    required this.bone,
    required this.child,
    this.alignment = AlignmentDirectional.topStart,
  });

  final bool pending;
  final Widget bone;
  final Widget child;

  /// Where the bone and the content sit in the slot while they cross-fade,
  /// and where the content stays: at the start of the line by default, like
  /// text; centred for a slot that is centred on the page.
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedSwitcher(
      duration: still ? Duration.zero : const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) =>
          Stack(alignment: alignment, children: [...previous, ?current]),
      child: KeyedSubtree(
        key: ValueKey(pending),
        child: pending ? bone : child,
      ),
    );
  }
}

/// A placeholder for one piece of data.
class Bone extends StatelessWidget {
  /// A block: a picture, a chart, a control whose content is not known yet.
  const Bone({super.key, this.width, required this.height, this.radius = 8})
    : _text = false,
      _corner = null,
      style = null;

  /// A disc: an avatar, a medal, an icon that depends on the data.
  const Bone.circle({super.key, required double size})
    : width = size,
      height = size,
      radius = size / 2,
      _text = false,
      _corner = null,
      style = null;

  /// One line of text in [style]: the bone occupies the line the real text
  /// would take (measured, at the device's text size) and draws a bar a little
  /// taller than its lowercase letters, so lines stacked like the real text
  /// keep its spacing to the point.
  ///
  /// [corner] replaces the rounded ends of a line: a large figure (a streak,
  /// a score) reads as a number in a rounded block, as a word in a pill.
  Bone.text(TextStyle this.style, {super.key, this.width, double? corner})
    : _text = true,
      _corner = corner,
      height = (style.fontSize ?? 14) * 0.7,
      radius = (style.fontSize ?? 14) * 0.7 / 2;

  /// Width of the bone; null takes all the width it is given.
  final double? width;

  /// Height of the drawn bar.
  final double height;
  final double radius;
  final bool _text;
  final double? _corner;

  /// The text style a text bone stands for.
  final TextStyle? style;

  /// The height of one laid-out line of [style], as the real text gets it
  /// (line heights land on whole points, and follow the text size setting).
  double _lineBox(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        text: 'Hg',
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
      maxLines: 1,
    )..layout();
    final line = painter.height;
    painter.dispose();
    return line;
  }

  @override
  Widget build(BuildContext context) {
    final bar = RepaintBoundary(child: _BoneBar(radius: radius));
    if (!_text) {
      return SizedBox(width: width, height: height, child: bar);
    }
    final scaler =
        MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
    final barHeight = scaler.scale(height);
    return SizedBox(
      width: width,
      height: _lineBox(context),
      child: Center(
        child: SizedBox(
          width: width,
          height: barHeight,
          child: RepaintBoundary(
            child: _BoneBar(radius: _corner ?? barHeight / 2),
          ),
        ),
      ),
    );
  }
}

/// Lines of a paragraph: full lines, then a shorter last one.
class BoneLines extends StatelessWidget {
  const BoneLines(
    this.style, {
    super.key,
    required this.count,
    this.lastLineFactor = 0.6,
  });

  final TextStyle style;
  final int count;
  final double lastLineFactor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          i == count - 1 && count > 1
              ? FractionallySizedBox(
                  widthFactor: lastLineFactor,
                  child: Bone.text(style),
                )
              : Bone.text(style),
      ],
    );
  }
}

// ─── The sweep ───────────────────────────────────────────────────────────────

class _SkeletonScope extends InheritedWidget {
  const _SkeletonScope({
    required this.owner,
    required this.sweep,
    required this.still,
    required this.palette,
    required super.child,
  });

  final _SkeletonState owner;
  final Animation<double> sweep;
  final bool still;
  final _BonePalette palette;

  static _SkeletonScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SkeletonScope>();

  @override
  bool updateShouldNotify(_SkeletonScope old) =>
      old.sweep != sweep || old.still != still || old.palette != palette;
}

/// Marks the box the light travels across: every bone measures itself against
/// it, so the sweep crosses the page as one band.
class _SweepFrame extends SingleChildRenderObjectWidget {
  const _SweepFrame({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSweepFrame();
}

class _RenderSweepFrame extends RenderProxyBox {}

class _BoneBar extends LeafRenderObjectWidget {
  const _BoneBar({required this.radius});

  final double radius;

  @override
  RenderObject createRenderObject(BuildContext context) {
    final scope = _SkeletonScope.of(context);
    return _RenderBone(
      radius: radius,
      sweep: scope?.sweep,
      still: scope?.still ?? true,
      palette: scope?.palette ?? _BonePalette.theme(),
    );
  }

  @override
  void updateRenderObject(BuildContext context, _RenderBone renderObject) {
    final scope = _SkeletonScope.of(context);
    renderObject
      ..radius = radius
      ..sweep = scope?.sweep
      ..still = scope?.still ?? true
      ..palette = scope?.palette ?? _BonePalette.theme();
  }
}

/// The two tones of a bone, read from the theme: the text colour at a low
/// opacity, so bones sit on any surface of any theme like faded text. The
/// passing light is always the brighter tone: more ink on a dark theme, less
/// on a light one.
@immutable
class _BonePalette {
  const _BonePalette(this.base, this.light);

  factory _BonePalette.of({required Color ink, required bool dark}) => dark
      ? _BonePalette(ink.withValues(alpha: 0.08), ink.withValues(alpha: 0.16))
      : _BonePalette(ink.withValues(alpha: 0.16), ink.withValues(alpha: 0.06));

  factory _BonePalette.theme() =>
      _BonePalette.of(ink: AppColors.label, dark: AppColors.isDark);

  final Color base;
  final Color light;

  @override
  bool operator ==(Object other) =>
      other is _BonePalette && other.base == base && other.light == light;

  @override
  int get hashCode => Object.hash(base, light);
}

class _RenderBone extends RenderBox {
  _RenderBone({
    required double radius,
    required Animation<double>? sweep,
    required bool still,
    required _BonePalette palette,
  }) : _radius = radius,
       _sweep = sweep,
       _still = still,
       _palette = palette;

  double _radius;
  set radius(double value) {
    if (value == _radius) return;
    _radius = value;
    markNeedsPaint();
  }

  Animation<double>? _sweep;
  set sweep(Animation<double>? value) {
    if (value == _sweep) return;
    if (attached) _sweep?.removeListener(markNeedsPaint);
    _sweep = value;
    if (attached) _sweep?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  bool _still;
  set still(bool value) {
    if (value == _still) return;
    _still = value;
    markNeedsPaint();
  }

  _BonePalette _palette;
  set palette(_BonePalette value) {
    if (value == _palette) return;
    _palette = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _sweep?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _sweep?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  _RenderSweepFrame? _frame() {
    RenderObject? node = parent;
    while (node != null) {
      if (node is _RenderSweepFrame) return node;
      node = node.parent;
    }
    return null;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final rect = offset & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(_radius));
    final paint = Paint()..color = _palette.base;
    final sweep = _sweep;
    final frame = _frame();
    if (!_still && sweep != null && frame != null && frame.hasSize) {
      // The band travels from beyond the left edge of the page to beyond its
      // right edge; each bone paints the slice of it that crosses its box.
      final width = frame.size.width;
      final band = width * 0.55;
      final centre =
          -band + (width + band * 2) * Curves.easeInOut.transform(sweep.value);
      final origin = localToGlobal(Offset.zero, ancestor: frame);
      final start =
          Offset(centre - band / 2 - origin.dx, -origin.dy * 0.18) + offset;
      final end =
          Offset(
            centre + band / 2 - origin.dx,
            -origin.dy * 0.18 + band * 0.22,
          ) +
          offset;
      // With a shader the paint's own colour still scales its opacity: it
      // must be opaque, or the bone's alpha is applied twice.
      paint
        ..color = const Color(0xFF000000)
        ..shader = ui.Gradient.linear(
          start,
          end,
          [_palette.base, _palette.light, _palette.base],
          const [0, 0.5, 1],
        );
    }
    context.canvas.drawRRect(rrect, paint);
  }
}
