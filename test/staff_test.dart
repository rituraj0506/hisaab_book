// Employee panel, Feature 3: the employee's home, borrower lists and borrower page.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/auth/data/auth_repository_impl.dart';
import 'package:hisabbook/features/auth/presentation/cubits/auth_cubit.dart';
import 'package:hisabbook/features/staff/data/staff_repository_impl.dart';
import 'package:hisabbook/features/staff/domain/staff_repository.dart';
import 'package:hisabbook/features/staff/presentation/pages/staff_borrower_page.dart';
import 'package:hisabbook/features/staff/presentation/pages/staff_home_page.dart';

import 'employees_test.dart' show ok;
import 'helpers/fake_adapter.dart';

const lateOne = {
  'id': 'b1',
  'name': 'Late Person',
  'mobile': '9876500001',
  'village': 'Rampur',
  'openLoans': 1,
  'dueToday': 2200,
  'late': {'amount': 3400, 'count': 2, 'days': 14},
  'penaltyDue': 100,
  'nextDueOn': '2026-12-25',
};
const fineOne = {
  'id': 'b2',
  'name': 'Fine Person',
  'mobile': '9876500002',
  'village': null,
  'openLoans': 1,
  'dueToday': 0,
  'late': {'amount': 0, 'count': 0, 'days': 0},
  'penaltyDue': 0,
  'nextDueOn': '2026-12-29',
};
final lateDetails = {
  ...lateOne,
  'address': {'line': 'House 12', 'city': 'Rampur', 'pincode': '244901'},
  'loans': [
    {
      'id': 'l1',
      'loanNumber': 'Loan-7',
      'kind': 'emi',
      'frequency': 'weekly',
      'emiAmount': 2200,
      'dueToday': 2200,
      'nextDue': {'dueOn': '2026-12-25', 'amount': 2200},
      'late': {'amount': 3400, 'count': 2, 'days': 14},
      'lateEmis': [
        {'dueOn': '2026-12-11', 'amount': 1200},
        {'dueOn': '2026-12-18', 'amount': 2200.5},
      ],
      'penaltyDue': 100,
    },
  ],
};

class StaffServer {
  Map<String, bool> on = {
    'overview': true,
    'collectPayment': true,
    'overdue': true,
    'addBorrower': false,
  };
  (int, Map<String, dynamic>)? fail;

  (int, Map<String, dynamic>) call(RequestOptions o) {
    if (fail != null) return fail!;
    if (o.path == '/staff/home') {
      return ok({
        'home': {
          'permissions': on,
          'borrowers': 2,
          'waiting': {'count': 1, 'amount': 500},
          'overview': on['overview']!
              ? {
                  'dueToday': {'count': 1, 'amount': 2200},
                  'late': {'count': 1, 'amount': 3400},
                }
              : null,
        },
      });
    }
    if (o.path == '/staff/borrowers') {
      final all = o.queryParameters['view'] == 'all';
      return ok({
        'items': [if (all) fineOne, lateOne],
      });
    }
    return ok({'borrower': lateDetails});
  }
}

