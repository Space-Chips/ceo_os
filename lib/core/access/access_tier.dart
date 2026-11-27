/// The plan a user is on. The order matters: `free < pro < god`.
///
/// God is what the app used to call Premium: the entitlement RevenueCat still
/// names `premium`, so subscribers and already-installed versions are unchanged.
enum AccessTier {
  free,
  pro,
  god;

  bool atLeast(AccessTier other) => index >= other.index;

  /// The server speaks in lowercase words (`get_my_access().tier`). Anything
  /// else, including a tier this build has never heard of, is the free plan:
  /// access is only ever granted by a value we recognise.
  static AccessTier fromServer(Object? raw) {
    if (raw is! String) return AccessTier.free;
    return switch (raw.trim().toLowerCase()) {
      'god' => AccessTier.god,
      'pro' => AccessTier.pro,
      _ => AccessTier.free,
    };
  }

  /// The higher of two plans.
  static AccessTier highest(AccessTier a, AccessTier b) => a.atLeast(b) ? a : b;
}
