import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../components/ambient_backdrop.dart';
import '../../components/liquid_button.dart';
import '../../components/narrator_language_toggle.dart';
import '../../components/typing_narrator.dart';
import '../../core/providers/theme_provider.dart';

/// Shows the Blackout briefing and returns once the user has read it.
///
/// Pushed rather than presented as a sheet: it is the last thing the narrator
/// says, and a sheet with the session screen showing through would read as an
/// interruption rather than as a hand-off.
Future<void> showBlackoutBriefing(BuildContext context) async {
  await Navigator.of(context).push<void>(
    CupertinoPageRoute(
      fullscreenDialog: true,
      builder: (_) => const BlackoutBriefingScreen(),
    ),
  );
}

/// The one thing the user has to do by hand before a Blackout, said out loud.
///
/// This replaces a three-page preparation flow — a title screen, an animated
/// demo of a folder being made, and a four-line checklist — that existed to
/// deliver two sentences. The flow had a Skip button on every page, which is
/// what a flow gets when it is longer than what it has to say.
///
/// Built on the same beat as `screen_time_setup_screen.dart`: the narrator says
/// what is needed, the button appears once it has finished speaking, and that
/// is the whole screen. It is also where the narrator signs off — the setup
/// conversation the user has been reading since the welcome screen ends here,
/// on the first session, rather than trailing away.
class BlackoutBriefingScreen extends StatefulWidget {
  const BlackoutBriefingScreen({super.key});

  @override
  State<BlackoutBriefingScreen> createState() => _BlackoutBriefingScreenState();
}

class _BlackoutBriefingScreenState extends State<BlackoutBriefingScreen> {
  // The conversation is held as *keys*, never as sentences.
  //
  // Storing what was said in the language it was said in is what made the
  // language toggle useless mid-flow: the lines already on screen stayed
  // frozen in the old language and only the next one switched, which is
  // exactly the mixed-language screen this app was once rejected for. Keys
  // are language-free, so the whole conversation re-reads itself on a switch.

  /// Lines already on screen — the last one is the one being typed.
  final List<String> _spoken = [];

  /// Lines waiting for the current one to finish typing.
  final List<String> _queued = [];

  bool _done = false;

  @override
  void initState() {
    super.initState();
    // No provider is read here any more — the lines are resolved at build
    // time, so the conversation can start before the language is known, and
    // `didChangeDependencies` no longer has to guard against re-entry.
    _say(const ['what', 'how', 'bye']);
  }

  void _say(List<String> keys) {
    if (keys.isEmpty) return;
    setState(() {
      _done = false;
      _queued.addAll(keys);
      _spoken.add(_queued.removeAt(0));
    });
  }

  void _onLineComplete() {
    if (!mounted) return;
    if (_queued.isNotEmpty) {
      setState(() => _spoken.add(_queued.removeAt(0)));
      return;
    }
    setState(() => _done = true);
  }

  /// What the removed flow used to say, in three lines.
  ///
  /// The middle one carries the whole instruction the checklist spread over
  /// four steps: it is one gesture on the home screen, and naming the apps is
  /// more use than describing the drag.
  String _line(String key, bool isFr) {
    switch (key) {
      case 'what':
        return isFr
            ? 'Une dernière chose : quelques apps système restent visibles pendant un Blackout.'
            : 'One last thing: a few system apps stay visible during a Blackout.';
      case 'how':
        return isFr
            ? 'Regroupe-les dans un dossier — FaceTime, Plans, Fichiers, Maison, Localiser. Vingt secondes, une fois pour toutes.'
            : 'Put them in one folder — FaceTime, Maps, Files, Home, Find My. Twenty seconds, once and for all.';
      case 'bye':
      default:
        return isFr
            ? "Voilà, j'ai fini. À partir d'ici, c'est toi qui pilotes. Bon Blackout."
            : "And that's me done. From here, you're the one leading. Enjoy your Blackout.";
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    final isFr = NarratorLanguageToggle.watch(context);

    return AmbientBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Align(
                  alignment: Alignment.centerRight,
                  child: NarratorLanguageToggle(),
                ),
                const Spacer(),
                NarratorConversation(
                  entries: [
                    for (final key in _spoken)
                      NarratorEntry.narrator(_line(key, isFr)),
                  ],
                  maxHeight: 260,
                  onLineComplete: _onLineComplete,
                ),
                const Spacer(flex: 2),
                // The button keeps its space from the start so the conversation
                // never jumps when it appears.
                SizedBox(
                  height: 52,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 260),
                    opacity: _done ? 1 : 0,
                    child: IgnorePointer(
                      ignoring: !_done,
                      child: LiquidButton(
                        label: isFr
                            ? 'Lancer le Blackout'
                            : 'Start the Blackout',
                        fullWidth: true,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
