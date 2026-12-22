/// How a receipt is sent: a picture sized for WhatsApp, a PDF, or plain
/// text for SMS.
enum ReceiptFormat {
  picture('Picture'),
  pdf('PDF'),
  text('Text');

  const ReceiptFormat(this.label);

  final String label;
}

/// How receipts print: in colour, or black and white for a thermal printer.
enum ReceiptColour {
  colour('Colour'),
  blackAndWhite('Black and white');

  const ReceiptColour(this.label);

  final String label;
}

/// How an invoice looks (mockup 26): a thin strip of colour, a full band,
/// or lines and type only. The same sections and amounts in each.
enum InvoiceLayout {
  classic('Classic'),
  bold('Bold'),
  minimal('Minimal');

  const InvoiceLayout(this.label);

  final String label;
}

/// The colour on an invoice's strip or band, logo initials and totals
/// (mockup 26). Its values live with the PDF palette.
enum InvoiceColour {
  red('Red'),
  black('Black'),
  navy('Navy'),
  green('Green'),
  teal('Teal'),
  purple('Purple');

  const InvoiceColour(this.label);

  final String label;
}

/// The business's details and choices for its receipts and invoices.
class DocumentSettings {
  const DocumentSettings({
    this.business,
    this.place,
    this.phone,
    this.email,
    this.till,
    this.bank,
    this.kraPin,
    this.showKraPin = false,
    this.prefix,
    this.nextReceipt = 1,
    this.nextInvoice = 1,
    this.footer = 'Thank you, come again!',
    this.offerReceipt = true,
    this.sendAs = ReceiptFormat.picture,
    this.receiptColour = ReceiptColour.colour,
    this.invoiceLayout = InvoiceLayout.classic,
    this.invoiceColour = InvoiceColour.red,
    this.branding = true,
    this.signature = false,
    this.dueDays = 15,
    this.invoiceNote,
    this.timesheetSummary = false,
    this.repeatHeader = true,
  });

  /// Defaults to the space's name.
  final String? business;
  final String? place;
  final String? phone;
  final String? email;

  /// Till or Paybill, such as `Till 000000` or `Paybill 000000 account 123`.
  final String? till;

  /// Bank details for invoices.
  final String? bank;
  final String? kraPin;
  final bool showKraPin;

  /// Before each number, such as `VS-`; defaults to the initials.
  final String? prefix;
  final int nextReceipt;
  final int nextInvoice;
  final String footer;
  final bool offerReceipt;
  final ReceiptFormat sendAs;
  final ReceiptColour receiptColour;
  final InvoiceLayout invoiceLayout;
  final InvoiceColour invoiceColour;

  /// "Made with Pesa Clarity" on invoices and statements.
  final bool branding;

  /// Space to sign and stamp at the end of an invoice.
  final bool signature;

  /// Invoice template (mockup 15): days from issue to due.
  final int dueDays;

  /// Printed on invoices that carry no note of their own, such as
  /// "Export of service".
  final String? invoiceNote;

  /// The attached timesheet as one row per project rather than one per
  /// entry.
  final bool timesheetSummary;

  /// The timesheet's table header on every page.
  final bool repeatHeader;

  /// The business's name: its own, else [space].
  String nameOr(String space) => business ?? space;

