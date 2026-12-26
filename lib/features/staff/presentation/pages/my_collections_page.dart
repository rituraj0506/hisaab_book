import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../../data/collection_receipt.dart';
import '../../data/models/staff_models.dart';
import '../../domain/staff_repository.dart';
import '../widgets/collection_receipt_sheet.dart';
import '../widgets/staff_loader.dart';

extension CollectionStatusColor on CollectionStatus {
  Color get color => switch (this) {
    CollectionStatus.pending => AppColors.byaj,
    CollectionStatus.approved => AppColors.success,
    CollectionStatus.rejected || CollectionStatus.undone => AppColors.danger,
    CollectionStatus.cancelled => AppColors.textMuted,
  };
}

typedef _Collections = ({List<StaffCollection> items, String? next});

/// What the employee collected, newest first, and what the lender decided.
class MyCollectionsPage extends StatefulWidget {
  const MyCollectionsPage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const MyCollectionsPage()));

  @override
  State<MyCollectionsPage> createState() => _MyCollectionsPageState();
}

class _MyCollectionsPageState extends State<MyCollectionsPage> {
  final _loader = GlobalKey<StaffLoaderState<_Collections>>();

  /// Pages after the first; [_next] is null when there are no more.
  List<StaffCollection> _older = const [];
  String? _next;
  bool _loadingMore = false;

  StaffRepository get _repository => context.read<StaffRepository>();

  Future<_Collections> _load() async {
    final page = await _repository.getCollections();
    _older = const [];
    _next = page.next;
    return page;
  }

  Future<void> _more() async {
    final from = _next;
    setState(() => _loadingMore = true);
    try {
      final page = await _repository.getCollections(before: from);
      if (!mounted || _next != from) return; // pulled down meanwhile
      _older = [..._older, ...page.items];
      _next = page.next;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _show(StaffCollection c) async {
    await CollectionReceiptSheet.show(
      context,
      c,
      onCancel: () => _repository.cancelCollection(c.id),
    );
    // Cancelled here, or decided by the lender meanwhile.
    await _loader.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(title: const Text('My collections')),
    body: StaffLoader<_Collections>(
      key: _loader,
      load: _load,
      builder: (context, first) {
        final items = [...first.items, ..._older];
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Nothing collected yet',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted),
                ),
              ),
            for (final c in items)
              _CollectionTile(collection: c, onTap: () => _show(c)),
            if (_next != null)
              TextButton(
                onPressed: _loadingMore ? null : _more,
                child: Text(_loadingMore ? 'Loading…' : 'Show older'),
              ),
          ],
        );
      },
    ),
  );
}

class _CollectionTile extends StatelessWidget {
  const _CollectionTile({required this.collection, required this.onTap});

  final StaffCollection collection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = collection;
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFEDEFF5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        title: Text(
          c.borrowerName,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${c.receiptNo} · ${c.purposeLabel} · ${c.when}'),
            Text(
              c.reason == null
                  ? c.status.label
                  : '${c.status.label}: ${c.reason}',
              style: TextStyle(
                color: c.status.color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        trailing: Text(
          inr(c.amount),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: c.valid ? null : AppColors.textMuted,
            decoration: c.valid ? null : TextDecoration.lineThrough,
          ),
        ),
      ),
    );
  }
}
