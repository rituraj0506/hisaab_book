import 'package:equatable/equatable.dart';

import 'loan_asset.dart';
import 'loan_draft.dart';

export 'loan_asset.dart';

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;
DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;

/// Where one kisht stands today. A kisht due today is not late yet.
enum KishtStatus {
  upcoming,
  due,
  overdue,
  paid,
  cancelled;

  static KishtStatus fromJson(Object? v) =>
      values.firstWhere((s) => s.name == v, orElse: () => KishtStatus.upcoming);
}

enum LoanStatus {
  active,
  closed,

  /// Entered by mistake; cancelled before any payment.
  cancelled;

  static LoanStatus fromJson(Object? v) => switch (v) {
    'closed' => LoanStatus.closed,
    'cancelled' => LoanStatus.cancelled,
    _ => LoanStatus.active,
  };
}

class LoanInstallment extends Equatable {
  const LoanInstallment({
    required this.no,
    required this.dueOn,
    required this.principal,
    required this.interest,
    required this.total,
    this.penalty = 0,
    this.penaltyAuto = 0,
    this.penaltyAdded = 0,
    this.penaltyPaid = 0,
    this.penaltyWaived = 0,
    this.paid = 0,
    double? due,
    this.status = KishtStatus.upcoming,
  }) : due = due ?? total;

  factory LoanInstallment.fromJson(Map<String, dynamic> j) => LoanInstallment(
    no: (j['no'] as num).toInt(),
    dueOn: _date(j['dueOn'])!,
    principal: _num(j['principal']),
    interest: _num(j['interest']),
    total: _num(j['total']),
    penalty: _num(j['penalty']),
    penaltyAuto: _num(j['penaltyAuto']),
    penaltyAdded: _num(j['penaltyAdded']),
    penaltyPaid: _num(j['penaltyPaid']),
    penaltyWaived: _num(j['penaltyWaived']),
    paid: _num(j['paid']),
    due: (j['due'] as num?)?.toDouble(),
    status: KishtStatus.fromJson(j['status']),
  );

  final int no;
  final DateTime dueOn;
  final double principal;
  final double interest;
  final double total;

  /// Automatic (loan rule) + added by the lender.
  final double penalty;
  final double penaltyAuto;
  final double penaltyAdded;
  final double penaltyPaid;
  final double penaltyWaived;
  final double paid;

  /// Still to collect on this kisht: interest + principal only. Penalty is
  /// apart (owner, 6 Dec 2026) — see [penaltyLeft].
  final double due;
  final KishtStatus status;

  bool get partlyPaid => paid > 0 && status != KishtStatus.paid;

  /// Penalty still to collect on this kisht.
  double get penaltyLeft {
    final left = penalty - penaltyPaid - penaltyWaived;
    return left > 0 ? left : 0;
  }

  @override
  List<Object?> get props => [
    no,
    dueOn,
    principal,
    interest,
    total,
    penalty,
    penaltyAuto,
    penaltyAdded,
    penaltyPaid,
    penaltyWaived,
    paid,
    due,
    status,
  ];
}

class ChargeLine extends Equatable {
  const ChargeLine({required this.name, required this.amount, this.percent});

  factory ChargeLine.fromJson(Map<String, dynamic> j) => ChargeLine(
    name: j['name'] as String,
    amount: _num(j['amount']),
    percent: (j['percent'] as num?)?.toDouble(),
  );

  final String name;
  final double amount;
  final double? percent;

  @override
  List<Object?> get props => [name, amount, percent];
}

/// The next kisht (or month's byaj) to collect.
class NextDue extends Equatable {
  const NextDue({this.no, required this.dueOn, required this.amount});

  final int? no;
  final DateTime dueOn;
  final double amount;

  static NextDue? fromJson(Object? v) {
    if (v is! Map<String, dynamic>) return null;
    final dueOn = _date(v['dueOn']);
    if (dueOn == null) return null;
    return NextDue(
      no: (v['no'] as num?)?.toInt(),
      dueOn: dueOn,
      amount: _num(v['amount']),
    );
  }

  @override
  List<Object?> get props => [no, dueOn, amount];
}

