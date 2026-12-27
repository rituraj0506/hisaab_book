import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/cubits/auth_cubit.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../../employees/presentation/widgets/popup_card.dart'
    show EmployeeAvatar;
import '../../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../../data/models/employee_collection_models.dart';
import '../../data/models/statement_models.dart';
import '../../domain/reports_repository.dart';
import '../../export/report_tables.dart' show modeLabel;
import '../../export/xlsx_writer.dart';
import '../../pdf/report_pdf.dart';
import 'report_pdf_page.dart';

String _payments(int n) => '$n ${n == 1 ? 'payment' : 'payments'}';

/// One person's collections, with every payment.
class PersonCollectionsPage extends StatelessWidget {
  const PersonCollectionsPage({
    super.key,
    required this.who,
    required this.name,
    this.time = ReportRange.thisMonth,
    this.dates,
  });

  /// An employee id, or [EmployeeCollections.self].
  final String who;
  final String name;

  /// The dates it starts with ([dates] for chosen ones).
  final ReportRange time;
  final DateTimeRange? dates;

  static Future<void> open(
    BuildContext context, {
    required String who,
    required String name,
    ReportRange time = ReportRange.thisMonth,
    DateTimeRange? dates,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          PersonCollectionsPage(who: who, name: name, time: time, dates: dates),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(title: Text(name)),
    body: EmployeeCollectionsView(
      who: who,
      name: name,
      time: time,
      dates: dates,
    ),
  );
}

/// Who collected how much: everybody (tap one for their payments), or with
/// [who] one person and their payments.
class EmployeeCollectionsView extends StatefulWidget {
  const EmployeeCollectionsView({
    super.key,
    this.who,
    this.name,
    this.time = ReportRange.thisMonth,
    this.dates,
    this.share = shareReportWithPhone,
    this.fonts,
  });

  final String? who;
  final String? name;
  final ReportRange time;
  final DateTimeRange? dates;

  /// Shares a file (tests pass their own).
  final ReportSharer share;

  /// Fonts for the PDF (tests pass their own; the app loads Roboto).
  final Future<({pw.Font regular, pw.Font bold})> Function()? fonts;

  @override
  State<EmployeeCollectionsView> createState() =>
      _EmployeeCollectionsViewState();
}

class _EmployeeCollectionsViewState extends State<EmployeeCollectionsView> {
  late ReportRange _time = widget.time;
  late DateTimeRange _dates = widget.dates ?? _time.range(DateTime.now())!;
  EmployeeCollections? _report;
  String? _error;
  ReportFormat? _making;

  /// Counts loads, so a slow answer for other dates is dropped.
  int _load = 0;

  ReportsRepository get _repository => context.read<ReportsRepository>();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  String _text(Object e, String other) => e is ApiException ? e.message : other;

