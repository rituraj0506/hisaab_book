// Employee panel, Feature 7: 31–60 days late to one employee, 61–90 to another.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/employees/data/employees_repository_impl.dart';
import 'package:hisabbook/features/employees/domain/employees_repository.dart';
import 'package:hisabbook/features/employees/presentation/pages/assign_by_late_page.dart';

import 'employees_test.dart' show employeeJson, ok;
import 'helpers/fake_adapter.dart';

/// Five late borrowers; e1 Suresh, e2 Bina, e3 with the login off.
class LateServer {
  final late = {'a': 45, 'b': 60, 'c': 61, 'd': 90, 'e': 200};
  final collector = <String, String>{};
  bool failAssign = false;
  bool failList = false;
  static const names = {'e1': 'Suresh', 'e2': 'Bina', 'e3': 'Old Person'};

  static String _bucket(int d) => d <= 60
      ? '31-60'
      : d <= 90
      ? '61-90'
      : '180+';

  (int, Map<String, dynamic>) call(RequestOptions o) {
    if (o.path == '/employees/assign') {
      if (failAssign) {
        return (500, {'success': false, 'message': 'Server is down'});
      }
      final body = o.data as Map<String, dynamic>;
      for (final id in body['borrowerIds'] as List) {
        collector[id as String] = body['employeeId'] as String;
      }
      return ok({'changed': 1});
    }
    if (o.path == '/employees') {
      return ok({
        'items': [
          for (final e in names.entries)
            employeeJson(id: e.key, name: e.value, active: e.key != 'e3'),
        ],
      });
    }
    if (failList) return (500, {'success': false, 'message': 'Server is down'});
    return ok({
      'buckets': [
        {'key': '1-30', 'label': '1–30 days'},
        {'key': '31-60', 'label': '31–60 days'},
        {'key': '61-90', 'label': '61–90 days'},
        {'key': '91-180', 'label': '91–180 days'},
        {'key': '180+', 'label': '180+ days'},
      ],
      'items': [
        for (final b in late.entries)
          {
            'id': b.key,
            'name': 'Person ${b.key}',
            'mobile': '9000000000',
            'village': 'Rampur',
            'bucket': _bucket(b.value),
            'days': b.value,
            'lateAmount': 1100.5,
            'lateLoans': b.key == 'd' ? 2 : 1,
            'collector': collector[b.key] == null
                ? null
                : {
                    'id': collector[b.key],
                    'name': names[collector[b.key]],
                    'active': collector[b.key] != 'e3',
                  },
          },
      ],
    });
  }
}

