/// The vocabulary of the notification system: what kinds exist, which channel
/// and priority tier each belongs to, and where tapping one takes the user.
///
/// Adding a notification type = adding a [NotifKind] + its entry in
/// [kNotifCatalog]. Nothing else in the pipeline needs to change.
library;

/// Priority tier. Drives eviction when the pending-notification budget is tight,
/// and whether quiet hours / the daily cap apply.
enum NotifTier {
  /// Time-critical and user-configured (blackout end, limit reached).
  /// Never evicted, never silenced by quiet hours or the daily cap.
  p0,

  /// Same-day relevance (events, habits, streak at risk).
  p1,

  /// Digests and reports. First to go.
  p2,
}

/// User-facing grouping. One Android channel / iOS thread per value, so a user
/// can mute one kind of notification without muting the app.
///
/// Every value must be reachable from at least one [NotifKind]: the settings
/// screen renders one toggle per channel, so an unused value is a switch that
/// does nothing. A test enforces it.
enum NotifChannel { blocking, progression, agenda }

/// Every notification the app can send.
enum NotifKind {
  agendaEventSoon,
  agendaEveningSummary,
  blackoutEnded,
  pauseEnding,
  streakAtRisk,
  activationNudge,
  agendaMorning,
  agendaEventCluster,
  habitDue,

  /// An important task that has been sitting untouched for a day.
  taskStale,

  /// Yesterday's habits were never ticked off — asked the next morning.
  habitCatchUp,

  /// The free trial converts to a paid subscription in two days. A billing
  /// notice the paywall promised, so it is [NotifKindSpec.transactional].
  trialEnding,
}

class NotifKindSpec {
  /// Which user-facing group this belongs to.
  final NotifChannel channel;
  final NotifTier tier;

  /// Deep link applied when the notification is tapped.
  final String route;

  /// Start of this kind's reserved id range. Ranges are 10M apart and the
  /// per-entity offset is masked to 23 bits, so ids can never collide across
  /// kinds and stay well inside a 32-bit int.
  final int idBase;

  /// Who survives the daily cap when a tier holds more than it allows. Lower
  /// wins; equal values fall back to firing order.
  ///
  /// Without this, eviction inside a tier was chronological, which quietly
  /// meant "whatever happens latest in the day matters least". The streak
  /// reminder fires at 20:00 and was therefore the first thing dropped on any
  /// day with three habit reminders — the single notification most worth
  /// keeping, cut for the users most worth keeping.
  final int precedence;

  /// A notice the user was told, in so many words, they would receive — the
  /// reminder before a free trial turns into a charge. It exists to be seen, so
  /// none of the ways a notification normally gets thinned apply to it: not the
  /// 72 h window (the charge is 7 days out, and a window that only reaches it
  /// if the app is opened on the right days would drop it for exactly the
  /// users who forgot the app), not a muted channel, not quiet hours, not the
  /// daily cap.
  final bool transactional;

  const NotifKindSpec({
    required this.channel,
    required this.tier,
    required this.route,
    required this.idBase,
    required this.precedence,
    this.transactional = false,
  });
}

