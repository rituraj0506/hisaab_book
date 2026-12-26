import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../../employees/presentation/pages/assign_by_late_page.dart';
import '../../../loans/presentation/pages/loan_details_page.dart';
import '../../../loans/presentation/widgets/loan_card.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../../../core/network/dio_client.dart';
import '../../../auth/presentation/cubits/auth_cubit.dart';
import '../../data/models/par_models.dart';
import '../../data/models/statement_models.dart';
import '../../domain/reports_repository.dart';
import '../../export/xlsx_writer.dart';
import '../../pdf/report_pdf.dart';
import 'report_pdf_page.dart';
import '../cubits/par_cubit.dart';

/// "52.8%" or "0%".
String pct(double v) =>
    '${v == v.roundToDouble() ? v.toInt() : v.toStringAsFixed(1)}%';

/// Portfolio at Risk: how much of the money out is stuck with late loans.
class ParView extends StatefulWidget {
  const ParView({super.key, this.share = shareReportWithPhone, this.fonts});

  /// Shares a bucket's PDF (tests pass their own).
  final ReportSharer share;

  /// Fonts for the PDF (tests pass their own; the app loads Roboto).
  final Future<({pw.Font regular, pw.Font bold})> Function()? fonts;

  @override
  State<ParView> createState() => _ParViewState();
}

