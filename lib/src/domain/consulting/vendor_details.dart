/// What a vendor is: software, cloud, a subcontractor or something else.
enum VendorKind {
  software('Software'),
  cloud('Cloud'),
  subcontractor('Subcontractor'),
  other('Other');

  const VendorKind(this.label);

  final String label;

  static VendorKind? byName(String? name) =>
      VendorKind.values.where((k) => k.name == name).firstOrNull;
}

/// A vendor's contact details, as typed on the vendor form.
class VendorDetails {
  const VendorDetails({
    required this.name,
    this.kind,
    this.kraPin,
    this.email,
    this.phone,
    this.website,
    this.currency,
    this.notes,
  });

  final String name;
  final VendorKind? kind;
  final String? kraPin;
  final String? email;
  final String? phone;
  final String? website;
  final String? currency;
  final String? notes;
}