void main() {
  late FakeAdapter adapter;
  late StaffServer server;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    adapter = FakeAdapter(server.call);
    final storage = SecureStorage();
    final client = DioClient(
      storage: storage,
      dio: Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
    await tester.pumpWidget(
      RepositoryProvider<StaffRepository>(
        create: (_) => StaffRepositoryImpl(client),
        child: BlocProvider(
          create: (_) =>
              AuthCubit(AuthRepositoryImpl(client: client, storage: storage)),
          child: MaterialApp(
            theme: AppTheme.light,
            home: const StaffHomePage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() => server = StaffServer());

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets('home: totals and a tile per feature', (tester) async {
    await pump(tester);
    expect(find.text('₹2,200'), findsOneWidget);
    expect(find.text('₹3,400'), findsOneWidget);
    expect(find.text('₹5,600'), findsOneWidget); // both together
    expect(find.text('To be approved'), findsOneWidget);
    expect(
      find.text('Your ₹500 waiting for approval is not taken off yet'),
      findsOneWidget,
    );
    for (final t in ['My borrowers', 'Overdue']) {
      expect(find.text(t), findsOneWidget);
    }
    expect(find.text('Due today'), findsNWidgets(2)); // total and tile
  });

  testWidgets('switched off: the totals and the tiles are gone', (
    tester,
  ) async {
    server.on = {
      'overview': false,
      'collectPayment': false,
      'overdue': false,
      'addBorrower': false,
    };
    await pump(tester);
    expect(find.text('My borrowers'), findsOneWidget);
    expect(find.text('Due today'), findsNothing);
    expect(find.text('Overdue'), findsNothing);
    expect(find.text('Late'), findsNothing);
  });

  testWidgets('lists: each tile asks for its own view; search', (tester) async {
    await pump(tester);
    await tap(tester, 'My borrowers');
    expect(find.text('Late ₹3,400 · 14 days'), findsOneWidget);
    expect(find.text('Due today ₹2,200'), findsOneWidget);
    expect(find.textContaining('Next due 29 Dec 2026'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'rampur');
    await tester.pumpAndSettle();
    expect(find.text('Fine Person'), findsNothing);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No match for "zzz"'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, 'Overdue');
    expect(
      adapter.requests
          .where((r) => r.path == '/staff/borrowers')
          .map((r) => r.queryParameters['view']),
      ['all', 'overdue'],
    );
  });

  testWidgets(
    'borrower: address, EMI, each late EMI, penalty; nothing private',
    (tester) async {
      await pump(tester);
      await tap(tester, 'My borrowers');
      await tap(tester, 'Late Person');
      expect(find.text('House 12, Rampur, 244901'), findsOneWidget);
      expect(find.text('Weekly EMI'), findsOneWidget);
      expect(find.text('Due 11 Dec 2026'), findsOneWidget);
      expect(find.text('₹2,200.50'), findsOneWidget);
      expect(find.text('Late · 14 days'), findsOneWidget);
      expect(find.text('₹100'), findsOneWidget);
      expect(
        find.textContaining(
          RegExp('interest|principal|total|outstanding', caseSensitive: false),
        ),
        findsNothing,
      );
    },
  );

  testWidgets('call opens the phone app; if it cannot, the number is copied', (
    tester,
  ) async {
    final dialled = <String>[];
    var works = true;
    final real = StaffBorrowerPage.dial;
    StaffBorrowerPage.dial = (u) async {
      dialled.add('$u');
      return works;
    };
    addTearDown(() => StaffBorrowerPage.dial = real);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    await pump(tester);
    await tap(tester, 'My borrowers');
    await tap(tester, 'Late Person');
    await tester.tap(find.byTooltip('Call'));
    await tester.pumpAndSettle();
    expect(dialled, ['tel:+919876500001']);
    expect(find.byType(SnackBar), findsNothing);
    works = false;
    await tester.tap(find.byTooltip('Call'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Number copied'), findsOneWidget);
  });

  testWidgets('moved to another employee while open: the server says so', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'My borrowers');
    server.fail = (
      404,
      {'success': false, 'message': 'This borrower is not assigned to you.'},
    );
    await tap(tester, 'Late Person');
    expect(find.text('This borrower is not assigned to you.'), findsWidgets);
    expect(find.text('Loan-7'), findsNothing);
  });

  testWidgets(
    'no internet: error with Try again; later failures keep the page',
    (tester) async {
      server.fail = (500, {'success': false, 'message': 'Server is down'});
      await pump(tester);
      expect(find.text('Server is down'), findsOneWidget);
      server.fail = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('My borrowers'), findsOneWidget);

      server.fail = (500, {'success': false, 'message': 'Server is down'});
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(find.text('My borrowers'), findsOneWidget);
      expect(find.text('Server is down'), findsOneWidget); // the message
    },
  );
}
