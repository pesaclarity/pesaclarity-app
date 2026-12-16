/// A client's contact and billing details, as typed on the client form.
class ClientDetails {
  const ClientDetails({
    required this.name,
    this.kraPin,
    this.email,
    this.phone,
    this.address,
    this.currency,
    this.dueDays,
    this.notes,
  });

  final String name;
  final String? kraPin;
  final String? email;
  final String? phone;
  final String? address;
  final String? currency;
  final int? dueDays;
  final String? notes;
}
