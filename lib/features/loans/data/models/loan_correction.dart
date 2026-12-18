import 'loan_draft.dart';
import 'loan_preview.dart';

/// The first EMI date the server picks when none is chosen: one month / one
/// week after the loan date, or the next collection day (daily).
DateTime usualFirstDue(DateTime givenOn, Frequency f, Set<int> weekdays) {
  switch (f) {
    case Frequency.monthly:
      final lastDay = DateTime(givenOn.year, givenOn.month + 2, 0).day;
      return DateTime(
        givenOn.year,
        givenOn.month + 1,
        givenOn.day > lastDay ? lastDay : givenOn.day,
      );
    case Frequency.weekly:
      return DateTime(givenOn.year, givenOn.month, givenOn.day + 7);
    case Frequency.daily:
      var d = DateTime(givenOn.year, givenOn.month, givenOn.day + 1);
      // Dart: Monday 1 … Sunday 7; the server: Sunday 0 … Saturday 6.
      while (weekdays.isNotEmpty && !weekdays.contains(d.weekday % 7)) {
        d = DateTime(d.year, d.month, d.day + 1);
      }
      return d;
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// The Give loan form filled from a saved loan, to correct it (owner,
/// 18 Dec 2026). Saving it unchanged gives back the same loan.
LoanDraft draftFromLoan(LoanPreview l) {
  final frequency = l.frequency ?? Frequency.monthly;
  final weekdays = l.weekdays.isEmpty
      ? {0, 1, 2, 3, 4, 5, 6}
      : l.weekdays.toSet();
  DateTime? firstDueOn;
  var grace = true;
  if (l.kind == LoanKind.emi && l.firstDueOn != null) {
    final usual = usualFirstDue(l.givenOn, frequency, weekdays);
    if (!_sameDay(l.firstDueOn!, usual)) {
      firstDueOn = l.firstDueOn;
      // Later than usual: keep the choice made when the loan was given.
      if (l.firstDueOn!.isAfter(usual)) grace = l.firstDueGraceDays > 0;
    }
  }
  final mode =
      InterestMode.values.asNameMap()[l.interestMode] ?? InterestMode.none;
  return LoanDraft(
    borrowerId: l.borrowerId,
    kind: l.kind,
    principal: l.principal,
    givenOn: DateTime(l.givenOn.year, l.givenOn.month, l.givenOn.day),
    loanNumber: l.loanNumber ?? '',
    note: l.note ?? '',
    interestMode: mode,
    method:
        InterestMethod.values.asNameMap()[l.interestMethod] ??
        InterestMethod.flat,
    ratePercent: mode == InterestMode.rate ? l.ratePercent : null,
    ratePer: RatePer.values.asNameMap()[l.ratePer] ?? RatePer.month,
    interestAmount: mode == InterestMode.amount ? l.interestAmount : null,
    upfrontInterest: l.upfrontInterestOn,
    count: l.kind == LoanKind.emi ? l.installmentCount : null,
    frequency: frequency,
    weekdays: weekdays,
    firstDueOn: firstDueOn,
    firstDueGrace: grace,
    dueOn: l.kind == LoanKind.oneTime ? l.lastDueOn : null,
    charges: [
      for (final c in l.charges)
        c.percent != null
            ? LoanCharge(name: c.name, percent: c.percent)
            : LoanCharge(name: c.name, amount: c.amount),
    ],
    chargesCollection:
        ChargesCollection.values.asNameMap()[l.chargesCollection] ??
        ChargesCollection.deduct,
    penaltyAmount: l.penaltyAmount,
    graceDays: l.graceDays,
    dealerChosen: (l.assignedTo ?? '').trim().isNotEmpty,
    dealerName: l.assignedTo ?? '',
    purpose: l.purpose,
    purposeOther: l.purposeOther ?? '',
    vehicleNumber: l.asset?.vehicleNumber ?? '',
    chassisNumber: l.asset?.chassisNumber ?? '',
    assetDetails: l.asset?.details ?? '',
  );
}
