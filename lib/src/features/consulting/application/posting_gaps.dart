import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/database_providers.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/consulting_journal.dart';
import '../../../data/repositories/transactions_repository.dart';

/// What a posting gap is (mockup 23), from its reason as the Books give it.
enum GapKind {
  /// Withholding in another currency with no KES certificate amount.
  withholding('Add amount'),

  /// A payment in a third currency with no confirmed rate.
  thirdCurrency('Confirm rate'),

  /// Client credit with no confirmed value in the base currency.
  credit('Set KES value'),

  /// A supplier paid in another currency with no rate on the payment.
  supplierRate('Add rate'),

  /// Paid and recovered differ: stays on Recoverable from clients.
  difference('Review');

  const GapKind(this.action);

  /// The button that opens the place to give what is missing.
  final String action;
}

/// One thing the consulting Books leave out (mockup 23), with where to
/// give what is missing.
class GapItem {
  const GapItem({
    required this.kind,
    required this.title,
    required this.detail,
    this.invoiceId,
    this.clientId,
    this.paymentId,
    this.paidMinor,
    this.recoveredMinor,
  });

  final GapKind kind;
  final String title;
  final String detail;
  final int? invoiceId;
  final int? clientId;

  /// For [GapKind.withholding]: the withheld-tax row the certificate
  /// amount goes on (`invoice_payments.certificate_base_minor`).
  final int? paymentId;

  /// For [GapKind.difference]: paid and recovered, base currency minor
  /// units, as the Books computed them.
  final int? paidMinor;
  final int? recoveredMinor;

  int get differenceMinor => (recoveredMinor ?? 0) - (paidMinor ?? 0);
}

GapKind _kindOf(String source, String reason) {
  if (reason.contains('difference stays')) return GapKind.difference;
  if (reason.startsWith('withholding')) return GapKind.withholding;
  if (reason.contains('third currency')) return GapKind.thirdCurrency;
  if (source.startsWith('credit:')) return GapKind.credit;
  return GapKind.supplierRate;
}

/// Every posting gap, in the order the Books give them; empty when the
/// database does not keep consulting Books.
final postingGapsProvider = FutureProvider<List<GapItem>>((ref) async {
  ref.watch(ledgerChangesProvider);
  final db = ref.watch(appDatabaseProvider);
  final out = <GapItem>[];
  for (final (:invoiceId, :gap) in await ConsultingJournal(db).gaps()) {
    final kind = _kindOf(gap.source, gap.reason);
    final id = int.tryParse(gap.source.split(':').last);
    switch (kind) {
      case GapKind.withholding || GapKind.thirdCurrency:
        final inv = invoiceId == null
            ? null
            : await (db.select(
                db.invoices,
              )..where((i) => i.id.equals(invoiceId))).getSingleOrNull();
        out.add(
          GapItem(
            kind: kind,
            invoiceId: invoiceId,
            paymentId: kind == GapKind.withholding ? id : null,
            title:
                '${inv?.number ?? 'Invoice'} · '
                '${kind == GapKind.withholding ? 'withholding' : 'payment in a third currency'}',
            detail: kind == GapKind.withholding
                ? 'Kept back, no KES certificate amount yet'
                : 'No confirmed rate to KES',
          ),
        );
      case GapKind.credit:
        final c = id == null
            ? null
            : await (db.select(
                db.clientCredits,
              )..where((x) => x.id.equals(id))).getSingleOrNull();
        final client = c == null
            ? null
            : await (db.select(
                db.clients,
              )..where((x) => x.id.equals(c.clientId))).getSingleOrNull();
        out.add(
          GapItem(
            kind: kind,
            clientId: c?.clientId,
            title: 'Client credit · ${client?.name ?? 'a client'}',
            detail: 'Credit with no confirmed KES value',
          ),
        );
      case GapKind.supplierRate || GapKind.difference:
        final x = id == null
            ? null
            : await (db.select(
                db.reimbursableExpenses,
              )..where((r) => r.id.equals(id))).getSingleOrNull();
        final numbers = [
          for (final m in RegExp(r'-?\d+').allMatches(gap.reason))
            int.parse(m.group(0)!),
        ];
        out.add(
          GapItem(
            kind: kind,
            title: kind == GapKind.difference
                ? 'Recoverable from clients'
                : '${x?.supplier ?? 'Supplier'} · supplier payment',
            detail: kind == GapKind.difference
                ? '${x?.supplier ?? 'An on-behalf expense'}: paid and '
                      'recovered differ'
                : 'Paid with no rate to KES on the payment',
            paidMinor: kind == GapKind.difference && numbers.length >= 2
                ? numbers[0]
                : null,
            recoveredMinor: kind == GapKind.difference && numbers.length >= 2
                ? numbers[1]
                : null,
          ),
        );
    }
  }
  return out;
});

/// The gaps of invoice [invoiceId] (mockup 23 B).
final invoiceGapsProvider = FutureProvider.family<List<GapItem>, int>(
  (ref, invoiceId) async => [
    for (final g in await ref.watch(postingGapsProvider.future))
      if (g.invoiceId == invoiceId) g,
  ],
);

/// Records the KES certificate amount on withheld-tax row [paymentId]
/// (mockup 23 B) and refreshes the gaps.
Future<void> saveCertificateAmount(
  WidgetRef ref,
  int paymentId,
  int baseMinor,
) async {
  await ref
      .read(consultingBillingRepositoryProvider)
      .setCertificateAmount(paymentId, baseMinor);
  ref.invalidate(postingGapsProvider);
}
