import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../../loans/data/models/loan_asset.dart';
import '../../data/models/employee_collection_models.dart';
import '../../data/models/kamai_models.dart';
import '../../data/models/statement_models.dart';
import '../../domain/reports_repository.dart';
import '../../export/xlsx_writer.dart';
import '../../pdf/report_pdf.dart';

/// The file a report is made as.
enum ReportFormat {
  pdf('PDF', 'pdf', 'application/pdf'),
  excel(
    'Excel',
    'xlsx',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  );

  const ReportFormat(this.label, this.extension, this.mimeType);

  final String label;
  final String extension;
  final String mimeType;
}

/// Hands the finished file to the phone (WhatsApp, Drive, Excel, print …).
typedef ReportSharer = Future<void> Function(
  Uint8List bytes,
  String fileName,
  ReportFormat format,
);

Future<void> shareReportWithPhone(
  Uint8List bytes,
  String fileName,
  ReportFormat format,
) async {
  if (format == ReportFormat.pdf) {
    await Printing.sharePdf(bytes: bytes, filename: fileName);
    return;
  }
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, name: fileName, mimeType: format.mimeType)],
      fileNameOverrides: [fileName],
      subject: fileName,
    ),
  );
}

/// Quick time choices for reports that need a from–to range.
enum ReportRange {
  today('Today'),
  thisMonth('This month'),
  lastMonth('Last month'),
  last3Months('Last 3 months'),
  thisYear('This year'),
  custom('Choose dates'),

  /// Overdue, interest and penalty only (owner, 18 Dec 2026): no dates, as of today.
  allTime('All time');

  const ReportRange(this.label);

  final String label;

  /// From–to for [today]; null for [custom] and [allTime].
  DateTimeRange? range(DateTime today) {
    final t = DateTime(today.year, today.month, today.day);
    DateTime monthEnd(int y, int m) => DateTime(y, m + 1, 0);
    return switch (this) {
      ReportRange.today => DateTimeRange(start: t, end: t),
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
      custom || allTime => null,
    };
  }
}

/// Where an employee's report comes from (`StaffRepository.statement`).
typedef StaffStatement = Future<ReportStatement> Function(
  ReportType type, {
  DateTime? from,
  DateTime? to,
  bool allLoans,
  ExpectedShow show,
});

/// Make a report as a PDF or an Excel file and share it.
class ReportPdfPage extends StatefulWidget {
  const ReportPdfPage({
    super.key,
    required this.lender,
    this.lenderMobile,
    this.initialType = ReportType.collection,
    this.share = shareReportWithPhone,
    this.fonts,
    this.today,
  }) : staffStatement = null;

  /// The same page for an employee: only [ReportType.staff], of their own
  /// borrowers, up to the end of this month. [lender] is the employee here.
  const ReportPdfPage.staff({
    super.key,
    required this.lender,
    this.lenderMobile,
    required StaffStatement this.staffStatement,
    this.share = shareReportWithPhone,
    this.fonts,
    this.today,
  }) : initialType = ReportType.expected;

  /// Null on the lender's page.
  final StaffStatement? staffStatement;

  /// Shown at the top of every report.
  final String lender;

  /// Shown next to the name, so the report can be used to call.
  final String? lenderMobile;
  final ReportType initialType;
  final ReportSharer share;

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
  ReportFormat _format = ReportFormat.pdf;
  late ReportRange _rangeChoice = widget.initialType.timeOptional
      ? ReportRange.allTime
      : ReportRange.thisMonth;
  late DateTimeRange _range = ReportRange.thisMonth.range(_today)!;

  bool get _staff => widget.staffStatement != null;

  /// Interest / penalty reports: closed loans too.
  bool _allLoans = false;

  /// Expected repayments: all, paid only or unpaid only (owner, 18 Dec 2026).
  ExpectedShow _show = ExpectedShow.all;

  /// "Assigned to" filter (owner, 16 Dec 2026): null = all loans, [_self] =
  /// the lender's own loans, else a dealer name. Dealers come from the server.
  String? _assignedTo;
  List<String> _dealers = const [];
  static const _self = 'self';

