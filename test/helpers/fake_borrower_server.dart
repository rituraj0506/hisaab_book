import 'package:dio/dio.dart';

/// In-memory stand-in for the backend's /borrowers API, following the same
/// rules (delete blocked with active loans, archive vs erase, restore).
class FakeBorrowerServer {
  final borrowers = <String, Map<String, dynamic>>{};

  /// borrowerId -> active loans / total loans ever.
  final activeLoans = <String, int>{};
  final pastLoans = <String, int>{};

  var _nextId = 1;

  Map<String, dynamic> seed({
    required String name,
    String mobile = '9876543210',
    String? aadhaar,
    int active = 0,
    int past = 0,
    bool deleted = false,
    Map<String, dynamic>? address,
  }) {
    final id = 'b${_nextId++}';
    borrowers[id] = {
      'id': id,
      'name': name,
      'mobile': mobile,
      'aadhaar': aadhaar,
      'pan': null,
      'address': address,
      'createdAt': '2026-11-01T10:00:00.000Z',
      'deletedAt': deleted ? '2026-11-20T10:00:00.000Z' : null,
      'history': <Map<String, dynamic>>[],
    };
    activeLoans[id] = active;
    pastLoans[id] = past;
    return borrowers[id]!;
  }

  Map<String, dynamic> _view(Map<String, dynamic> b) {
    final id = b['id'] as String;
    final active = activeLoans[id] ?? 0;
    return {
      ...b,
      'loans': {'activeCount': active, 'totalOutstanding': active * 50000},
      'pastLoans': pastLoans[id] ?? 0,
    };
  }

  (int, Map<String, dynamic>) ok(Map<String, dynamic> data, [int code = 200]) =>
      (code, {'success': true, 'message': 'OK', 'data': data});

  (int, Map<String, dynamic>) handle(RequestOptions o) {
    final parts = o.path.split('/').where((p) => p.isNotEmpty).toList();
    // parts: ['borrowers'], ['borrowers', id], ['borrowers', id, 'restore']
    if (parts.length == 2 && parts[0] == 'loans' && parts[1] == 'counts') {
      return ok({
        'counts': {'active': 0, 'closed': 0},
      });
    }
    if (parts.isEmpty || parts.first != 'borrowers') {
      return ok({'items': <dynamic>[], 'nextCursor': null});
    }
    final id = parts.length > 1 ? parts[1] : null;
    final live = borrowers[id]?['deletedAt'] == null;

    if (id == null && o.method == 'GET') {
      final deleted = o.queryParameters['status'] == 'deleted';
      final items = borrowers.values
          .where((b) => (b['deletedAt'] != null) == deleted)
          .map(_view)
          .toList()
          .reversed
          .toList();
      return ok({'items': items, 'nextCursor': null});
    }

    if (id == null && o.method == 'POST') {
      final body = Map<String, dynamic>.from(o.data as Map);
      final b = seed(
        name: body['name'] as String,
        mobile: body['mobile'] as String,
      );
      b.addAll(body..remove('confirmNew'));
      return ok({'borrower': _view(b)}, 201);
    }

    final b = borrowers[id];
    if (b == null) {
      return (404, {'success': false, 'message': 'Borrower not found'});
    }

    if (parts.length == 3 && parts[2] == 'restore' && o.method == 'POST') {
      if (live) {
        return (
          404,
          {'success': false, 'message': 'Deleted borrower not found'},
        );
      }
      b['deletedAt'] = null;
      b.addAll(Map<String, dynamic>.from(o.data as Map? ?? {}));
      (b['history'] as List).insert(0, {
        'at': '2026-12-01T10:00:00.000Z',
        'action': 'restored',
        'changes': <dynamic>[],
      });
      return ok({'borrower': _view(b)});
    }

    if (!live) {
      return (404, {'success': false, 'message': 'Borrower not found'});
    }

    switch (o.method) {
      case 'GET':
        return ok({'borrower': _view(b)});
      case 'PATCH':
        final changes = Map<String, dynamic>.from(o.data as Map);
        final entries = <Map<String, dynamic>>[];
        changes.forEach((k, v) {
          entries.add({
            'field': k,
            'from': b[k]?.toString(),
            'to': v?.toString(),
          });
          b[k] = v;
        });
        (b['history'] as List).insert(0, {
          'at': '2026-12-01T10:00:00.000Z',
          'action': 'updated',
          'changes': entries,
        });
        return ok({'borrower': _view(b)});
      case 'DELETE':
        final active = activeLoans[id] ?? 0;
        if (active > 0) {
          return (
            409,
            {
              'success': false,
              'code': 'BORROWER_HAS_ACTIVE_LOANS',
              'message':
                  '${b['name']} has $active active loan. Settle them before deleting.',
            },
          );
        }
        if ((pastLoans[id] ?? 0) == 0) {
          borrowers.remove(id);
          return ok({'result': 'deleted', 'pastLoans': 0});
        }
        b['deletedAt'] = '2026-12-01T10:00:00.000Z';
        return ok({'result': 'archived', 'pastLoans': pastLoans[id]});
    }
    return (405, {'success': false, 'message': 'Method not allowed'});
  }
}
