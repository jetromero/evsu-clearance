import 'dart:convert';
import 'dart:io';

import 'package:evsu_clearance/auth/application/auth_controller.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/utils/app_error.dart';
import 'package:evsu_clearance/staff/data/staff_history_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/fake_repositories.dart';

class _History extends StaffHistoryRepository {
  int calls = 0;
  @override
  Future<StaffHistoryPage> load(HistoryQuery query) async {
    calls++;
    return const StaffHistoryPage(entries: [], totalCount: 0, doneToday: 0);
  }
}

void main() {
  test(
    'History read sends only page/search/filter and parses server daily total',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      Map<String, dynamic>? received;
      String? path;
      server.listen((request) async {
        path = request.uri.path;
        received =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({'items': [], 'total_count': 26, 'done_today': 7}),
        );
        await request.response.close();
      });
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'test-public-key',
      );
      addTearDown(client.dispose);
      addTearDown(() => server.close(force: true));
      final page = await SupabaseStaffHistoryRepository(
        client,
      ).load((page: 1, search: ' Student ', action: 'approved'));
      expect(path, '/rest/v1/rpc/get_signatory_history');
      expect(received, {
        'p_page': 1,
        'p_search': 'Student',
        'p_action': 'approved',
      });
      expect(page.totalCount, 26);
      expect(page.doneToday, 7);
    },
  );

  test(
    'Missing history migration gives a setup message with a retry path',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.statusCode = 404;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({'code': 'PGRST202', 'message': 'Function not found'}),
        );
        await request.response.close();
      });
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'test-public-key',
      );
      addTearDown(client.dispose);
      addTearDown(() => server.close(force: true));
      await expectLater(
        SupabaseStaffHistoryRepository(client).load(firstHistoryPage),
        throwsA(
          isA<AppException>().having(
            (error) => error.message,
            'message',
            contains('migration 013'),
          ),
        ),
      );
    },
  );

  for (final role in StaffRole.values) {
    test(
      'History provider enforces ${role.label} access and clears after logout',
      () async {
        final auth = FakeAuthRepository(
          profile: testProfile(role: role),
          signedIn: true,
        );
        final repository = _History();
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(auth),
            staffHistoryRepositoryProvider.overrideWithValue(repository),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(auth.events.close);
        await container.read(authControllerProvider.notifier).refresh();
        // Finish the restoration refresh scheduled by AuthController.build.
        await Future<void>.delayed(Duration.zero);
        container.listen(staffHistoryProvider(firstHistoryPage), (_, _) {});
        final result = container.read(
          staffHistoryProvider(firstHistoryPage).future,
        );
        if (role == StaffRole.staff) {
          expect((await result).doneToday, 0);
          expect(repository.calls, 1);
          await container.read(authControllerProvider.notifier).signOut();
          await expectLater(
            container.read(staffHistoryProvider(firstHistoryPage).future),
            throwsA(isA<AppException>()),
          );
          expect(repository.calls, 1);
        } else {
          await expectLater(result, throwsA(isA<AppException>()));
          expect(repository.calls, 0);
        }
      },
    );
  }
}