class _ParViewState extends State<ParView> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Buckets whose file is being made (the icons show a spinner).
  final _making = <String>{};

  /// One "Late by days" bucket as its own PDF (owner, 16 Dec 2026) or Excel
  /// file (owner, 18 Dec 2026): only the late loans of that bucket, with
  /// address, for and assigned to.
  Future<void> _download(ParBucket bucket, ReportFormat format) async {
    if (_making.contains(bucket.key)) return;
    final repo = context.read<ReportsRepository>();
    final messenger = ScaffoldMessenger.of(context);
    String lender = 'AK Finance';
    String? mobile;
    try {
      final user = context.read<AuthCubit>().state.user;
      lender = user?.displayName ?? lender;
      mobile = user?.mobile;
    } catch (_) {
      // Not logged in (tests): the business name.
    }
    setState(() => _making.add(bucket.key));
    try {
      final par = await repo.par(bucket: bucket.key);
      final now = DateTime.now();
      final input = ReportPdfInput(
        type: ReportType.par,
        lender: lender,
        lenderMobile: mobile,
        generatedAt: now,
        par: par,
        parBucket: (key: bucket.key, label: bucket.label),
      );
      final Uint8List bytes;
      if (format == ReportFormat.pdf) {
        final fonts = widget.fonts != null
            ? await widget.fonts!()
            : await loadReportFonts();
        bytes = await buildReportPdf(
          input,
          regular: fonts.regular,
          bold: fonts.bold,
        );
      } else {
        bytes = buildReportXlsx(input);
      }
      await widget.share(
        bytes,
        riskBucketFileName(bucket.key, now, extension: format.extension),
        format,
      );
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              e is ApiException
                  ? e.message
                  : 'Could not make the ${format.label} file. Check your internet and try again.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _making.remove(bucket.key));
    }
  }

  Future<void> _open(ParItem item) async {
    final cubit = context.read<ParCubit>();
    await LoanDetailsPage.open(context, item.loan);
    cubit.load(); // a payment there changes the numbers
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ParCubit, ParState>(
      builder: (context, state) {
        final cubit = context.read<ParCubit>();
        final r = state.report;
        if (r == null && state.status == ParStatus.failure) {
          return BorrowersErrorState(
            message: state.errorMessage,
            onRetry: cubit.load,
          );
        }
        if (r == null) return const Center(child: CircularProgressIndicator());
        final bucketLabel = state.bucket == null
            ? null
            : r.buckets
                  .where((b) => b.key == state.bucket)
                  .map((b) => b.label)
                  .firstOrNull;
        return RefreshIndicator(
          onRefresh: cubit.load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
            children: [
              const Text(
                'Share of the loan book with loans that are late. The whole balance of a late loan counts as at risk.',
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
              const SizedBox(height: 14),
              _BookCard(report: r),
              const SizedBox(height: 16),
              const Text(
                'Late by days',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              _Buckets(
                buckets: r.buckets,
                selected: state.bucket,
                onTap: cubit.selectBucket,
                making: _making,
                onDownload: _download,
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => AssignByLatePage.open(context),
                icon: const Icon(Icons.group_add_rounded),
                label: const Text('Assign to employees'),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      bucketLabel == null
                          ? 'Late loans'
                          : 'Loans · $bucketLabel',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (state.bucket != null)
                    TextButton(
                      onPressed: () => cubit.selectBucket(null),
                      child: const Text('All late'),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _search,
                onChanged: cubit.search,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'Name, mobile or loan no.',
                  prefixIcon: Icon(Icons.search_rounded),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              if (r.items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    state.search.isNotEmpty
                        ? 'No loan matches "${state.search}"'
                        : state.bucket == null
                        ? 'No loan is late. Nothing is at risk.'
                        : 'No loans here.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textMuted),
                  ),
                )
              else
                for (final item in r.items) ...[
                  _ParLoanCard(item: item, onTap: () => _open(item)),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        );
      },
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({required this.report});

  final ParReport report;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEDEFF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Loan book · still owed on open loans',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${inr(report.bookAmount)}  ·  ${report.bookCount} ${report.bookCount == 1 ? 'loan' : 'loans'}',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final (i, level) in report.levels.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _LevelTile(level: level)),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _LevelTile extends StatelessWidget {
  const _LevelTile({required this.level});

  final ParLevel level;

  @override
  Widget build(BuildContext context) {
    final risky = level.percent > 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 8, 10),
      decoration: BoxDecoration(
        color: risky ? AppColors.dangerSoft : AppColors.background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'PAR ${level.days}+',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: risky ? AppColors.danger : AppColors.textSecondary,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              pct(level.percent),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              AppTheme.rupees(level.amount),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            '${level.count} ${level.count == 1 ? 'loan' : 'loans'}',
            style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Ageing buckets as rows with a share bar; tap one to list its loans.
class _Buckets extends StatelessWidget {
  const _Buckets({
    required this.buckets,
    required this.selected,
    required this.onTap,
    required this.making,
    required this.onDownload,
  });

  final List<ParBucket> buckets;
  final String? selected;
  final ValueChanged<String> onTap;
  final Set<String> making;
  final void Function(ParBucket bucket, ReportFormat format) onDownload;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEDEFF5)),
      ),
      child: Column(
        children: [
          for (final (i, b) in buckets.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14),
            _BucketRow(
              bucket: b,
              selected: b.key == selected,
              onTap: () => onTap(b.key),
              making: making.contains(b.key),
              // Late buckets with loans only: "Not late" and empty ones have no file.
              onDownload: b.key != 'current' && b.count > 0
                  ? (format) => onDownload(b, format)
                  : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _BucketRow extends StatelessWidget {
  const _BucketRow({
    required this.bucket,
    required this.selected,
    required this.onTap,
    this.making = false,
    this.onDownload,
  });

  final ParBucket bucket;
  final bool selected;
  final VoidCallback onTap;
  final bool making;

  /// Null: no download for this bucket.
  final ValueChanged<ReportFormat>? onDownload;

  @override
  Widget build(BuildContext context) {
    final late = bucket.key != 'current';
    final barColor = late ? AppColors.danger : AppColors.success;
    return Material(
      color: selected ? AppColors.primarySoft : Colors.transparent,
      child: InkWell(
        key: ValueKey('par-bucket-${bucket.key}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      bucket.label,
                      style: TextStyle(
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '${bucket.count} · ${AppTheme.rupees(bucket.balance)} · ${pct(bucket.percent)}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (onDownload != null)
                    if (making)
                      const SizedBox(
                        width: 72,
                        height: 28,
                        child: Center(
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    else ...[
                      _FileIcon(
                        key: ValueKey('par-download-${bucket.key}'),
                        tooltip: 'Download PDF',
                        icon: Icons.picture_as_pdf_rounded,
                        onPressed: () => onDownload!(ReportFormat.pdf),
                      ),
                      _FileIcon(
                        key: ValueKey('par-excel-${bucket.key}'),
                        tooltip: 'Download Excel',
                        icon: Icons.table_chart_rounded,
                        onPressed: () => onDownload!(ReportFormat.excel),
                      ),
                    ],
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (bucket.percent / 100).clamp(0, 1),
                  minHeight: 6,
                  color: barColor,
                  backgroundColor: AppColors.surfaceMuted,
                ),
              ),
              if (late && bucket.overdueAmount > 0) ...[
                const SizedBox(height: 4),
                Text(
                  '${inr(bucket.overdueAmount)} of it is late',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ParLoanCard extends StatelessWidget {
  const _ParLoanCard({required this.item, required this.onTap});

  final ParItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = item.loan;
    final name = l.borrowerName ?? 'Borrower';
    final late = item.days > 0;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFEDEFF5)),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: late
                    ? AppColors.dangerSoft
                    : AppColors.successSoft,
                child: Text(
                  AppTheme.initials(name),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: late ? AppColors.danger : AppColors.success,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      [?l.loanNumber, loanKindLabel(l)].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    Text(
                      late
                          ? '${item.days} ${item.days == 1 ? 'day' : 'days'} late · ${inr(item.overdueAmount)} late'
                          : 'Not late',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: late ? AppColors.danger : AppColors.success,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    inr(item.balance),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Text(
                    'balance',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small file icon next to a late bucket (PDF or Excel).
class _FileIcon extends StatelessWidget {
  const _FileIcon({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 36,
    height: 28,
    child: IconButton(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      iconSize: 20,
      color: AppColors.primary,
      icon: Icon(icon),
      onPressed: onPressed,
    ),
  );
}