/// A loan as the server works it out: from POST /loans/preview (no [id] yet),
/// or a saved loan from the list / details (with status, borrower, progress).
class LoanPreview extends Equatable {
  const LoanPreview({
    this.id,
    this.loanNumber,
    required this.kind,
    required this.principal,
    required this.givenOn,
    required this.payout,
    required this.charges,
    required this.chargesTotal,
    required this.pendingCharges,
    required this.penaltyAmount,
    required this.graceDays,
    this.status = LoanStatus.active,
    this.borrowerId,
    this.borrowerName,
    this.borrowerMobile,
    this.borrowerAddress,
    this.note,
    this.interestMode,
    this.interestMethod,
    this.ratePercent,
    this.ratePer,
    this.interestAmount,
    this.frequency,
    this.installments = const [],
    this.installmentCount = 0,
    this.installmentAmount = 0,
    this.lastInstallmentAmount = 0,
    this.firstDueOn,
    this.firstDueGraceDays = 0,
    this.firstDueChoice,
    this.lastDueOn,
    this.closesInMonths = 0,
    this.closesInDays = 0,
    this.interestTotal = 0,
    this.upfrontInterest = 0,
    this.upfrontInterestOn = false,
    this.weekdays = const [],
    this.chargesCollection,
    this.installmentsTotal = 0,
    this.monthlyInterest = 0,
    this.nextByajDueOn,
    this.interestAccrued = 0,
    this.principalOutstanding = 0,
    this.totalOutstanding = 0,
    double? kishteLeft,
    this.penaltyLeft = 0,
    this.penaltyTotal = 0,
    this.penaltyPaid = 0,
    this.penaltyWaived = 0,
    this.principalPaid = 0,
    this.interestSummary = const InterestSummary(),
    this.paidTotal = 0,
    this.percentRepaid = 0,
    this.paidCount = 0,
    this.overdueCount = 0,
    this.overdueAmount = 0,
    this.daysOverdue = 0,
    this.nextDue,
    this.lastPaymentOn,
    this.closedAt,
    this.byajPenaltyTotal = 0,
    this.byajPenaltyDue = 0,
    this.byajPenaltyWaived = 0,
    this.byajLateMonths = 0,
    this.cancelReason,
    this.assignedTo,
    this.purpose,
    this.purposeOther,
    this.asset,
    this.numberPending = false,
    this.assetHistory = const [],
    this.warnings = const [],
  }) : kishteLeft = kishteLeft ?? (totalOutstanding - penaltyLeft);