  @override
  void initState() {
    super.initState();
    if (!_staff) _loadDealers();
  }

  Future<void> _loadDealers() async {
    try {
      final names = await context.read<ReportsRepository>().dealers();
      if (mounted) setState(() => _dealers = names);
    } catch (_) {
      // No list (offline): "All loans" and the own business still work.
    }
  }

  /// Risk, Profit (owner, 18 Dec 2026) and every statement report can be
  /// narrowed to one dealer.
  bool get _dealerFilter =>
      !_staff &&
      (_type.isStatement ||
          _type == ReportType.par ||
          _type == ReportType.kamai);

  String? get _assignedToLabel => switch (_assignedTo) {
    null => null,
    _self => kOwnBusiness,
    final name => name,
  };
  bool _working = false;
  String? _error;

  /// No dates: overdue / interest / penalty as of today (D3).
  bool get _allTime =>
      _type.timeOptional && _rangeChoice == ReportRange.allTime;

  /// Dates sent with the report, or null (all time / no time).
  DateTimeRange? get _dates => _type.hasTime && !_allTime ? _range : null;

  /// A new report: overdue / interest / penalty start on All time, the
  /// others on the dates already chosen (This month at first).
  void _chooseType(ReportType t) {
    setState(() {
      if (t.timeOptional && !_type.timeOptional) {
        _rangeChoice = ReportRange.allTime;
      } else if (!t.timeOptional && _rangeChoice == ReportRange.allTime) {
        _rangeChoice = ReportRange.thisMonth;
        _range = ReportRange.thisMonth.range(_today)!;
      }
      _type = t;
    });
  }

  DateTime get _today => widget.today ?? DateTime.now();

