// Employee panel, Feature 2: give many borrowers to an employee at once, change one
// from the borrower's page, and the feature switches.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/borrowers/data/borrowers_repository_impl.dart';
import 'package:hisabbook/features/borrowers/data/models/borrower_model.dart';
import 'package:hisabbook/features/borrowers/domain/borrowers_repository.dart';
import 'package:hisabbook/features/employees/data/employees_repository_impl.dart';
import 'package:hisabbook/features/employees/data/models/employee_model.dart';
import 'package:hisabbook/features/employees/domain/employees_repository.dart';
import 'package:hisabbook/features/employees/presentation/cubits/employees_cubit.dart';
import 'package:hisabbook/features/employees/presentation/pages/employees_page.dart';
import 'package:hisabbook/features/employees/presentation/widgets/panel_widgets.dart';
import 'package:hisabbook/features/employees/presentation/widgets/choose_employee_sheet.dart';

import 'employees_test.dart' show employeeJson, ok;
import 'helpers/fake_adapter.dart';

/// A small server: borrowers b0… and employees e1 (Suresh Kumar), e2 (Bina).
class AssignServer {
  AssignServer(int count, {this.active = true})
    : ids = [for (var i = 0; i < count; i++) 'b${'$i'.padLeft(4, '0')}'];

  final List<String> ids;
  final bool active;
  final collector = <String, String>{};
  bool failAssign = false;

  static const names = {'e1': 'Suresh Kumar', 'e2': 'Bina'};

  int countOf(String e) => collector.values.where((v) => v == e).length;

  (int, Map<String, dynamic>) call(RequestOptions o) {
    if (o.path == '/employees/assign') {
      if (failAssign) {
        return (500, {'success': false, 'message': 'Server is down'});
      }
      final body = o.data as Map<String, dynamic>;
      for (final id in body['borrowerIds'] as List) {
        final e = body['employeeId'] as String?;
        e == null ? collector.remove(id) : collector[id as String] = e;
      }
      return ok({'changed': 1});
    }
    if (o.path == '/employees') {
      return ok({
        'items': [
          for (final e in names.entries)
            {
              ...employeeJson(
                id: e.key,
                name: e.value,
                active: active || e.key != 'e1',
              ),
              'borrowers': countOf(e.key),
            },
        ],
        'unassigned': ids.length - collector.length,
      });
    }
    // /borrowers, 50 a page like the real server
    final from = int.parse(o.queryParameters['cursor'] as String? ?? '0');
    final page = ids.skip(from).take(50);
    return ok({
      'items': [
        for (final id in page)
          {
            'id': id,
            'name': 'Person $id',
            'mobile': '9000000000',
            'address': {'city': id == 'b0003' ? 'Rampur' : 'Bareilly'},
            'collector': collector[id] == null
                ? null
                : {
                    'id': collector[id],
                    'name': names[collector[id]],
                    'active': true,
                  },
          },
      ],
      'nextCursor': from + 50 < ids.length ? '${from + 50}' : null,
    });
  }
}

