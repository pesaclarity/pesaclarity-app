// Phase 1, S5 (screen 1): "Ignore similar messages" fits later messages with
// the same words and any amount, date, time or code. Synthetic messages.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/reader/message_pattern.dart';

const _enquiry =
    'Your M-PESA balance was Ksh5,000.00 on 12/12/26 at 9:14 AM. '
    'Ref TLC4XYZ12.';

void main() {
  group('MessagePattern', () {
    final pattern = MessagePattern.of(_enquiry);

    test('a KES 5,000 enquiry fits enquiries with other amounts', () {
      expect(
        pattern.read(
          'Your M-PESA balance was Ksh12,480.50 on 3/1/27 at 11:02 PM. '
          'Ref TLD9QWE34.',
        ),
        [
          (PatternField.amount, '12,480.50'),
          (PatternField.date, '3/1/27'),
          (PatternField.time, '11:02 PM'),
          (PatternField.code, 'TLD9QWE34'),
        ],
      );
      expect(pattern.fits(_enquiry.toLowerCase()), isTrue);
    });

    test('other words, or a word where an amount was, do not fit', () {
      expect(
        pattern.fits(
          'Your M-PESA loan balance was Ksh5,000.00 on 12/12/26 at 9:14 AM. '
          'Ref TLC4XYZ12.',
        ),
        isFalse,
      );
      expect(
        pattern.fits(
          'Your M-PESA balance was Kshfive on 12/12/26 at 9:14 AM. '
          'Ref TLC4XYZ12.',
        ),
        isFalse,
      );
      // A payment no reader read is not a balance enquiry.
      expect(
        pattern.fits('TLC4XYZ12 Confirmed. Ksh5,000.00 sent to JOHN DOE.'),
        isFalse,
      );
      expect(pattern.fits('$_enquiry Thank you.'), isFalse);
    });

    test('kept as JSON, it reads the same', () {
      final again = MessagePattern.fromJson(pattern.toJson());
      expect(again.toJson(), pattern.toJson());
      expect(again.fits(_enquiry), isTrue);
      expect(again.hasFields, isTrue);
      expect(MessagePattern.of('Welcome to Bonga').hasFields, isFalse);
    });
  });

  test('shown with its fields marked, and by name on a rule', () {
    expect(MessagePattern.marked(_enquiry), [
      ('Your M-PESA balance was Ksh', null),
      ('5,000.00', PatternField.amount),
      (' on ', null),
      ('12/12/26', PatternField.date),
      (' at ', null),
      ('9:14 AM', PatternField.time),
      ('. Ref ', null),
      ('TLC4XYZ12', PatternField.code),
      ('.', null),
    ]);
    expect(
      MessagePattern.of(_enquiry).shown.map((p) => p.$1).join(),
      'Your M-PESA balance was Kshamount on date at time. Ref code.',
    );
  });

  test('the balance an enquiry shows', () {
    expect(enquiryBalanceMinor(_enquiry), 500000);
    expect(enquiryBalanceMinor('Balance: KES 1,234.5'), 123450);
    expect(enquiryBalanceMinor('Your one-time code is 4821'), isNull);
  });

  test('a rule kind is guessed from the words', () {
    expect(RuleKind.guess(_enquiry), RuleKind.balanceEnquiry);
    expect(RuleKind.guess('Your one-time code is 4821'), RuleKind.otp);
    expect(
      RuleKind.guess('You qualify for a Fuliza limit of Ksh2,000'),
      RuleKind.loanOffer,
    );
    expect(
      RuleKind.guess('Transaction failed. Insufficient funds'),
      RuleKind.failure,
    );
    expect(RuleKind.of('promotion'), RuleKind.promotion);
    expect(RuleKind.of('unknown'), RuleKind.other);
  });
}
