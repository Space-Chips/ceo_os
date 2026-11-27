import 'dart:convert';
import 'dart:io';

import 'package:ceo_os/core/access/plan_limit.dart';
import 'package:ceo_os/core/models/habit_models.dart';
import 'package:ceo_os/core/providers/habit_provider.dart';
import 'package:ceo_os/core/providers/task_provider.dart';
import 'package:ceo_os/core/repositories/habit_repository.dart';
import 'package:ceo_os/core/repositories/feature_repository.dart';
import 'package:ceo_os/core/services/offline_cache.dart';
import 'package:ceo_os/core/services/write_queue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What the server does to the next request.
enum _Answer {
  /// The quota trigger raised: `Free tier limit reached`, SQLSTATE P0001.
  refusesBecauseOfThePlan,

  /// Any other database failure.
  fails,

  /// The connection goes away: no network.
  dropsTheConnection,
}

/// The three writes a plan can refuse (habits, tasks, notes), run against the
/// real providers and repositories and a real HTTP server that answers like
/// PostgREST. The point is the wire: that a refusal is told apart from a lost
/// connection by what the server actually sends, not by a stub.
///
/// A refusal leads to the paywall and leaves nothing behind: nothing queued for
/// replay, nothing shown locally. A lost connection leads to the offline queue
/// and never to the paywall.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const userId = 'user-1';
  late HttpServer server;
  var answer = _Answer.refusesBecauseOfThePlan;
  final requests = <String>[];

  setUpAll(() async {
    // flutter_test turns every HTTP call into a 400; this test needs real ones.
    HttpOverrides.global = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests.add('${request.method} ${request.uri.path}');
      await request.drain<void>();
      switch (answer) {
        case _Answer.dropsTheConnection:
          final socket = await request.response.detachSocket();
          socket.destroy();
        case _Answer.refusesBecauseOfThePlan:
          await _json(request, 400, {
            'code': 'P0001',
            'details': null,
            'hint': null,
            'message':
                'Free tier limit reached for ${request.uri.pathSegments.last}',
          });
        case _Answer.fails:
          await _json(request, 500, {
            'code': 'XX000',
            'details': null,
            'hint': null,
            'message': 'internal error',
          });
      }
    });

    // The key under which supabase_flutter persists the session of this URL:
    // `sb-<first label of the host>-auth-token`. A session on disk is how a
    // test is signed in without a server to sign in to.
    SharedPreferences.setMockInitialValues({
      'sb-127-auth-token': jsonEncode({
        'access_token': 'test-access-token',
        'expires_in': 3600,
        'refresh_token': 'test-refresh-token',
        'token_type': 'bearer',
        'user': {
          'id': userId,
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
          'aud': 'authenticated',
          'created_at': '2026-01-01T00:00:00Z',
        },
      }),
    });
    await Supabase.initialize(
      url: 'http://127.0.0.1:${server.port}',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    expect(Supabase.instance.client.auth.currentUser?.id, userId);
  });

  tearDownAll(() async {
    await server.close(force: true);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    requests.clear();
  });

  group('habits', () {
    test(
      'a refusal by the plan goes to the paywall and leaves nothing behind',
      () async {
        answer = _Answer.refusesBecauseOfThePlan;
        final habits = HabitProvider();

        final result = await habits.createHabit('Read');

        expect(requests, contains('POST /rest/v1/habits'));
        expect(result, PlanWriteResult.refusedByPlan);
        expect(habits.habits, isEmpty, reason: 'it will never exist');
        expect(
          await WriteQueue.size(),
          0,
          reason: 'a replay would be refused again',
        );
      },
    );

    test(
      'a lost connection queues the habit and does not go to the paywall',
      () async {
        answer = _Answer.dropsTheConnection;
        final habits = HabitProvider();

        final result = await habits.createHabit('Read');

        expect(requests, contains('POST /rest/v1/habits'));
        expect(result, PlanWriteResult.saved);
        expect(habits.habits.map((h) => h.title), ['Read']);
        final queue = await WriteQueue.list();
        expect(queue.map((op) => op.table), ['habits']);
        expect(queue.single.type, WriteOpType.insert);
      },
    );
  });

  group('habits, when the repository itself fails', () {
    test(
      'an error that is not the plan\'s is a failure, never the paywall',
      () async {
        for (final error in <Object>[
          Exception('boom'),
          const PostgrestException(message: 'duplicate', code: '23505'),
          const SocketException('offline'),
        ]) {
          final habits = HabitProvider(
            repository: _FailingHabitRepository(error),
          );

          expect(
            await habits.createHabit('Read'),
            PlanWriteResult.failed,
            reason: '$error',
          );
        }
      },
    );

    test('the plan\'s refusal is the paywall whatever carries it up', () async {
      final habits = HabitProvider(
        repository: _FailingHabitRepository(
          const PostgrestException(
            message: 'Free tier limit reached for habits',
            code: 'P0001',
          ),
        ),
      );

      expect(await habits.createHabit('Read'), PlanWriteResult.refusedByPlan);
    });
  });

  group('tasks', () {
    test(
      'a refusal by the plan goes to the paywall and leaves nothing behind',
      () async {
        answer = _Answer.refusesBecauseOfThePlan;
        final tasks = TaskProvider();

        final result = await tasks.addTask('Call back');

        expect(requests, contains('POST /rest/v1/pareto_tasks'));
        expect(result, PlanWriteResult.refusedByPlan);
        expect(tasks.tasks, isEmpty, reason: 'no task that will never exist');
        expect(await WriteQueue.size(), 0);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getStringList('pending::tasks::$userId::v1'), isNull);
      },
    );

    test(
      'a lost connection queues the task and does not go to the paywall',
      () async {
        answer = _Answer.dropsTheConnection;
        final tasks = TaskProvider();

        final result = await tasks.addTask('Call back');

        expect(requests, contains('POST /rest/v1/pareto_tasks'));
        expect(result, PlanWriteResult.saved);
        final queue = await WriteQueue.list();
        expect(queue.map((op) => op.table), ['pareto_tasks']);
      },
    );

    test(
      'any other server failure keeps the task locally, to be sent later, with no paywall',
      () async {
        answer = _Answer.fails;
        final tasks = TaskProvider();

        final result = await tasks.addTask('Call back');

        expect(result, PlanWriteResult.saved);
        expect(tasks.tasks.map((t) => t.title), ['Call back']);
        expect(tasks.tasks.single.id, startsWith('local-task-'));
        final prefs = await SharedPreferences.getInstance();
        final pending = prefs.getStringList('pending::tasks::$userId::v1');
        expect(pending, hasLength(1));
        expect(jsonDecode(pending!.single)['title'], 'Call back');
      },
    );
  });

  group('notes', () {
    test(
      'a refusal by the plan is thrown to the screen and leaves nothing behind',
      () async {
        answer = _Answer.refusesBecauseOfThePlan;
        final notes = FeatureRepository();

        Object? thrown;
        try {
          await notes.createNote('Idea', 'text');
        } catch (error) {
          thrown = error;
        }

        expect(requests, contains('POST /rest/v1/notes'));
        expect(thrown, isNotNull);
        expect(isPlanLimitRefusal(thrown!), isTrue);
        expect(await WriteQueue.size(), 0);
        expect(
          await OfflineCache.readList('notes_v1'),
          isNull,
          reason: 'no note listed that will never exist',
        );
      },
    );

    test('a lost connection queues the note and lists it locally', () async {
      answer = _Answer.dropsTheConnection;
      final notes = FeatureRepository();

      final id = await notes.createNote('Idea', 'text');

      expect(requests, contains('POST /rest/v1/notes'));
      final queue = await WriteQueue.list();
      expect(queue.map((op) => op.table), ['notes']);
      expect(queue.single.payload['id'], id);
      final cached = await OfflineCache.readList('notes_v1');
      expect(cached?.map((row) => row['id']), [id]);
    });

    test('any other server failure is not taken for a refusal', () async {
      answer = _Answer.fails;
      final notes = FeatureRepository();

      final id = await notes.createNote('Idea', 'text');

      expect(id, isNotEmpty);
      expect(await WriteQueue.size(), 1);
    });
  });

  group('isPlanLimitRefusal', () {
    test('only the quota trigger\'s SQLSTATE counts', () {
      expect(
        isPlanLimitRefusal(
          const PostgrestException(message: 'x', code: 'P0001'),
        ),
        isTrue,
      );
      expect(
        isPlanLimitRefusal(
          const PostgrestException(message: 'x', code: '23505'),
        ),
        isFalse,
      );
      expect(
        isPlanLimitRefusal(const PostgrestException(message: 'x')),
        isFalse,
      );
      expect(isPlanLimitRefusal(const SocketException('offline')), isFalse);
      expect(isPlanLimitRefusal(Exception('P0001')), isFalse);
    });
  });
}

Future<void> _json(
  HttpRequest request,
  int status,
  Map<String, dynamic> body,
) async {
  request.response
    ..statusCode = status
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(body));
  await request.response.close();
}

/// A repository whose create always throws [error]. The real one answers a
/// refusal with a rethrow and everything else with the offline queue, so
/// reaching the provider's catch with something else takes a stand-in.
class _FailingHabitRepository extends HabitRepository {
  _FailingHabitRepository(this.error);

  final Object error;

  @override
  Future<Habit?> createHabit(
    String title, {
    bool isDaily = true,
    String? icon,
    String? category,
    String? quote,
    String? frequencyType,
    int? intervalDays,
    String? targetType,
    int? targetValue,
    String? targetUnit,
    String? reminderTime,
    bool autoPopup = false,
    String? colorTheme,
    List<int>? specificDays,
    bool syncToCalendar = false,
  }) async => throw error;
}
