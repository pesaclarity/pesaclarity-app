// An invoice package (doc 16 §7): the generated invoice and timesheet and
// kept documents (supplier receipts, eTIMS invoices) in an order the
// person sets, each included or not. Kept documents are never changed.

enum PackageItemKind { invoice, timesheet, receipt, etims }

class PackageItem {
  const PackageItem(this.kind, {this.documentId, this.included = true});

  final PackageItemKind kind;

  /// The kept document; null for generated pages.
  final int? documentId;
  final bool included;

  PackageItem toggled() =>
      PackageItem(kind, documentId: documentId, included: !included);

  @override
  bool operator ==(Object other) =>
      other is PackageItem &&
      other.kind == kind &&
      other.documentId == documentId &&
      other.included == included;

  @override
  int get hashCode => Object.hash(kind, documentId, included);

  @override
  String toString() =>
      '${kind.name}${documentId == null ? '' : '#$documentId'}'
      '${included ? '' : ' (left out)'}';
}

/// The standard order: invoice, timesheet, receipts, eTIMS documents.
const standardKindOrder = [
  PackageItemKind.invoice,
  PackageItemKind.timesheet,
  PackageItemKind.receipt,
  PackageItemKind.etims,
];

/// [items] ordered by a client's saved kind order (owner default 6), kinds
/// it does not name after, keeping each kind's own order; a kind the
/// client left out starts left out.
List<PackageItem> orderByKinds(
  List<PackageItem> items,
  List<({PackageItemKind kind, bool included})> kinds,
) {
  final rank = {for (final (i, k) in kinds.indexed) k.kind: i};
  final excluded = {
    for (final k in kinds)
      if (!k.included) k.kind,
  };
  final indexed = items.indexed.toList()
    ..sort((a, b) {
      final ra = rank[a.$2.kind] ?? kinds.length + a.$2.kind.index;
      final rb = rank[b.$2.kind] ?? kinds.length + b.$2.kind.index;
      return ra != rb ? ra.compareTo(rb) : a.$1.compareTo(b.$1);
    });
  return [
    for (final (_, item) in indexed)
      excluded.contains(item.kind)
          ? PackageItem(item.kind, documentId: item.documentId, included: false)
          : item,
  ];
}

/// [items] with the one at [from] moved to [to].
List<PackageItem> moveItem(List<PackageItem> items, int from, int to) {
  final out = [...items];
  final item = out.removeAt(from);
  out.insert(to.clamp(0, out.length), item);
  return out;
}

/// The kind order [items] show, for saving as a client's default.
List<({PackageItemKind kind, bool included})> kindOrder(
  List<PackageItem> items,
) {
  final seen = <PackageItemKind>{};
  return [
    for (final i in items)
      if (seen.add(i.kind)) (kind: i.kind, included: i.included),
  ];
}