  void _message(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), backgroundColor: AppColors.danger),
    );

  Future<void> _reload() async {
    final load = ++_load;
    try {
      final report = await _repository.employeeCollections(
        from: _dates.start,
        to: _dates.end,
        who: widget.who,
      );
      if (!mounted || load != _load) return;
      setState(() {
        _report = report;
        _error = null;
      });
    } catch (e) {
      if (!mounted || load != _load) return;
      final text = _text(e, 'Could not load. Check your internet.');
      if (_report == null) {
        setState(() => _error = text);
      } else {
        _message(text);
      }
    }
  }

  Future<void> _choose(ReportRange time) async {
    final now = DateTime.now();
    var dates = time.range(now);
    if (dates == null) {
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(now.year, now.month, now.day),
        initialDateRange: _dates.end.isAfter(now)
            ? DateTimeRange(
                start: _dates.start,
                end: DateTime(now.year, now.month, now.day),
              )
            : _dates,
      );
      if (picked == null || !mounted) return;
      if (picked.duration.inDays > 366) {
        _message('Choose at most one year.');
        return;
      }
      dates = picked;
    }
    setState(() {
      _time = time;
      _dates = dates!;
      _report = null; // never old amounts under new dates
      _error = null;
    });
    _reload();
  }

  /// A file is never waited for longer than this.
  static const _patience = Duration(seconds: 30);

  Future<void> _download(ReportFormat format) async {
    if (_making != null) return;
    final user = context.read<AuthCubit>().state.user;
    setState(() => _making = format);
    try {
      // One person's payments are on the screen already; everybody's are only
      // loaded for the file.
      final loaded = widget.who == null ? null : _report;
      final report =
          loaded ??
          await _repository
              .employeeCollections(
                from: _dates.start,
                to: _dates.end,
                who: widget.who ?? EmployeeCollections.all,
              )
              .timeout(
                _patience,
                onTimeout: () => throw ApiException(
                  'Server is taking too long. Please try again.',
                ),
              );
      final now = DateTime.now();
      final input = ReportPdfInput(
        type: ReportType.employees,
        lender: user?.displayName ?? 'AK Finance',
        lenderMobile: user?.mobile,
        generatedAt: now,
        employees: report,
        onePerson: widget.who != null,
      );
      final Uint8List bytes;
      if (format == ReportFormat.pdf) {
        final fonts = await (widget.fonts ?? loadReportFonts)();
        bytes = await buildReportPdf(
          input,
          regular: fonts.regular,
          bold: fonts.bold,
        );
      } else {
        bytes = buildReportXlsx(input);
      }
      if (!mounted) return;
      // Made: the button must not wait for the phone's share sheet.
      setState(() => _making = null);
      await widget.share(
        bytes,
        reportFileName(
          ReportType.employees,
          now,
          person: widget.who == null ? null : widget.name,
          extension: format.extension,
        ),
        format,
      );
    } catch (e) {
      if (mounted) {
        _message(
          _text(e, 'Could not make the ${format.label} file. Try again.'),
        );
      }
    } finally {
      if (mounted && _making == format) setState(() => _making = null);
    }
  }

  Future<void> _open(PersonCollections p) async {
    await PersonCollectionsPage.open(
      context,
      who: p.id ?? EmployeeCollections.self,
      name: p.id == null ? 'You' : p.name ?? '',
      time: _time,
      dates: _dates,
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    // Newest first on the screen.
    final rows = report?.rows.reversed.toList() ?? const <CollectedRow>[];
    final people = widget.who == null
        ? report?.people ?? const <PersonCollections>[]
        : const <PersonCollections>[];
    return RefreshIndicator(
      onRefresh: _reload,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
              child: Row(
                children: [
                  for (final r in ReportRange.values)
                    if (r != ReportRange.allTime)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(r.label),
                          selected: r == _time,
                          onSelected: (_) => _choose(r),
                        ),
                      ),
                ],
              ),
            ),
          ),
          if (report == null)
            SliverFillRemaining(
              child: _error == null
                  ? const BorrowersSkeleton()
                  : BorrowersErrorState(message: _error, onRetry: _reload),
            )
          else ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
              sliver: SliverToBoxAdapter(
                child: _TotalsCard(
                  totals: report.totals,
                  dates: _dates,
                  making: _making,
                  onDownload: _download,
                ),
              ),
            ),
            if (widget.who == null)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                sliver: SliverList.separated(
                  itemCount: people.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _PersonCard(
                    person: people[i],
                    all: report.totals.received.amount,
                    onTap: () => _open(people[i]),
                  ),
                ),
              )
            else if (rows.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Nothing collected in this time',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                sliver: SliverList.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _RowCard(row: rows[i]),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Received in these dates, how it was paid, what is not on a loan, and files.
class _TotalsCard extends StatelessWidget {
  const _TotalsCard({
    required this.totals,
    required this.dates,
    required this.making,
    required this.onDownload,
  });

  final PersonCollections totals;
  final DateTimeRange dates;
  final ReportFormat? making;
  final ValueChanged<ReportFormat> onDownload;

  @override
  Widget build(BuildContext context) {
    const soft = TextStyle(fontSize: 13, color: AppColors.onNavyMuted);
    final from = AppTheme.date(dates.start);
    final to = AppTheme.date(dates.end);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(from == to ? from : '$from to $to', style: soft),
          const SizedBox(height: 6),
          Text(
            inr(totals.received.amount),
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: Colors.white,
            ),
          ),
          Text(
            'Received · ${_payments(totals.received.count)}',
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          if (totals.byMode.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(_modes(totals.byMode), style: soft),
            ),
          if (totals.waiting.count > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${inr(totals.waiting.amount)} more is waiting for approval',
                style: soft,
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (final f in ReportFormat.values) ...[
                if (f != ReportFormat.values.first) const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    key: ValueKey('employees-${f.name}'),
                    onPressed: making == null ? () => onDownload(f) : null,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      foregroundColor: Colors.white,
                      disabledForegroundColor: AppColors.onNavyMuted,
                      side: const BorderSide(color: Color(0x55FFFFFF)),
                    ),
                    icon: Icon(
                      f == ReportFormat.pdf
                          ? Icons.picture_as_pdf_rounded
                          : Icons.table_chart_rounded,
                      size: 18,
                    ),
                    label: Text(making == f ? 'Making…' : f.label),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// "Cash ₹1,100 · UPI ₹500".
String _modes(Map<String, double> byMode) => [
  for (final m in const ['cash', 'upi', 'bank', 'other'])
    if ((byMode[m] ?? 0) > 0) '${modeLabel(m)} ${inr(byMode[m]!)}',
].join(' · ');

/// White card used for people and payments.
class _Card extends StatelessWidget {
  const _Card({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: Color(0xFFEDEFF5)),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    ),
  );
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.person,
    required this.all,
    required this.onTap,
  });

  final PersonCollections person;

  /// Received by everybody, for the share bar.
  final double all;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = person;
    final you = p.id == null;
    const muted = TextStyle(fontSize: 12.5, color: AppColors.textMuted);
    Widget tag(String text, Color color, Color back) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: back,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
    return _Card(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (you)
                const CircleAvatar(
                  radius: 22,
                  backgroundColor: AppColors.primarySoft,
                  child: Icon(Icons.person_rounded, color: AppColors.primary),
                )
              else
                EmployeeAvatar(name: p.name ?? '', size: 44, active: p.active),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      you ? 'You' : p.name ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      [
                        _payments(p.received.count),
                        if (!p.active) 'Login off',
                      ].join(' · '),
                      style: muted,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                inr(p.received.amount),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
              ),
            ],
          ),
          if (p.received.amount > 0) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (p.received.amount / all).clamp(0, 1),
                minHeight: 6,
                color: AppColors.success,
                backgroundColor: AppColors.surfaceMuted,
              ),
            ),
            const SizedBox(height: 6),
            Text(_modes(p.byMode), style: muted),
          ],
          if (p.waiting.count + p.rejected.count > 0) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (p.waiting.count > 0)
                  tag(
                    'Waiting ${inr(p.waiting.amount)}',
                    AppColors.byaj,
                    AppColors.byajSoft,
                  ),
                if (p.rejected.count > 0)
                  tag(
                    'Rejected ${inr(p.rejected.amount)}',
                    AppColors.danger,
                    AppColors.dangerSoft,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RowCard extends StatelessWidget {
  const _RowCard({required this.row});

  final CollectedRow row;

  @override
  Widget build(BuildContext context) {
    final r = row;
    const muted = TextStyle(fontSize: 12.5, color: AppColors.textSecondary);
    final received = r.status == CollectedStatus.received;
    return _Card(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.borrower,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  '${r.loanNumber} · ${r.purposeLabel} · ${modeLabel(r.mode)}',
                  style: muted,
                ),
                Text(
                  [AppTheme.date(r.date), ?r.receiptNo].join(' · '),
                  style: muted,
                ),
                if (!received)
                  Text(
                    r.reason == null
                        ? r.status.label
                        : '${r.status.label}: ${r.reason}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: r.status == CollectedStatus.waiting
                          ? AppColors.byaj
                          : AppColors.danger,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            inr(r.amount),
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              // Not on a loan: not counted in the amount on top.
              color: received ? AppColors.success : AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
