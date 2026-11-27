/// Whether the user has already been given the Blackout briefing.
///
/// Persisted by `CeoModeProvider`, and read for one thing only: the briefing is
/// said once, before the first session, and never again.
///
/// [skipped] is a leftover from the three-page preparation flow this replaced,
/// which had a Skip button on every page. It is kept so a user who skipped that
/// flow is still recognised as having seen it rather than being handed the
/// briefing again — nothing writes it any more.
enum BlackoutPreparationStatus {
  notSeen('not_seen'),
  skipped('skipped'),
  completed('completed');

  const BlackoutPreparationStatus(this.storageValue);
  final String storageValue;

  static BlackoutPreparationStatus fromStorage(String? raw) {
    for (final value in values) {
      if (value.storageValue == raw) {
        return value;
      }
    }
    return BlackoutPreparationStatus.notSeen;
  }
}