/// Precedence inside [NotifTier.p1], where the daily cap actually bites:
/// blocking resuming, then the streak, then the day's digest, then habits,
/// then individual events. Tiers that hold a single kind, or that the cap does
/// not apply to at all, carry 0.
const Map<NotifKind, NotifKindSpec> kNotifCatalog = {
  NotifKind.agendaEventSoon: NotifKindSpec(
    channel: NotifChannel.agenda,
    tier: NotifTier.p1,
    route: '/calendar',
    idBase: 10000000,
    precedence: 4,
  ),
  NotifKind.agendaEveningSummary: NotifKindSpec(
    channel: NotifChannel.agenda,
    tier: NotifTier.p2,
    route: '/calendar',
    idBase: 20000000,
    precedence: 0,
  ),
  NotifKind.blackoutEnded: NotifKindSpec(
    channel: NotifChannel.blocking,
    tier: NotifTier.p0,
    route: '/ceo-mode',
    idBase: 40000000,
    precedence: 0,
  ),
  // Ahead of everything else in P1 for the same reason blackout sits in P0:
  // blocking resuming is the product doing its job, not a reminder.
  NotifKind.pauseEnding: NotifKindSpec(
    channel: NotifChannel.blocking,
    tier: NotifTier.p1,
    route: '/screen-time-manager/blocking',
    idBase: 50000000,
    precedence: 0,
  ),
  // Lands on Blackout, not Rank: the way to save a streak is to run a session,
  // so the tap has to open the thing that does it.
  NotifKind.streakAtRisk: NotifKindSpec(
    channel: NotifChannel.progression,
    tier: NotifTier.p1,
    route: '/ceo-mode',
    idBase: 60000000,
    precedence: 1,
  ),
  // The only notification aimed at someone who has never used the product.
  // It sits above the streak in P1 because a user with no first session has no
  // streak to protect: the two can never compete, and if the cap is tight on
  // one of these three days, this is the notification that still has a job.
  NotifKind.activationNudge: NotifKindSpec(
    channel: NotifChannel.progression,
    tier: NotifTier.p1,
    route: '/ceo-mode',
    idBase: 30000000,
    precedence: 1,
  ),
  NotifKind.agendaMorning: NotifKindSpec(
    channel: NotifChannel.agenda,
    tier: NotifTier.p1,
    route: '/dashboard',
    idBase: 90000000,
    precedence: 2,
  ),
  // Replaces a burst of individual event reminders rather than adding to it,
  // so it outranks the individual reminders it stands in for.
  NotifKind.agendaEventCluster: NotifKindSpec(
    channel: NotifChannel.agenda,
    tier: NotifTier.p1,
    route: '/calendar',
    idBase: 100000000,
    precedence: 4,
  ),
  NotifKind.habitDue: NotifKindSpec(
    channel: NotifChannel.agenda,
    tier: NotifTier.p1,
    route: '/habits',
    idBase: 110000000,
    precedence: 3,
  ),
  // The product's whole argument is that important work loses to urgent work.
  // A crucial task still sitting there a day later is that argument happening,
  // so this ranks with habits rather than with the individual event reminders
  // it would otherwise sit beside.
  NotifKind.taskStale: NotifKindSpec(
    channel: NotifChannel.agenda,
    tier: NotifTier.p1,
    route: '/tasks',
    idBase: 120000000,
    precedence: 3,
  ),
  // Part of the morning briefing, so it shares the digest's precedence: on a
  // crowded morning the cap should thin these two together rather than let one
  // reliably starve the other.
  NotifKind.habitCatchUp: NotifKindSpec(
    channel: NotifChannel.agenda,
    tier: NotifTier.p1,
    route: '/habits',
    idBase: 130000000,
    precedence: 2,
  ),
  // Lands on the subscription screen, where "Manage" is one tap away: a warning
  // about a charge that cannot be acted on from the tap is half a warning.
  NotifKind.trialEnding: NotifKindSpec(
    channel: NotifChannel.progression,
    tier: NotifTier.p1,
    route: '/upgrade',
    idBase: 140000000,
    precedence: 0,
    transactional: true,
  ),
};

class NotifChannelSpec {
  final String id;

  /// Translation keys — resolved at channel-creation time, not hardcoded.
  final String nameKey;
  final String descriptionKey;

  /// Whether this channel may interrupt an iOS Focus mode. Only true where the
  /// notification is the product's core job (a block starting, a session ending).
  final bool timeSensitive;

  const NotifChannelSpec({
    required this.id,
    required this.nameKey,
    required this.descriptionKey,
    this.timeSensitive = false,
  });
}

const Map<NotifChannel, NotifChannelSpec> kNotifChannels = {
  NotifChannel.blocking: NotifChannelSpec(
    id: 'blocking',
    nameKey: 'notif_channel_blocking',
    descriptionKey: 'notif_channel_blocking_desc',
    timeSensitive: true,
  ),
  NotifChannel.progression: NotifChannelSpec(
    id: 'progression',
    nameKey: 'notif_channel_progression',
    descriptionKey: 'notif_channel_progression_desc',
  ),
  NotifChannel.agenda: NotifChannelSpec(
    id: 'agenda',
    nameKey: 'notif_channel_agenda',
    descriptionKey: 'notif_channel_agenda_desc',
  ),
};

/// A notification a source wants delivered. Sources emit these; the scheduler
/// decides which ones actually make it to the OS.
class NotifRequest {
  final NotifKind kind;

  /// Stable per-entity discriminator (an event id, a day key, an app bundle id).
  /// Two requests of the same kind and entity produce the same OS id, so a
  /// rebuild replaces rather than duplicates.
  final String entityKey;

  final String title;
  final String body;
  final DateTime when;

  const NotifRequest({
    required this.kind,
    required this.entityKey,
    required this.title,
    required this.body,
    required this.when,
  });

  NotifKindSpec get spec => kNotifCatalog[kind]!;
  NotifTier get tier => spec.tier;
  NotifChannel get channel => spec.channel;

  int get id => spec.idBase + (entityKey.hashCode & 0x7FFFFF);
}