  factory LoanPreview.fromJson(Map<String, dynamic> j) {
    final closesIn = j['closesIn'] as Map<String, dynamic>?;
    final penalty = j['penalty'] as Map<String, dynamic>? ?? const {};
    final borrower = j['borrower'] as Map<String, dynamic>?;
    final interest = j['interest'] as Map<String, dynamic>?;
    final kind = LoanKind.fromJson(j['kind'] as String?);
    final byaj = kind == LoanKind.byaj;
    return LoanPreview(
      id: j['id'] as String?,
      loanNumber: j['loanNumber'] as String?,
      kind: kind,
      status: LoanStatus.fromJson(j['status']),
      borrowerId: borrower?['id'] as String?,
      borrowerName: borrower?['name'] as String?,
      borrowerMobile: borrower?['mobile'] as String?,
      borrowerAddress: borrower?['address'] as String?,
      note: j['note'] as String?,
      principal: _num(j['principal']),
      givenOn: _date(j['givenOn']) ?? DateTime.now(),
      payout: _num(j['payout']),
      charges: [
        for (final c in (j['charges'] as List? ?? const []))
          ChargeLine.fromJson(c as Map<String, dynamic>),
      ],
      chargesTotal: _num(j['chargesTotal']),
      pendingCharges: _num(j['pendingCharges']),
      penaltyAmount: _num(penalty['amount']),
      graceDays: (penalty['graceDays'] as num?)?.toInt() ?? 0,
      // Byaj loans send the rate at the top level; EMI / one-time inside "interest".
      interestMode: byaj ? 'rate' : interest?['mode'] as String?,
      interestMethod: byaj
          ? (j['interestType'] == 'flat' ? 'flat' : 'reducing')
          : interest?['method'] as String?,
      ratePercent:
          ((byaj ? j['ratePercent'] : interest?['ratePercent']) as num?)
              ?.toDouble(),
      ratePer: (byaj ? j['ratePeriod'] : interest?['ratePer']) as String?,
      interestAmount: (interest?['amount'] as num?)?.toDouble(),
      frequency: switch (j['frequency']) {
        'daily' => Frequency.daily,
        'weekly' => Frequency.weekly,
        'monthly' => Frequency.monthly,
        _ => null,
      },
      installments: [
        for (final k in (j['installments'] as List? ?? const []))
          LoanInstallment.fromJson(k as Map<String, dynamic>),
      ],
      installmentCount: (j['installmentCount'] as num?)?.toInt() ?? 0,
      installmentAmount: _num(j['installmentAmount']),
      lastInstallmentAmount: _num(j['lastInstallmentAmount']),
      firstDueOn: _date(j['firstDueOn']),
      firstDueGraceDays: (j['firstDueGraceDays'] as num?)?.toInt() ?? 0,
      firstDueChoice: FirstDueChoice.fromJson(j['firstDueChoice']),
      lastDueOn: _date(j['lastDueOn']),
      closesInMonths: (closesIn?['months'] as num?)?.toInt() ?? 0,
      closesInDays: (closesIn?['days'] as num?)?.toInt() ?? 0,
      interestTotal: _num(j['interestTotal']),
      upfrontInterest: _num(j['upfrontInterestAmount']),
      upfrontInterestOn: j['upfrontInterest'] == true,
      weekdays: [
        for (final d in (j['weekdays'] as List? ?? const []))
          (d as num).toInt(),
      ],
      chargesCollection: j['chargesCollection'] as String?,
      installmentsTotal: _num(j['installmentsTotal']),
      monthlyInterest: _num(j['monthlyInterest']),
      nextByajDueOn: _date(j['nextByajDueOn']),
      interestAccrued: _num(j['interestAccrued']),
      principalOutstanding: _num(j['principalOutstanding']),
      totalOutstanding: _num(j['totalOutstanding']),
      kishteLeft: j['kishteLeft'] == null ? null : _num(j['kishteLeft']),
      penaltyLeft: _num(j['penaltyLeft']),
      penaltyTotal: _num(j['penaltyTotal']),
      penaltyPaid: _num(j['penaltyPaid']),
      penaltyWaived: _num(j['penaltyWaived']),
      principalPaid: _num(j['principalPaid']),
      interestSummary: InterestSummary.fromJson(j['interestSummary']),
      paidTotal: _num(j['paidTotal']),
      percentRepaid: (j['percentRepaid'] as num?)?.toInt() ?? 0,
      paidCount: (j['paidCount'] as num?)?.toInt() ?? 0,
      overdueCount: (j['overdueCount'] as num?)?.toInt() ?? 0,
      overdueAmount: _num(j['overdueAmount']),
      daysOverdue: (j['daysOverdue'] as num?)?.toInt() ?? 0,
      nextDue: NextDue.fromJson(j['nextDue']),
      lastPaymentOn: _date(j['lastPaymentOn']),
      closedAt: _date(j['closedAt']),
      byajPenaltyTotal: _num(
        (j['byajPenalty'] as Map<String, dynamic>?)?['total'],
      ),
      byajPenaltyDue: _num((j['byajPenalty'] as Map<String, dynamic>?)?['due']),
      byajPenaltyWaived: _num(
        (j['byajPenalty'] as Map<String, dynamic>?)?['waived'],
      ),
      cancelReason: j['cancelReason'] as String?,
      assignedTo: j['assignedTo'] as String?,
      purpose: LoanPurpose.fromJson(j['purpose']),
      purposeOther: j['purposeOther'] as String?,
      asset: LoanAsset.fromJson(j['asset']),
      numberPending: j['numberPending'] == true,
      assetHistory: [
        for (final h in (j['assetHistory'] as List? ?? const []))
          AssetHistoryEntry.fromJson(h as Map<String, dynamic>),
      ],
      warnings: LoanWarning.listFrom(j['warnings']),
      byajLateMonths:
          ((j['byajPenalty'] as Map<String, dynamic>?)?['lateMonths'] as num?)
              ?.toInt() ??
          0,
    );
  }

  final String? id;
  final String? loanNumber;
  final LoanKind kind;
  final LoanStatus status;
  final String? borrowerId;
  final String? borrowerName;
  final String? borrowerMobile;

  /// Short address ("Rampur, Bareilly"); only in report answers.
  final String? borrowerAddress;
  final String? note;
  final double principal;
  final DateTime givenOn;

  /// Cash the borrower gets in hand.
  final double payout;
  final List<ChargeLine> charges;
  final double chargesTotal;
  final double pendingCharges;
  final double penaltyAmount;
  final int graceDays;

  /// rate | amount | none
  final String? interestMode;

  /// flat | reducing
  final String? interestMethod;
  final double? ratePercent;

  /// loan | year | month | week
  final String? ratePer;
  final double? interestAmount;
  final Frequency? frequency;

  final List<LoanInstallment> installments;
  final int installmentCount;
  final double installmentAmount;
  final double lastInstallmentAmount;
  final DateTime? firstDueOn;

  /// Days the first EMI was moved later without extra interest (0 = none).
  final int firstDueGraceDays;

