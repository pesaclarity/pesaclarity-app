/// Withholding tax rates on savings returns, in basis points. Statutory
/// figures: verify with KRA (kra.go.ke) or an accountant before relying on
/// them. Each is a named constant so nothing is hardcoded silently.
abstract final class SavingsWithholding {
  /// Interest paid to a Kenyan resident by a bank, a money market fund or
  /// on a fixed deposit: 15%, final tax (Income Tax Act, Third Schedule).
  /// Verify with KRA.
  static const residentInterest = 1500;

  /// Dividends and interest a SACCO pays its members: 5% (Income Tax Act,
  /// Third Schedule). Verify with KRA.
  static const saccoDividend = 500;

  /// Interest on infrastructure bonds the CBK lists as tax-exempt: 0%.
  /// Applies only to the specific bonds gazetted as exempt. Verify with
  /// KRA / CBK for each issue.
  static const exemptInfrastructureBond = 0;
}
