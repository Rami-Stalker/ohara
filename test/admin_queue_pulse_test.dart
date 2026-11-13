// The console's queue counts stay current while it is open, and stop being
// asked for when nobody is looking.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/features/admin/domain/entities/admin_console_entity.dart';
import 'package:ohara/features/admin/domain/repositories/admin_repository.dart';
import 'package:ohara/features/admin/presentation/providers/admin_provider.dart';
import 'package:ohara/features/admin/presentation/shell/admin_shell.dart';

void main() {
  testWidgets('re-reads the counts on its interval, and not while the app '
      'is in the background', (tester) async {
    final repository = _CountingRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [adminRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(
          home: AdminQueuePulse(
            child: Consumer(
              builder: (context, ref, _) {
                final depth = ref.watch(adminQueueDepthProvider('support'));
                return Text('${depth.value ?? '-'}');
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(repository.reads, 1);
    expect(find.text('3'), findsOneWidget);

    await tester.pump(AdminQueuePulse.interval + const Duration(seconds: 1));
    await tester.pump();
    expect(repository.reads, 2);

    // In a pocket: no polling.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(AdminQueuePulse.interval * 3);
    await tester.pump();
    expect(repository.reads, 2);

    // Back in front: read at once, then on the interval again.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(repository.reads, 3);

    // Let the depth provider's one-minute hold run out before the test ends.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 2));
  });
}

final class _CountingRepository extends Fake implements AdminRepository {
  int reads = 0;

  @override
  Future<Result<AdminConsoleSection>> getSection({
    required String key,
    required String title,
    required String endpoint,
    int page = 1,
    int limit = 25,
    String? query,
    String? status,
  }) async {
    reads += 1;
    return Success(
      AdminConsoleSection(
        key: key,
        title: title,
        records: const [],
        summary: const {'open': '3'},
      ),
    );
  }
}