void main() {
  late LateServer server;
  late FakeAdapter adapter;

  setUp(() => server = LateServer());

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    adapter = FakeAdapter(server.call);
    final client = DioClient(
      storage: SecureStorage(),
      dio: Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
    await tester.pumpWidget(
      RepositoryProvider<EmployeesRepository>(
        create: (_) => EmployeesRepositoryImpl(client),
        child: MaterialApp(
          theme: AppTheme.light,
          home: const AssignByLatePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Iterable<Object?> assigned() => adapter.requests
      .where((r) => r.path == '/employees/assign')
      .map((r) => r.data);

  testWidgets('31–60 to Suresh, 61–90 to Bina: whole sections', (tester) async {
    await pump(tester);
    expect(find.text('2 borrowers · ₹2,201 late'), findsNWidgets(2));
    expect(find.text('Not assigned 2'), findsNWidgets(2));
    expect(find.text('Nobody'), findsNWidgets(2)); // 1–30 and 91–180
    await tap(tester, '31–60 days late');
    expect(find.text('2 of 2 selected'), findsOneWidget);
    await tap(tester, 'Assign 2 borrowers');
    expect(find.text('Old Person'), findsNothing); // login off
    await tap(tester, 'Suresh');
    expect(find.text('2 borrowers assigned to Suresh'), findsOneWidget);
    expect(find.text('Suresh 2'), findsOneWidget);
    await tap(tester, '61–90 days late');
    expect(find.textContaining('2 late loans'), findsOneWidget);
    await tap(tester, 'Assign 2 borrowers');
    await tap(tester, 'Bina');
    expect(find.text('Bina 2'), findsOneWidget);
    expect(assigned(), [
      {
        'borrowerIds': ['a', 'b'],
        'employeeId': 'e1',
      },
      {
        'borrowerIds': ['c', 'd'],
        'employeeId': 'e2',
      },
    ]);
  });

  testWidgets('one left out; with another employee: asks first', (
    tester,
  ) async {
    server.collector.addAll({'a': 'e2', 'b': 'e3'});
    await pump(tester);
    expect(find.text('Bina 1'), findsOneWidget);
    expect(find.text('Old Person (login off) 1'), findsOneWidget);
    await tap(tester, '31–60 days late');
    expect(find.text('Assigned to Bina'), findsOneWidget);
    expect(find.text('Assigned to Old Person (login off)'), findsOneWidget);
    await tap(tester, 'Person b');
    await tap(tester, 'Assign 1 borrower');
    await tap(tester, 'Suresh');
    expect(find.text('Move from other employees?'), findsOneWidget);
    expect(find.text('Person a: now with Bina'), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(assigned(), isEmpty);
    await tap(tester, 'Assign 1 borrower');
    await tap(tester, 'Suresh');
    await tap(tester, 'Move');
    expect(server.collector, {'a': 'e1', 'b': 'e3'});
  });

  testWidgets('already with the employee: said, and only the rest is sent', (
    tester,
  ) async {
    server.collector['a'] = 'e1';
    await pump(tester);
    await tap(tester, '31–60 days late');
    await tap(tester, 'Assign 2 borrowers');
    expect(
      find.text('1 of these 2 already assigned to Suresh'),
      findsOneWidget,
    );
    expect(find.text('Not assigned 1'), findsOneWidget);
    await tap(tester, 'Suresh'); // nobody else has them: no question
    expect(
      find.text('1 borrower assigned to Suresh · 1 already with them'),
      findsOneWidget,
    );
    expect(assigned(), [
      {
        'borrowerIds': ['b'],
        'employeeId': 'e1',
      },
    ]);

    await tap(tester, '31–60 days late');
    await tap(tester, 'Assign 2 borrowers');
    expect(find.text('Already assigned to Suresh'), findsOneWidget);
    await tap(tester, 'Suresh'); // cannot be chosen
    expect(find.text('Give 2 borrowers to'), findsOneWidget);
    expect(assigned(), hasLength(1));
  });

  testWidgets('nobody ticked: nothing to assign', (tester) async {
    await pump(tester);
    await tap(tester, '180+ days late');
    await tap(tester, 'Clear all');
    expect(find.text('Select borrowers'), findsOneWidget);
    await tap(tester, 'Select all');
    expect(find.text('Assign 1 borrower'), findsOneWidget);
  });

  testWidgets('the server fails: said, the ticks stay', (tester) async {
    await pump(tester);
    server.failAssign = true;
    await tap(tester, '31–60 days late');
    await tap(tester, 'Person b');
    await tap(tester, 'Assign 1 borrower');
    await tap(tester, 'Suresh');
    expect(find.text('Server is down'), findsOneWidget);
    expect(find.text('Assign 1 borrower'), findsOneWidget);
  });

  testWidgets('small phone, large letters: nothing runs off the screen', (
    tester,
  ) async {
    server.collector.addAll({'a': 'e2', 'b': 'e3'});
    await pump(tester);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('31–60 days late'));
    await tester.pumpAndSettle();
    await tap(tester, '31–60 days late');
    await tap(tester, 'Assign 2 borrowers');
    expect(find.text('Give 2 borrowers to'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('could not load; then nobody is late', (tester) async {
    server.failList = true;
    await pump(tester);
    expect(find.text('Server is down'), findsOneWidget);
    server
      ..failList = false
      ..late.clear();
    await tap(tester, 'Try again');
    expect(find.text('Nobody is late'), findsOneWidget);
  });
}
