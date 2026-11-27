import 'package:supabase_flutter/supabase_flutter.dart';

/// SQLSTATE the quota triggers raise when a write is not covered by the user's
/// plan (`Free tier limit reached for …`).
const String planLimitSqlState = 'P0001';

/// True when [error] is the server refusing a write because of the plan.
///
/// A refusal is final. Unlike a dropped connection it will never succeed on
/// replay, so it must not be queued for later nor shown to the user as if it
/// had been saved: it leads to the paywall and nowhere else.
bool isPlanLimitRefusal(Object error) =>
    error is PostgrestException && error.code == planLimitSqlState;

/// What a provider reports after creating something a plan can refuse.
enum PlanWriteResult {
  /// Created, or kept locally to be sent when the connection is back.
  saved,

  /// The server refused because of the plan: nothing was created or queued.
  refusedByPlan,

  /// Failed for a reason that has nothing to do with the plan.
  failed,
}