  /// `VS` for Vegetable stall.
  static String initials(String name) {
    final words = name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && RegExp('[A-Za-z0-9]').hasMatch(w[0]))
        .toList();
    if (words.isEmpty) return 'B';
    final letters = words.length == 1
        ? words.single.substring(0, words.single.length < 2 ? 1 : 2)
        : '${words[0][0]}${words[1][0]}';
    return letters.toUpperCase();
  }

  String prefixFor(String space) => prefix ?? '${initials(nameOr(space))}-';

  /// `VS-000246`.
  String numberLabel(String space, int number) =>
      '${prefixFor(space)}${number.toString().padLeft(6, '0')}';

  /// `AC-INV-0018`.
  String invoiceLabel(String space, int number) =>
      '${prefixFor(space)}INV-${number.toString().padLeft(4, '0')}';

  /// How to pay, on one line: `Till 000000 · Equity Bank`.
  String? get payLine {
    final parts = [?till, ?bank].where((s) => s.trim().isNotEmpty).toList();
    return parts.isEmpty ? null : parts.join(' · ');
  }

  DocumentSettings copyWith({
    String? Function()? business,
    String? Function()? place,
    String? Function()? phone,
    String? Function()? email,
    String? Function()? till,
    String? Function()? bank,
    String? Function()? kraPin,
    bool? showKraPin,
    String? Function()? prefix,
    int? nextReceipt,
    int? nextInvoice,
    String? footer,
    bool? offerReceipt,
    ReceiptFormat? sendAs,
    ReceiptColour? receiptColour,
    InvoiceLayout? invoiceLayout,
    InvoiceColour? invoiceColour,
    bool? branding,
    bool? signature,
    int? dueDays,
    String? Function()? invoiceNote,
    bool? timesheetSummary,
    bool? repeatHeader,
  }) => DocumentSettings(
    business: business == null ? this.business : business(),
    place: place == null ? this.place : place(),
    phone: phone == null ? this.phone : phone(),
    email: email == null ? this.email : email(),
    till: till == null ? this.till : till(),
    bank: bank == null ? this.bank : bank(),
    kraPin: kraPin == null ? this.kraPin : kraPin(),
    showKraPin: showKraPin ?? this.showKraPin,
    prefix: prefix == null ? this.prefix : prefix(),
    nextReceipt: nextReceipt ?? this.nextReceipt,
    nextInvoice: nextInvoice ?? this.nextInvoice,
    footer: footer ?? this.footer,
    offerReceipt: offerReceipt ?? this.offerReceipt,
    sendAs: sendAs ?? this.sendAs,
    receiptColour: receiptColour ?? this.receiptColour,
    invoiceLayout: invoiceLayout ?? this.invoiceLayout,
    invoiceColour: invoiceColour ?? this.invoiceColour,
    branding: branding ?? this.branding,
    signature: signature ?? this.signature,
    dueDays: dueDays ?? this.dueDays,
    invoiceNote: invoiceNote == null ? this.invoiceNote : invoiceNote(),
    timesheetSummary: timesheetSummary ?? this.timesheetSummary,
    repeatHeader: repeatHeader ?? this.repeatHeader,
  );

  Map<String, Object?> toJson() => {
    'business': ?business,
    'place': ?place,
    'phone': ?phone,
    'email': ?email,
    'till': ?till,
    'bank': ?bank,
    'kraPin': ?kraPin,
    'showKraPin': showKraPin,
    'prefix': ?prefix,
    'nextReceipt': nextReceipt,
    'nextInvoice': nextInvoice,
    'footer': footer,
    'offerReceipt': offerReceipt,
    'sendAs': sendAs.name,
    'receiptColour': receiptColour.name,
    'invoiceLayout': invoiceLayout.name,
    'invoiceColour': invoiceColour.name,
    // Read by versions before the layouts, so a downgrade keeps the band.
    'invoiceHeader': invoiceLayout == InvoiceLayout.bold ? 'band' : 'strip',
    'branding': branding,
    'signature': signature,
    'dueDays': dueDays,
    'invoiceNote': ?invoiceNote,
    'timesheetSummary': timesheetSummary,
    'repeatHeader': repeatHeader,
  };

  static DocumentSettings fromJson(Map<String, Object?>? json) {
    if (json == null) return const DocumentSettings();
    String? text(String key) {
      final v = json[key];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    int whole(String key, int fallback) {
      final v = json[key];
      return v is num && v >= 1 ? v.toInt() : fallback;
    }

    final footer = json['footer'];
    return DocumentSettings(
      business: text('business'),
      place: text('place'),
      phone: text('phone'),
      email: text('email'),
      till: text('till'),
      bank: text('bank'),
      kraPin: text('kraPin'),
      showKraPin: json['showKraPin'] == true,
      prefix: text('prefix'),
      nextReceipt: whole('nextReceipt', 1),
      nextInvoice: whole('nextInvoice', 1),
      footer: footer is String ? footer.trim() : 'Thank you, come again!',
      offerReceipt: json['offerReceipt'] != false,
      sendAs:
          ReceiptFormat.values
              .where((f) => f.name == json['sendAs'])
              .firstOrNull ??
          ReceiptFormat.picture,
      receiptColour:
          ReceiptColour.values
              .where((c) => c.name == json['receiptColour'])
              .firstOrNull ??
          ReceiptColour.colour,
      invoiceLayout:
          InvoiceLayout.values
              .where((l) => l.name == json['invoiceLayout'])
              .firstOrNull ??
          (json['invoiceHeader'] == 'band'
              ? InvoiceLayout.bold
              : InvoiceLayout.classic),
      invoiceColour:
          InvoiceColour.values
              .where((c) => c.name == json['invoiceColour'])
              .firstOrNull ??
          InvoiceColour.red,
      branding: json['branding'] != false,
      signature: json['signature'] == true,
      dueDays: whole('dueDays', 15),
      invoiceNote: text('invoiceNote'),
      timesheetSummary: json['timesheetSummary'] == true,
      repeatHeader: json['repeatHeader'] != false,
    );
  }
}

/// Kinds of file kept for documents.
abstract final class DocumentFileKind {
  static const logo = 'logo';
  static const mpesaQr = 'mpesaQr';
  static const attachment = 'attachment';
}
