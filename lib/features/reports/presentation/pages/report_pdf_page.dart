import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../data/models/kamai_models.dart';
import '../../data/models/statement_models.dart';
import '../../domain/reports_repository.dart';
import '../../pdf/report_pdf.dart';

/// Hands the finished PDF to the phone (WhatsApp, Drive, print …).
typedef PdfSharer = Future<void> Function(Uint8List bytes, String fileName);

Future<void> sharePdfWithPhone(Uint8List bytes, String fileName) =>
    Printing.sharePdf(bytes: bytes, filename: fileName);

/// Quick time choices for reports that need a from–to range.
enum ReportRange {
  thisMonth('This month'),
  lastMonth('Last month'),
  last3Months('Last 3 months'),
  thisYear('This year'),
  custom('Choose dates');

  const ReportRange(this.label);

  final String label;

  /// From–to for [today]; null for [custom].
  DateTimeRange? range(DateTime today) {
    final t = DateTime(today.year, today.month, today.day);
    DateTime monthEnd(int y, int m) => DateTime(y, m + 1, 0);
    return switch (this) {
      thisMonth => DateTimeRange(
        start: DateTime(t.year, t.month),
        end: monthEnd(t.year, t.month),
      ),
      lastMonth => DateTimeRange(
        start: DateTime(t.year, t.month - 1),
        end: monthEnd(t.year, t.month - 1),
      ),
      last3Months => DateTimeRange(
        start: DateTime(t.year, t.month - 2),
        end: monthEnd(t.year, t.month),
      ),
      thisYear => DateTimeRange(
        start: DateTime(t.year),
        end: DateTime(t.year, 12, 31),
      ),
      custom => null,
    };
  }
}

/// Make a report as a PDF and share it.
class ReportPdfPage extends StatefulWidget {
  const ReportPdfPage({
    super.key,
    required this.lender,
    this.initialType = ReportType.collection,
    this.share = sharePdfWithPhone,
    this.fonts,
    this.today,
  });

  /// Shown at the top of every PDF.
  final String lender;
  final ReportType initialType;
  final PdfSharer share;

  /// Fonts for the PDF (tests pass their own; the app loads Roboto from assets).
  final Future<({pw.Font regular, pw.Font bold})> Function()? fonts;
  final DateTime? today;

  static Future<void> open(
    BuildContext context, [
    ReportType type = ReportType.collection,
  ]) => Navigator.of(context).pushNamed(AppRoutes.reportPdf, arguments: type);

  @override
  State<ReportPdfPage> createState() => _ReportPdfPageState();
}

class _ReportPdfPageState extends State<ReportPdfPage> {
  late ReportType _type = widget.initialType;
  ReportRange _rangeChoice = ReportRange.thisMonth;
  late DateTimeRange _range = ReportRange.thisMonth.range(_today)!;
  KamaiPeriod _kamaiPeriod = KamaiPeriod.month;
  late int _kamaiYear = _today.year;
  bool _working = false;
  String? _error;

  DateTime get _today => widget.today ?? DateTime.now();

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(_today.year + 5, 12, 31),
      initialDateRange: _range,
    );
    if (picked == null) return;
    setState(() {
      _rangeChoice = ReportRange.custom;
      _range = picked;
    });
  }

  void _chooseRange(ReportRange r) {
    if (r == ReportRange.custom) {
      _pickRange();
      return;
    }
    setState(() {
      _rangeChoice = r;
      _range = r.range(_today)!;
    });
  }

  String? get _problem {
    if (!_type.needsRange) return null;
    if (_range.end.difference(_range.start).inDays > 366) {
      return 'Choose at most one year.';
    }
    return null;
  }

  Future<void> _make() async {
    final repo = context.read<ReportsRepository>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final input = ReportPdfInput(
        type: _type,
        lender: widget.lender,
        generatedAt: DateTime.now(),
        statement: _type.isStatement
            ? await repo.statement(_type, from: _range.start, to: _range.end)
            : null,
        par: _type == ReportType.par ? await repo.par() : null,
        kamai: _type == ReportType.kamai
            ? await repo.kamai(
                period: _kamaiPeriod,
                year: _kamaiPeriod == KamaiPeriod.month ? _kamaiYear : null,
              )
            : null,
      );
      final fonts = widget.fonts != null
          ? await widget.fonts!()
          : await loadReportFonts();
      final bytes = await buildReportPdf(
        input,
        regular: fonts.regular,
        bold: fonts.bold,
      );
      await widget.share(bytes, reportFileName(_type, _today));
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            backgroundColor: AppColors.success,
            content: Text('${_type.title} PDF is ready'),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e is ApiException
            ? e.message
            : 'Could not make the PDF. Check your internet and try again.',
      );
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'Report PDFs',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
        children: [
          const FieldLabel('Report'),
          for (final t in ReportType.values) ...[
            _TypeTile(
              type: t,
              selected: t == _type,
              onTap: () => setState(() => _type = t),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          if (_type.needsRange) ...[
            const FieldLabel('Time'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in ReportRange.values)
                  ChoiceChip(
                    label: Text(r.label),
                    selected: _rangeChoice == r,
                    onSelected: (_) => _chooseRange(r),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${AppTheme.date(_range.start)} to ${AppTheme.date(_range.end)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ] else if (_type == ReportType.kamai) ...[
            const FieldLabel('Time'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final y in [_today.year, _today.year - 1])
                  ChoiceChip(
                    label: Text('Year $y'),
                    selected:
                        _kamaiPeriod == KamaiPeriod.month && _kamaiYear == y,
                    onSelected: (_) => setState(() {
                      _kamaiPeriod = KamaiPeriod.month;
                      _kamaiYear = y;
                    }),
                  ),
                ChoiceChip(
                  label: const Text('All years'),
                  selected: _kamaiPeriod == KamaiPeriod.year,
                  onSelected: (_) =>
                      setState(() => _kamaiPeriod = KamaiPeriod.year),
                ),
              ],
            ),
          ] else
            Text(
              'As of today, ${AppTheme.date(_today)}.',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          if (problem != null || _error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                problem ?? _error!,
                style: const TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: _working || problem != null ? null : _make,
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: _working
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.picture_as_pdf_rounded),
            label: Text(
              _working ? 'Making PDF…' : 'Make PDF and share',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }
}

class _TypeTile extends StatelessWidget {
  const _TypeTile({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final ReportType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? AppColors.primarySoft : Colors.white,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: selected ? AppColors.primary : const Color(0xFFEDEFF5),
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? AppColors.primary : AppColors.textMuted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        type.title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        type.help,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
