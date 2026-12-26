import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../../../staff/data/collection_receipt.dart';
import '../../../staff/data/models/staff_models.dart';
import '../../../staff/presentation/pages/my_collections_page.dart'
    show CollectionStatusColor;
import '../../../staff/presentation/widgets/collection_receipt_sheet.dart';
import '../../domain/approvals_repository.dart';

/// Employees' collections: approve when the money is in hand, or reject with a
/// reason. Nothing reaches the loan before that.
class ApprovalsPage extends StatefulWidget {
  const ApprovalsPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const ApprovalsPage()));

  @override
  State<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsPageState extends State<ApprovalsPage> {
  CollectionStatus _status = CollectionStatus.pending;
  String? _employeeId;

  /// Null while the first page of the chosen list loads.
  List<StaffCollection>? _items;
  List<EmployeeWaiting> _waiting = const [];
  String? _next;
  String? _error;
  bool _loadingMore = false;

  /// The collection being approved or rejected right now (one at a time, so
  /// collections of one loan go in order).
  String? _deciding;

  /// Counts loads, so a slow answer for another filter is dropped.
  int _load = 0;

  ApprovalsRepository get _repository => context.read<ApprovalsRepository>();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _message(String text, {bool failed = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: failed ? AppColors.danger : AppColors.success,
          content: Text(text),
          duration: Duration(seconds: failed ? 8 : 4),
        ),
      );
  }

  Future<void> _reload() async {
    final load = ++_load;
    try {
      final page = await _repository.getCollections(
        status: _status,
        employeeId: _employeeId,
      );
      if (!mounted || load != _load) return;
      setState(() {
        _items = page.items;
        _waiting = page.waiting;
        _next = page.next;
        _error = null;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || load != _load) return;
      if (_items == null) {
        setState(() => _error = e.toString());
      } else {
        _message(e.toString(), failed: true);
      }
    }
  }

  void _show({CollectionStatus? status, required String? employeeId}) {
    setState(() {
      _status = status ?? _status;
      _employeeId = employeeId;
      _items = null;
      _next = null;
      _error = null;
    });
    _reload();
  }

  Future<void> _more() async {
    final load = _load;
    setState(() => _loadingMore = true);
    try {
      final page = await _repository.getCollections(
        status: _status,
        employeeId: _employeeId,
        cursor: _next,
      );
      if (!mounted || load != _load) return;
      _items = [...?_items, ...page.items];
      _next = page.next;
    } catch (e) {
      if (mounted) _message(e.toString(), failed: true);
    } finally {
      if (mounted && load == _load) setState(() => _loadingMore = false);
    }
  }

  Future<void> _decide(
    StaffCollection c,
    Future<void> Function() job,
    String done,
  ) async {
    setState(() => _deciding = c.id);
    try {
      await job();
      if (mounted) _message(done);
    } catch (e) {
      if (mounted) _message(e.toString(), failed: true);
    }
    // Also after a failure: it may have been decided on another phone.
    if (!mounted) return;
    await _reload();
    if (mounted) setState(() => _deciding = null);
  }

  Future<void> _approve(StaffCollection c) => _decide(
    c,
    () => _repository.approve(c.id),
    '${inr(c.amount)} from ${c.borrowerName} saved on ${c.loanNumber}',
  );

  Future<void> _reject(StaffCollection c) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _RejectDialog(collection: c),
    );
    if (reason == null || !mounted) return;
    await _decide(
      c,
      () => _repository.reject(c.id, reason: reason),
      '${c.receiptNo} rejected',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(title: const Text('Approvals')),
    body: Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              for (final s in CollectionStatus.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      s == CollectionStatus.pending ? 'Waiting' : s.label,
                    ),
                    selected: s == _status,
                    onSelected: (_) =>
                        _show(status: s, employeeId: _employeeId),
                  ),
                ),
            ],
          ),
        ),
        Expanded(child: _body()),
      ],
    ),
  );

  Widget _body() {
    final items = _items;
    if (items == null) {
      return _error == null
          ? const BorrowersSkeleton()
          : BorrowersErrorState(message: _error, onRetry: _reload);
    }
    final pending = _status == CollectionStatus.pending;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_waiting.isNotEmpty) ...[
            // What each employee has to hand over; tap for only theirs.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final w in _waiting)
                  FilterChip(
                    label: Text('${w.name} · ${inr(w.amount)} (${w.count})'),
                    selected: w.id == _employeeId,
                    onSelected: (on) => _show(employeeId: on ? w.id : null),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (_employeeId != null && !_waiting.any((w) => w.id == _employeeId))
            TextButton(
              onPressed: () => _show(employeeId: null),
              child: const Text('Show all employees'),
            ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                pending ? 'Nothing is waiting for approval' : 'Nothing here',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textMuted),
              ),
            )
          else if (pending)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Approve only when you have the money. It is then saved on the '
                'loan.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final c in items)
            _ApprovalCard(
              collection: c,
              busy: _deciding == c.id,
              onApprove: _deciding == null ? () => _approve(c) : null,
              onReject: _deciding == null ? () => _reject(c) : null,
            ),
          if (_next != null)
            TextButton(
              onPressed: _loadingMore ? null : _more,
              child: Text(_loadingMore ? 'Loading…' : 'Show more'),
            ),
        ],
      ),
    );
  }
}

class _ApprovalCard extends StatelessWidget {
  const _ApprovalCard({
    required this.collection,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });

  final StaffCollection collection;
  final bool busy;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;

  @override
  Widget build(BuildContext context) {
    final c = collection;
    const muted = TextStyle(fontSize: 13, color: AppColors.textSecondary);
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFEDEFF5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => CollectionReceiptSheet.show(context, c),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      c.borrowerName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    inr(c.amount),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${c.loanNumber} · ${c.purposeLabel} · ${c.mode.label}',
                style: muted,
              ),
              Text(
                'By ${c.employeeName} · ${c.when} · ${c.receiptNo}',
                style: muted,
              ),
              if ((c.note ?? '').isNotEmpty) Text(c.note!, style: muted),
              if (c.aboveDue > 0)
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.byajSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: AppColors.byaj,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${inr(c.aboveDue)} more than what is due now',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (c.status != CollectionStatus.pending)
                Text(
                  c.reason == null
                      ? c.status.label
                      : '${c.status.label}: ${c.reason}',
                  style: TextStyle(
                    color: c.status.color,
                    fontWeight: FontWeight.w700,
                  ),
                )
              else ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: onReject,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.danger,
                        ),
                        child: const Text('Reject'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: onApprove,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.success,
                        ),
                        child: Text(busy ? 'Saving…' : 'Approve'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks why; returns the reason, or null if closed.
class _RejectDialog extends StatefulWidget {
  const _RejectDialog({required this.collection});

  final StaffCollection collection;

  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.collection;
    final reason = _reason.text.trim();
    return AlertDialog(
      title: Text('Reject ${inr(c.amount)}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'The loan does not change. ${c.employeeName} will see your reason.',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            autofocus: true,
            maxLength: 200,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Why? (e.g. cash not received)',
              counterText: '',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Go back'),
        ),
        FilledButton(
          onPressed: reason.length >= 3
              ? () => Navigator.pop(context, reason)
              : null,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.danger,
            minimumSize: const Size(0, 40),
          ),
          child: const Text('Reject collection'),
        ),
      ],
    );
  }
}
