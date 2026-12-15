/// How a legacy invoice stands against the consulting path (doc 18 §11).
enum LegacyStatus {
  /// Linked by the person and resolved: posts once.
  linkedResolved,

  /// Looks like a consulting invoice (same client and number, or same
  /// amount and day): nothing merged; the person decides.
  possibleDuplicate,

  /// On the legacy path only.
  legacyOnly,
}

/// The facts the report compares, for either path.
class LegacyInvoiceFacts {
  const LegacyInvoiceFacts({
    required this.id,
    required this.number,
    required this.client,
    required this.clientId,
    required this.issuedDay,
    required this.currency,
    required this.totalMinor,
    required this.consulting,
    this.saleId,
    this.duplicateOfId,
    this.resolution,
  });

  final int id;
  final String number;
  final String client;
  final int? clientId;
  final int issuedDay;
  final String currency;
  final int totalMinor;

  /// On the consulting path (`request_id` set).
  final bool consulting;
  final int? saleId;
  final int? duplicateOfId;
  final String? resolution;
}

/// One row of the reconciliation report.
class LegacyReportRow {
  const LegacyReportRow(this.legacy, this.consulting, this.status, this.why);

  final LegacyInvoiceFacts legacy;
  final LegacyInvoiceFacts? consulting;
  final LegacyStatus status;

  /// Why they were paired, said plainly; empty for legacy only.
  final String why;
}

/// The read-only report of doc 18 §11: every legacy invoice with its
/// possible consulting twin. Pairs only by exact facts (same client and
/// number; or same client, currency, total and day); never merges.
List<LegacyReportRow> legacyReport(List<LegacyInvoiceFacts> all) {
  final consulting = [
    for (final i in all)
      if (i.consulting) i,
  ];
  bool sameClient(LegacyInvoiceFacts a, LegacyInvoiceFacts b) =>
      (a.clientId != null && a.clientId == b.clientId) ||
      a.client.trim().toLowerCase() == b.client.trim().toLowerCase();
  final out = <LegacyReportRow>[];
  for (final l in all.where((i) => !i.consulting)) {
    if (l.resolution != null && l.duplicateOfId != null) {
      final twin = consulting.where((c) => c.id == l.duplicateOfId);
      out.add(
        LegacyReportRow(
          l,
          twin.isEmpty ? null : twin.first,
          LegacyStatus.linkedResolved,
          'resolved: ${l.resolution}',
        ),
      );
      continue;
    }
    LegacyInvoiceFacts? match;
    var why = '';
    for (final c in consulting) {
      if (!sameClient(l, c)) continue;
      if (c.number.trim() == l.number.trim()) {
        match = c;
        why = 'same client and number';
        break;
      }
      if (c.currency == l.currency &&
          c.totalMinor == l.totalMinor &&
          c.issuedDay == l.issuedDay) {
        match = c;
        why = 'same client, amount and day';
      }
    }
    out.add(
      LegacyReportRow(
        l,
        match,
        match == null
            ? LegacyStatus.legacyOnly
            : LegacyStatus.possibleDuplicate,
        why,
      ),
    );
  }
  return out;
}