  /// Preview only: the first EMI is later than usual and the lender chooses
  /// grace (EMI as usual) or interest for the extra days. Null otherwise.
  final FirstDueChoice? firstDueChoice;

  /// "10 days (no extra interest)", or null when no grace was given.
  String? get firstDueGraceText => firstDueGraceDays <= 0
      ? null
      : '${firstDueGraceDays == 1 ? '1 day' : '$firstDueGraceDays days'} '
            '(no extra interest)';
  final DateTime? lastDueOn;
  final int closesInMonths;
  final int closesInDays;
  final double interestTotal;
  final double upfrontInterest;

  /// Interest taken at payout (the choice; [upfrontInterest] is the amount).
  final bool upfrontInterestOn;

  /// Daily EMIs: collection days, 0 = Sunday … 6 = Saturday.
  final List<int> weekdays;

  /// "deduct" or "separate".
  final String? chargesCollection;
  final double installmentsTotal;

  /// Byaj loans only.
  final double monthlyInterest;
  final DateTime? nextByajDueOn;
  final double interestAccrued;

  // Progress as of today (saved loans).
  final double principalOutstanding;

  /// Everything still owed: kishte + penalty + pending charges.
  final double totalOutstanding;

  /// Kishte still owed (interest + principal; byaj + principal on byaj loans).
  final double kishteLeft;

  /// Penalty still owed, kept apart from the kishte (owner, 6 Dec 2026).
  final double penaltyLeft;
  final double penaltyTotal;
  final double penaltyPaid;
  final double penaltyWaived;

  /// Principal paid back so far.
  final double principalPaid;

  /// Interest: total, paid, waived (settle discount), left.
  final InterestSummary interestSummary;

  /// Every kisht is paid; only penalty keeps the loan open.
  bool get onlyPenaltyLeft =>
      status == LoanStatus.active && kishteLeft <= 0.004 && penaltyLeft > 0;
  final double paidTotal;
  final int percentRepaid;
  final int paidCount;
  final int overdueCount;
  final double overdueAmount;
  final int daysOverdue;
  final NextDue? nextDue;

  /// A new payment cannot be dated before this.
  final DateTime? lastPaymentOn;
  final DateTime? closedAt;

  /// Byaj loans: penalty (automatic + added), still to collect, waived.
  final double byajPenaltyTotal;
  final double byajPenaltyDue;
  final double byajPenaltyWaived;
  final int byajLateMonths;

  /// Why the loan was cancelled (status cancelled).
  final String? cancelReason;

  /// What the loan is for (null on older loans), and the text for "Other".
  /// Dealer the loan is assigned to; null = the lender's own loan.
  final String? assignedTo;

  /// "Sharma Motors" or "AK Finance".
  String get assignedToLabel => assignedToLabelOf(assignedTo);
  final LoanPurpose? purpose;
  final String? purposeOther;

  /// Vehicle / chassis number and details (null when none given yet).
  final LoanAsset? asset;

  /// An open E-rickshaw / Two-wheeler loan still waiting for its vehicle number.
  final bool numberPending;

  /// Changes to purpose / numbers after saving, newest first (loan page only).
  final List<AssetHistoryEntry> assetHistory;

  /// Server warnings that came with this answer (preview / save / edit).
  final List<LoanWarning> warnings;

  /// "E-rickshaw", or the lender's own text for Other; null if not set.
  String? get purposeLabel {
    final p = purpose;
    if (p == null) return null;
    if (p == LoanPurpose.other && (purposeOther ?? '').isNotEmpty) return purposeOther;
    return p.label;
  }

  /// Days since the loan was given (for "Number pending · 38 days").
  int get daysSinceGiven {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final given = DateTime(givenOn.year, givenOn.month, givenOn.day);
    final d = today.difference(given).inDays;
    return d < 0 ? 0 : d;
  }

  /// "Number pending · 38 days" / "· 1 day" / "· today".
  String get numberPendingText {
    final d = daysSinceGiven;
    final since = d == 0 ? 'today' : '$d ${d == 1 ? 'day' : 'days'}';
    return 'Number pending · $since';
  }