  /// The last day an employee may choose, as on the server: every EMI still to
  /// come would add up to the total left on the loan.
  DateTime get _lastDay => _staff
      ? ReportRange.thisMonth.range(_today)!.end
      : DateTime(_today.year + 5, 12, 31);

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: _lastDay,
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
    if (r == ReportRange.allTime) {
      setState(() => _rangeChoice = r);
      return;
    }
    setState(() {
      _rangeChoice = r;
      final range = r.range(_today)!;
      _range = range.end.isAfter(_lastDay)
          ? DateTimeRange(start: range.start, end: _lastDay)
          : range;
    });
  }

  String? get _problem {
    final dates = _dates;
    if (dates == null) return null;
    if (dates.end.difference(dates.start).inDays > 366) {
      return 'Choose at most one year.';
    }
    return null;
  }

  Future<void> _make() async {
    final staff = widget.staffStatement;
    // Not used (and not there) for an employee.
    late final repo = context.read<ReportsRepository>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final input = ReportPdfInput(
        type: _type,
        lender: widget.lender,
        lenderMobile: widget.lenderMobile,
        generatedAt: DateTime.now(),
        forEmployee: _staff,
        statement: staff != null
            ? await staff(
                _type,
                from: _dates?.start,
                to: _dates?.end,
                allLoans: _allLoans,
                show: _show,
              )
            : _type.isStatement
            ? await repo.statement(
                _type,
                from: _dates?.start,
                to: _dates?.end,
                allLoans: _allLoans,
                assignedTo: _assignedTo,
                show: _show,
              )
            : null,
        employees: _type == ReportType.employees
            ? await repo.employeeCollections(
                from: _range.start,
                to: _range.end,
                who: EmployeeCollections.all,
              )
            : null,
        par: _type == ReportType.par
            ? await repo.par(assignedTo: _assignedTo)
            : null,
        assignedToLabel: _dealerFilter ? _assignedToLabel : null,
        kamai: _type == ReportType.kamai
            ? await repo.kamai(
                period: KamaiPeriod.month,
                from: _range.start,
                to: _range.end,
                assignedTo: _assignedTo,
              )
            : null,
      );
      final Uint8List bytes;
      if (_format == ReportFormat.pdf) {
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
        reportFileName(_type, _today, extension: _format.extension),
        _format,
      );
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            backgroundColor: AppColors.success,
            content: Text('${_type.title} ${_format.label} is ready'),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e is ApiException
            ? e.message
            : 'Could not make the ${_format.label} file. Check your internet and try again.',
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
          'Download reports',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
        children: [
          const FieldLabel('File'),
          SegmentedButton<ReportFormat>(
            segments: [
              for (final f in ReportFormat.values)
                ButtonSegment(
                  value: f,
                  label: Text(f.label),
                  icon: Icon(
                    f == ReportFormat.pdf
                        ? Icons.picture_as_pdf_rounded
                        : Icons.table_chart_rounded,
                  ),
                ),
            ],
            selected: {_format},
            onSelectionChanged: (s) => setState(() => _format = s.first),
          ),
          const SizedBox(height: 6),
          Text(
            _format == ReportFormat.pdf
                ? 'PDF: ready to print or send on WhatsApp.'
                : 'Excel: amounts and dates you can add up, sort and filter.',
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          const FieldLabel('Report'),
          if (_staff)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Of the borrowers assigned to you.',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
          for (final t in _staff ? ReportType.staff : ReportType.values) ...[
            _TypeTile(
              type: t,
              selected: t == _type,
              onTap: () => _chooseType(t),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          if (_type.hasTime) ...[
            const FieldLabel('Time'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in ReportRange.values)
                  if (r != ReportRange.allTime || _type.timeOptional)
                    ChoiceChip(
                      key: ValueKey('report-range-${r.name}'),
                      label: Text(r.label),
                      selected: _rangeChoice == r,
                      onSelected: (_) => _chooseRange(r),
                    ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _allTime
                  ? 'All time, as of today, ${AppTheme.date(_today)}.'
                  : '${AppTheme.date(_range.start)} to ${AppTheme.date(_range.end)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (!_allTime && _type.timeOptional) ...[
              const SizedBox(height: 4),
              Text(
                _type == ReportType.overdue
                    ? 'Late EMIs that were due in this time.'
                    : 'Only EMIs due in this time.',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ] else
            Text(
              'As of today, ${AppTheme.date(_today)}.',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          if (_type.hasScope) ...[
            const SizedBox(height: 12),
            const FieldLabel('Loans'),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Open loans'),
                  selected: !_allLoans,
                  onSelected: (_) => setState(() => _allLoans = false),
                ),
                ChoiceChip(
                  label: const Text('All loans'),
                  selected: _allLoans,
                  onSelected: (_) => setState(() => _allLoans = true),
                ),
              ],
            ),
          ],
          if (_type == ReportType.expected) ...[
            const SizedBox(height: 12),
            const FieldLabel('Show'),
            Wrap(
              spacing: 8,
              children: [
                for (final s in ExpectedShow.values)
                  ChoiceChip(
                    key: ValueKey('report-show-${s.name}'),
                    label: Text(s.label),
                    selected: _show == s,
                    onSelected: (_) => setState(() => _show = s),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              switch (_show) {
                ExpectedShow.all => 'Every EMI due in this time.',
                ExpectedShow.paid => 'EMIs paid in full (nothing left).',
                ExpectedShow.unpaid =>
                  'EMIs with money still left, part-paid included.',
              },
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
          if (_dealerFilter) ...[
            const SizedBox(height: 12),
            const FieldLabel('Assigned to'),
            DropdownButtonFormField<String?>(
              key: const Key('report-assigned-to'),
              initialValue: _assignedTo,
              isExpanded: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.handshake_rounded),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('All')),
                const DropdownMenuItem(value: _self, child: Text(kOwnBusiness)),
                for (final d in _dealers)
                  DropdownMenuItem(value: d, child: Text(d)),
              ],
              onChanged: (v) => setState(() => _assignedTo = v),
            ),
          ],
        ],
      ),
      // The reason the button is off or why making the file failed stays right above
      // the pinned button, always in sight (BUG-18).
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (problem != null || _error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  problem ?? _error!,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            SizedBox(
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
                    : Icon(
                        _format == ReportFormat.pdf
                            ? Icons.picture_as_pdf_rounded
                            : Icons.table_chart_rounded,
                      ),
                label: Text(
                  _working
                      ? 'Making ${_format.label}…'
                      : 'Make ${_format.label} and share',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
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
