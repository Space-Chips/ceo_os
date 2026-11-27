import 'package:flutter/foundation.dart';

/// Whether the in-app diagnostic screens are reachable.
///
/// Two ways in, and the second one is the point.
///
/// Debug builds always have them. But the app is *used* in release — that is
/// how it has always been tested on a real phone — and some of what needs
/// checking only exists there: notification delivery on a locked screen,
/// Family Controls, real timing. Gating the tools on `kDebugMode` alone put
/// them exactly where they could not be used.
///
/// So a release build can opt in, explicitly, at compile time:
///
/// ```
/// flutter build ios --release --dart-define=DEBUG_TOOLS=true
/// ```
///
/// A production build passes no such flag, so this is `false` and the constant
/// folds away with everything behind it — the screens are not merely hidden,
/// they are not compiled in. There is no runtime switch a user could find, and
/// no way to ship them by forgetting something: shipping them takes an extra
/// argument, not the absence of one.
const bool kDebugToolsEnabled =
    kDebugMode || bool.fromEnvironment('DEBUG_TOOLS');
