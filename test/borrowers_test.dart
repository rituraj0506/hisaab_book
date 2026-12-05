import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/api_end_point.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/borrowers/data/borrowers_repository_impl.dart';
import 'package:hisabbook/features/borrowers/data/models/borrower_model.dart';
import 'package:hisabbook/features/borrowers/data/models/borrower_form_data.dart';
import 'package:hisabbook/features/borrowers/presentation/cubits/borrower_form_cubit.dart';
import 'package:hisabbook/features/borrowers/presentation/pages/borrower_form_page.dart';
import 'package:hisabbook/features/borrowers/presentation/widgets/borrower_validators.dart';

import 'helpers/fake_adapter.dart';

/// Valid test Aadhaar (correct Verhoeff check digit), made by the backend helper.
const validAadhaar = '234567890124';

Map<String, dynamic> borrowerJson({
  String id = 'b1',
  String name = 'Rakesh Kumar',
  Map<String, dynamic>? address,
  Map<String, dynamic>? loans,
}) => {
  'id': id,
  'name': name,
  'mobile': '9876543210',
  'aadhaar': validAadhaar,
  'pan': 'ABCPE1234F',
  'address': address,
  'notes': null,
  'loans': loans ?? {'activeCount': 0, 'totalOutstanding': 0},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  (BorrowersRepositoryImpl, FakeAdapter) build(
    (int, Map<String, dynamic>) Function(RequestOptions o) handler,
  ) {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter(handler);
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final client = DioClient(storage: SecureStorage(), dio: dio);
    return (BorrowersRepositoryImpl(client), adapter);
  }

  group('BorrowerValidators', () {
    test('Aadhaar: optional, 12 digits, Verhoeff check digit', () {
      expect(BorrowerValidators.aadhaar(''), isNull);
      expect(BorrowerValidators.aadhaar('2345 6789 0124'), isNull);
      expect(
        BorrowerValidators.aadhaar('234567890125'),
        'This Aadhaar number is not valid',
      );
      expect(BorrowerValidators.aadhaar('123456789012'), isNotNull);
      expect(BorrowerValidators.aadhaar('23456789012'), isNotNull);
    });

    test('PAN: optional, format with holder type', () {
      expect(BorrowerValidators.pan(''), isNull);
      expect(BorrowerValidators.pan('abcpe1234f'), isNull);
      expect(BorrowerValidators.pan('ABCXE1234F'), isNotNull);
      expect(BorrowerValidators.pan('ABC123'), isNotNull);
    });

    test('mobile, name and pincode', () {
      expect(BorrowerValidators.mobile('9876543210'), isNull);
      expect(BorrowerValidators.mobile('1234567890'), isNotNull);
      expect(BorrowerValidators.name('R'), isNotNull);
      expect(BorrowerValidators.pincode(''), isNull);
      expect(BorrowerValidators.pincode('244901'), isNull);
      expect(BorrowerValidators.pincode('044901'), isNotNull);
    });

    test('Aadhaar formatter groups digits in fours', () {
      final out = AadhaarInputFormatter().formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: '2345678901245678'),
      );
      expect(out.text, '2345 6789 0124');
    });
  });

  group('BorrowerModel', () {
    test('reads backend borrower with address and loan summary', () {
      final b = BorrowerModel.fromJson(
        borrowerJson(
          address: {
            'line': 'House 12',
            'landmark': 'Near Shiv Mandir',
            'city': 'Rampur',
          },
          loans: {'activeCount': 2, 'totalOutstanding': 53000.5},
        ),
      );
      expect(b.address.landmark, 'Near Shiv Mandir');
      expect(b.village, 'Rampur');
      expect(b.loanCount, 2);
      expect(b.outstanding, 53000.5);
      expect(b.status, BorrowerStatus.active);
      expect(b.maskedAadhaar, 'XXXX XXXX 0124');
    });

    test('borrower without loans or address', () {
      final b = BorrowerModel.fromJson(borrowerJson());
      expect(b.status, BorrowerStatus.noLoan);
      expect(b.address.isEmpty, isTrue);
      expect(b.village, '');
    });

    test('address JSON skips blank fields', () {
      const a = BorrowerAddress(line: ' House 12 ', landmark: '', city: null);
      expect(a.toJson(), {'line': 'House 12'});
      expect(const BorrowerAddress(line: '  ').isEmpty, isTrue);
    });
  });

  group('BorrowersRepositoryImpl', () {
    test(
      'add sends clean body: Aadhaar digits, PAN upper, no blanks',
      () async {
        final (repo, adapter) = build(
          (_) => (
            201,
            {
              'success': true,
              'data': {'borrower': borrowerJson()},
            },
          ),
        );

        final b = await repo.addBorrower(
          BorrowerFormData(
            name: ' Rakesh Kumar ',
            mobile: '9876543210',
            aadhaar: '2345 6789 0124',
            pan: 'abcpe1234f',
            address: const BorrowerAddress(
              line: 'House 12',
              landmark: 'Near Shiv Mandir',
              pincode: '',
            ),
          ),
        );

        expect(b.name, 'Rakesh Kumar');
        expect(adapter.paths, [ApiEndPoint.borrowers]);
        expect(adapter.requests.single.data, {
          'name': 'Rakesh Kumar',
          'mobile': '9876543210',
          'aadhaar': validAadhaar,
          'pan': 'ABCPE1234F',
          'address': {'line': 'House 12', 'landmark': 'Near Shiv Mandir'},
        });
      },
    );

    test('add with only name and mobile sends nothing else', () async {
      final (repo, adapter) = build(
        (_) => (
          201,
          {
            'success': true,
            'data': {'borrower': borrowerJson()},
          },
        ),
      );

      await repo.addBorrower(
        BorrowerFormData(name: 'Rakesh', mobile: '9876543210', pan: ''),
      );

      expect(adapter.requests.single.data, {
        'name': 'Rakesh',
        'mobile': '9876543210',
      });
    });

    test('duplicate Aadhaar shows the server message', () async {
      final (repo, _) = build(
        (_) => (
          409,
          {'success': false, 'message': 'This aadhaar is already registered'},
        ),
      );

      await expectLater(
        repo.addBorrower(
          BorrowerFormData(name: 'Rakesh', mobile: '9876543210'),
        ),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'This aadhaar is already registered',
          ),
        ),
      );
    });

    test('list follows nextCursor until all pages are read', () async {
      final (repo, adapter) = build((o) {
        final cursor = o.queryParameters['cursor'];
        return (
          200,
          {
            'success': true,
            'data': cursor == null
                ? {
                    'items': [borrowerJson(id: 'b2', name: 'Amit')],
                    'nextCursor': 'b2',
                  }
                : {
                    'items': [borrowerJson(id: 'b1', name: 'Sunita')],
                    'nextCursor': null,
                  },
          },
        );
      });

      final list = await repo.getBorrowers();

      expect(list.map((b) => b.name), ['Amit', 'Sunita']);
      expect(adapter.requests.first.queryParameters, {'limit': 50});
      expect(adapter.requests.last.queryParameters['cursor'], 'b2');
    });
  });

  group('BorrowerFormPage (add)', () {
    Future<FakeAdapter> pumpPage(WidgetTester tester) async {
      final (repo, adapter) = build(
        (_) => (
          201,
          {
            'success': true,
            'data': {'borrower': borrowerJson()},
          },
        ),
      );
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: BlocProvider(
            create: (_) => BorrowerFormCubit(repo),
            child: const BorrowerFormPage(),
          ),
        ),
      );
      return adapter;
    }

    Finder field(String label) => find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          w.decoration?.label is Text &&
          (w.decoration!.label! as Text).textSpan!.toPlainText().startsWith(
            label,
          ),
    );

    testWidgets('empty form shows errors and sends nothing', (tester) async {
      final adapter = await pumpPage(tester);

      await tester.tap(find.text('Save Borrower'));
      await tester.pump();

      expect(find.text('Enter the borrower\'s full name'), findsOneWidget);
      expect(find.text('Enter a valid 10-digit mobile number'), findsOneWidget);
      expect(adapter.requests, isEmpty);
    });

    testWidgets('filled form saves borrower with KYC and address', (
      tester,
    ) async {
      final adapter = await pumpPage(tester);

      await tester.enterText(field('Full name'), 'Rakesh Kumar');
      await tester.enterText(field('Mobile number'), '9876543210');
      await tester.enterText(field('Aadhaar number'), validAadhaar);
      await tester.enterText(field('PAN number'), 'abcpe1234f');
      await tester.enterText(field('House / street / village'), 'House 12');
      await tester.enterText(field('Landmark'), 'Near Shiv Mandir');
      await tester.pump();

      // Live preview and KYC ticks update while typing.
      expect(find.text('RK'), findsOneWidget);
      expect(find.text('100% complete'), findsOneWidget);

      await tester.tap(find.text('Save Borrower'));
      await tester.pumpAndSettle();

      expect(adapter.requests.single.data, {
        'name': 'Rakesh Kumar',
        'mobile': '9876543210',
        'aadhaar': validAadhaar,
        'pan': 'ABCPE1234F',
        'address': {'line': 'House 12', 'landmark': 'Near Shiv Mandir'},
      });
    });

    testWidgets('wrong Aadhaar check digit blocks saving', (tester) async {
      final adapter = await pumpPage(tester);

      await tester.enterText(field('Full name'), 'Rakesh Kumar');
      await tester.enterText(field('Mobile number'), '9876543210');
      await tester.enterText(field('Aadhaar number'), '234567890125');
      await tester.tap(find.text('Save Borrower'));
      await tester.pump();

      expect(find.text('This Aadhaar number is not valid'), findsOneWidget);
      expect(adapter.requests, isEmpty);
    });
  });
}