void main() {
  late FakeAdapter adapter;

  Future<void> pump(
    WidgetTester tester,
    AssignServer server, {
    Widget? home,
  }) async {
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
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<EmployeesRepository>(
            create: (_) => EmployeesRepositoryImpl(client),
          ),
          RepositoryProvider<BorrowersRepository>(
            create: (_) => BorrowersRepositoryImpl(client),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home:
              home ??
              BlocProvider(
                create: (c) =>
                    EmployeesCubit(c.read<EmployeesRepository>())..load(),
                child: const EmployeesPage(),
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> openAssign(WidgetTester tester, {int has = 0}) async {
    await tap(tester, 'Suresh Kumar');
    await tap(tester, 'Assign borrowers ($has)');
  }

  List<Map<String, dynamic>> assigned() => [
    for (final r in adapter.requests)
      if (r.path == '/employees/assign') r.data as Map<String, dynamic>,
  ];

  testWidgets('200 borrowers: the first 50 to one employee, counts follow', (
    tester,
  ) async {
    final server = AssignServer(200);
    await pump(tester, server);
    expect(
      find.text('200 borrowers not assigned. Open an employee to assign.'),
      findsOneWidget,
    );
    await openAssign(tester);
    expect(find.text('Not assigned (200)'), findsOneWidget);
    expect(find.text('Select borrowers'), findsOneWidget); // button is off

    await tap(tester, 'Select first…');
    await tester.enterText(find.byKey(const Key('how-many')), '201');
    await tap(tester, 'Select');
    expect(find.text('Enter 1 to 200'), findsOneWidget);
    await tap(tester, '50'); // quick choice
    await tester.tap(find.byTooltip('One more'));
    await tester.pump();
    expect(find.text('51'), findsOneWidget);
    await tester.tap(find.byTooltip('One less'));
    await tester.pump();
    await tap(tester, 'Select');
    await tap(tester, 'Assign 50 borrowers');

    expect(assigned().single['employeeId'], 'e1');
    expect(assigned().single['borrowerIds'], server.ids.take(50).toList());
    expect(find.text('50 borrowers assigned to Suresh Kumar'), findsOneWidget);
    expect(find.text('Not assigned (150)'), findsOneWidget);
    expect(find.text('With Suresh Kumar (50)'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('150 borrowers not assigned'), findsOneWidget);
    expect(find.textContaining('50 borrowers'), findsWidgets);
  });

  testWidgets('search, tick, search again: both stay ticked', (tester) async {
    final server = AssignServer(6);
    await pump(tester, server);
    await openAssign(tester);
    await tester.enterText(find.byType(TextField), 'rampur');
    await tester.pumpAndSettle();
    expect(find.byType(PickCard), findsOneWidget);
    await tap(tester, 'Person b0003');
    await tester.enterText(find.byType(TextField), 'b0005');
    await tester.pumpAndSettle();
    await tap(tester, 'Select all (1)');
    await tap(tester, 'Assign 2 borrowers');
    expect(assigned().single['borrowerIds'], ['b0003', 'b0005']);
  });

  testWidgets('small phone, large letters: nothing runs off the screen', (
    tester,
  ) async {
    await pump(tester, AssignServer(3)..collector['b0001'] = 'e2');
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Suresh Kumar'), 100);
    await tester.ensureVisible(find.text('Suresh Kumar'));
    await tester.pumpAndSettle();
    await tap(tester, 'Suresh Kumar');
    await tester.ensureVisible(find.text('Assign borrowers (0)'));
    await tester.pumpAndSettle();
    await tap(tester, 'Assign borrowers (0)');
    await tap(tester, 'All others (3)');
    expect(find.text('Person b0000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("another employee's borrower: asks before moving", (
    tester,
  ) async {
    final server = AssignServer(3)..collector['b0001'] = 'e2';
    await pump(tester, server);
    await openAssign(tester);
    await tap(tester, 'All others (3)');
    expect(find.text('Assigned to Bina'), findsOneWidget);
    await tap(tester, 'Select all (3)');
    await tap(tester, 'Assign 3 borrowers');
    expect(
      find.textContaining('With another employee now: 1 of 3'),
      findsOneWidget,
    );
    expect(find.text('Person b0001: now with Bina'), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(assigned(), isEmpty);
    await tap(tester, 'Assign 3 borrowers');
    await tap(tester, 'Move');
    expect(server.countOf('e1'), 3);
  });

  testWidgets('take back; switching the list forgets what was ticked', (
    tester,
  ) async {
    final server = AssignServer(3)..collector['b0001'] = 'e1';
    await pump(tester, server);
    await openAssign(tester, has: 1);
    await tap(tester, 'Select all (2)');
    await tap(tester, 'With Suresh Kumar (1)');
    expect(find.text('Select borrowers'), findsOneWidget);
    await tap(tester, 'Person b0001');
    await tap(tester, 'Take back 1 borrower');
    await tap(tester, 'Take back');
    expect(assigned().single, {
      'borrowerIds': ['b0001'],
      'employeeId': null,
    });
  });

  testWidgets('the server fails: said, and the ticks stay to try again', (
    tester,
  ) async {
    final server = AssignServer(3)..failAssign = true;
    await pump(tester, server);
    await openAssign(tester);
    await tap(tester, 'Select all (3)');
    await tap(tester, 'Assign 3 borrowers');
    expect(find.text('Server is down'), findsOneWidget);
    server.failAssign = false;
    await tap(tester, 'Assign 3 borrowers');
    expect(server.countOf('e1'), 3);
  });

  testWidgets('login off: borrowers can only be taken back', (tester) async {
    final server = AssignServer(3, active: false)..collector['b0001'] = 'e1';
    await pump(tester, server);
    await tap(tester, 'Suresh Kumar');
    await tap(tester, 'Their borrowers (1)');
    expect(find.text('Person b0001'), findsOneWidget);
    expect(find.textContaining('Not assigned'), findsNothing);
  });

  testWidgets('more than 500 go in parts', (tester) async {
    final server = AssignServer(0);
    await pump(tester, server);
    final repo = tester
        .element(find.byType(EmployeesPage))
        .read<EmployeesRepository>();
    await tester.runAsync(
      () => repo.assignBorrowers([
        for (var i = 0; i < 1100; i++) 'x$i',
      ], employeeId: 'e1'),
    );
    expect(assigned().map((a) => (a['borrowerIds'] as List).length), [
      500,
      500,
      100,
    ]);
  });

  testWidgets("borrower's page: choose, same again changes nothing, nobody", (
    tester,
  ) async {
    final server = AssignServer(1);
    final results = <bool>[];
    BorrowerCollector? now;
    await pump(
      tester,
      server,
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => results.add(
            await ChooseEmployeeSheet.show(
              c,
              BorrowerModel(
                id: 'b0000',
                name: 'Rakesh',
                mobile: '9',
                collector: now,
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tap(tester, 'open');
    expect(find.text('Nobody'), findsNothing); // nothing to take back
    await tap(tester, 'Bina');
    now = const BorrowerCollector(id: 'e2', name: 'Bina');
    await tap(tester, 'open');
    await tap(tester, 'Bina');
    await tap(tester, 'open');
    await tap(tester, 'Nobody');
    expect(results, [true, false, true]);
    expect(assigned().map((a) => a['employeeId']), ['e2', null]);
  });

  test('switches: read from the server, sent for every feature', () {
    final e = EmployeeModel.fromJson({
      ...employeeJson(),
      'permissions': {
        'overview': false,
        'collectPayment': true,
        'overdue': false,
        'addBorrower': true,
        'downloadReports': false,
      },
    });
    expect(e.permissions, {
      EmployeePermission.collectPayment,
      EmployeePermission.addBorrower,
    });
    final sent = EmployeeFormData(
      name: 'A',
      mobile: '9',
      permissions: e.permissions,
    ).toUpdateJson()['permissions'];
    expect(sent, {
      'overview': false,
      'collectPayment': true,
      'overdue': false,
      'addBorrower': true,
      'downloadReports': false,
    });
  });
}