  /// "E-rickshaw · UP 32 AB 1234" (or "· Number pending"); null when nothing is set.
  String? get purposeLine {
    final parts = <String>[
      ?purposeLabel,
      if ((asset?.vehicleNumber ?? '').isNotEmpty) asset!.vehicleNumber!
      else if (numberPending) 'Number pending',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// True when [query] matches the vehicle or chassis number (any spacing / case).
  bool matchesNumber(String query) {
    final q = cleanNumber(query);
    if (q.length < 2) return false;
    return [asset?.vehicleNumber, asset?.chassisNumber]
        .any((n) => n != null && cleanNumber(n).contains(q));
  }

  bool get isOverdue => overdueCount > 0;

  /// Next due is today.
  bool get dueToday {
    final n = nextDue?.dueOn;
    if (n == null) return false;
    final now = DateTime.now();
    return n.year == now.year && n.month == now.month && n.day == now.day;
  }

  /// Total the borrower pays back (kishte + charges collected later).
  double get totalToCollect => installmentsTotal + pendingCharges;

  /// "12 months", "1 month 15 days", "17 days".
  String get closesInText {
    final parts = <String>[
      if (closesInMonths > 0)
        '$closesInMonths ${closesInMonths == 1 ? 'month' : 'months'}',
      if (closesInDays > 0)
        '$closesInDays ${closesInDays == 1 ? 'day' : 'days'}',
    ];
    return parts.isEmpty ? '0 days' : parts.join(' ');
  }

  /// "18% on loan", "2% per month", "Fixed ₹15000", "No interest".
  String get interestText {
    if (interestMode == 'none') return 'No interest';
    if (interestMode == 'amount') return 'Fixed amount';
    final rate = ratePercent == null
        ? ''
        : (ratePercent! == ratePercent!.roundToDouble()
              ? ratePercent!.toInt().toString()
              : ratePercent.toString());
    final per = switch (ratePer) {
      'loan' => 'on loan amount',
      'year' => 'per year',
      'week' => 'per week',
      _ => 'per month',
    };
    return '$rate% $per';
  }

  @override
  List<Object?> get props => [
    id,
    loanNumber,
    kind,
    status,
    borrowerId,
    borrowerName,
    borrowerAddress,
    principal,
    givenOn,
    payout,
    charges,
    pendingCharges,
    penaltyAmount,
    graceDays,
    interestMode,
    interestMethod,
    ratePercent,
    ratePer,
    interestAmount,
    frequency,
    installments,
    installmentCount,
    installmentAmount,
    lastInstallmentAmount,
    firstDueOn,
    firstDueGraceDays,
    firstDueChoice,
    lastDueOn,
    closesInMonths,
    closesInDays,
    interestTotal,
    upfrontInterest,
    upfrontInterestOn,
    weekdays,
    chargesCollection,
    installmentsTotal,
    monthlyInterest,
    nextByajDueOn,
    interestAccrued,
    totalOutstanding,
    kishteLeft,
    penaltyLeft,
    penaltyTotal,
    penaltyPaid,
    penaltyWaived,
    principalPaid,
    interestSummary,
    paidTotal,
    percentRepaid,
    overdueCount,
    overdueAmount,
    daysOverdue,
    nextDue,
    lastPaymentOn,
    closedAt,
    byajPenaltyTotal,
    byajPenaltyDue,
    byajPenaltyWaived,
    assignedTo,
    purpose,
    purposeOther,
    asset,
    numberPending,
    assetHistory,
    warnings,
  ];
}

/// First EMI later than usual: the EMI with grace (no interest for the extra
/// days) and with interest for them (client requirement, 16 Dec 2026).
class FirstDueChoice extends Equatable {
  const FirstDueChoice({
    required this.lateDays,
    required this.grace,
    required this.withGraceEmi,
    required this.withoutGraceEmi,
  });

  static FirstDueChoice? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    double emi(Object? m) =>
        ((m as Map<String, dynamic>?)?['installmentAmount'] as num?)
            ?.toDouble() ??
        0;
    return FirstDueChoice(
      lateDays: (j['lateDays'] as num?)?.toInt() ?? 0,
      grace: j['grace'] == true,
      withGraceEmi: emi(j['withGrace']),
      withoutGraceEmi: emi(j['withoutGrace']),
    );
  }

  final int lateDays;
  final bool grace;
  final double withGraceEmi;
  final double withoutGraceEmi;

  @override
  List<Object?> get props => [lateDays, grace, withGraceEmi, withoutGraceEmi];
}

/// A loan's interest: total (as scheduled; byaj counted up to today), paid, waived, left.
class InterestSummary extends Equatable {
  const InterestSummary({
    this.total = 0,
    this.paid = 0,
    this.waived = 0,
    this.left = 0,
  });

  factory InterestSummary.fromJson(Object? v) {
    final m = v as Map<String, dynamic>? ?? const {};
    return InterestSummary(
      total: _num(m['total']),
      paid: _num(m['paid']),
      waived: _num(m['waived']),
      left: _num(m['left']),
    );
  }

  final double total;
  final double paid;
  final double waived;
  final double left;

  @override
  List<Object?> get props => [total, paid, waived, left];
}
