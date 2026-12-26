/// Backend base URL, settings and every API path in one place.
class ApiEndPoint {
  ApiEndPoint._();

  /// Backend URL. The default is the laptop's Wi-Fi IP so a real phone on the
  /// same Wi-Fi can reach the local server. If the app cannot connect, run
  /// `ipconfig` on the laptop and update this IP (it changes when Wi-Fi changes).
  /// Android emulator: use http://10.0.2.2:5000/api/v1 instead.

  // static const String baseUrl = String.fromEnvironment(
  //   'BASE_URL',
  //   defaultValue: 'http://192.168.10.140:5000/api/v1',
  // );

  // static const String baseUrl = String.fromEnvironment(
  //   'BASE_URL',
  //   defaultValue: 'https://hisaab-book-cs0p.onrender.com/api/v1',
  // );

  static const String baseUrl = String.fromEnvironment(
    'BASE_URL',
    defaultValue: 'https://hisaab-book-bhxc.onrender.com/api/v1',
  );

  /// 60 s: the free Render server takes 30–50 s to wake up after 15 idle minutes; a shorter
  /// wait failed the first request of the day (and once lost a refresh answer).
  static const Duration connectTimeout = Duration(seconds: 60);
  static const Duration receiveTimeout = Duration(seconds: 60);

  // Auth
  static const String register = '/auth/register';
  static const String login = '/auth/login';
  static const String refreshToken = '/auth/refresh';
  static const String logout = '/auth/logout';
  static const String me = '/auth/me';
  static const String changePassword = '/auth/change-password';

  /// Auth calls that must never trigger the automatic token refresh.
  static const Set<String> noRefreshPaths = {
    register,
    login,
    refreshToken,
    logout,
  };

  // Dashboard
  static const String dashboard = '/dashboard';

  // Borrowers
  static const String borrowers = '/borrowers';
  static String borrower(String id) => '/borrowers/$id';
  static String borrowerRestore(String id) => '/borrowers/$id/restore';

  // Loans
  static const String loans = '/loans';
  static const String loanPreview = '/loans/preview';
  static const String loanNextNumber = '/loans/next-number';
  static const String loanCounts = '/loans/counts';
  static String loan(String id) => '/loans/$id';
  static String loanAsset(String id) => '/loans/$id/asset';
  static String loanTransactions(String id) => '/loans/$id/transactions';
  static String loanSettle(String id) => '/loans/$id/settle';
  static String loanSettlement(String id) => '/loans/$id/settlement';
  static String loanCancel(String id) => '/loans/$id/cancel';
  static String loanStatement(String id) => '/loans/$id/statement';
  static String borrowerStatement(String id) => '/borrowers/$id/statement';

  // Payments
  static String loanPayments(String loanId) => '/loans/$loanId/payments';
  static String paymentPreview(String loanId) =>
      '/loans/$loanId/payments/preview';
  static String loanPenalties(String loanId) => '/loans/$loanId/penalties';
  static String paymentUndo(String loanId, String paymentId) =>
      '/loans/$loanId/payments/$paymentId/undo';

  // Collections (late / due today / coming up)
  static const String collections = '/collections';
  static const String collectionDues = '/collections/dues';

  // Employees (the lender's side)
  static const String employees = '/employees';
  static const String employeesAssign = '/employees/assign';
  static const String employeesLate = '/employees/late-borrowers';
  static String employee(String id) => '/employees/$id';
  static String employeeDisable(String id) => '/employees/$id/disable';
  static String employeeEnable(String id) => '/employees/$id/enable';
  static String employeeResetPassword(String id) =>
      '/employees/$id/reset-password';

  // The employee's own side
  static const String collectionRequests = '/collection-requests';
  static String collectionApprove(String id) =>
      '/collection-requests/$id/approve';
  static String collectionReject(String id) =>
      '/collection-requests/$id/reject';
  static const String staffHome = '/staff/home';
  static const String staffBorrowers = '/staff/borrowers';
  static String staffBorrower(String id) => '/staff/borrowers/$id';
  static String staffCollect(String loanId) =>
      '/staff/loans/$loanId/collections';
  static const String staffReports = '/staff/reports';
  static const String staffCollections = '/staff/collections';
  static String staffCollectionCancel(String id) =>
      '/staff/collections/$id/cancel';

  // Reports
  static const String reportKamai = '/reports/kamai';
  static const String reportPar = '/reports/par';
  // Dealer names used on loans ("Assigned to"), for the report filter.
  static const String loanDealers = '/loans/dealers';
  static const String reportStatement = '/reports/statement';
  static const String reportEmployees = '/reports/employees';
  static const String reportMonthly = '/reports/monthly';
}
