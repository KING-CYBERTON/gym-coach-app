import 'package:flutter_test/flutter_test.dart';
import 'package:gym_coach/check_in.dart';

void main() {
  test('only the ways the gym has on are offered, in a steady order', () {
    expect(CheckInWay.fromNames(['email', 'printedQr', 'unknown']), [
      CheckInWay.printedQr,
      CheckInWay.email,
    ]);
    expect(CheckInWay.fromNames(null), isEmpty);
  });

  test('a gym check-in code is told apart from other QR codes', () {
    expect(looksLikeCheckInCode('GCIN1.gym1.P.zv4hQ2bP70NmwyDvGfsYMA'), isTrue);
    expect(looksLikeCheckInCode(' GCIN1.gym1.59339040.zv4hQ2bP70NmwyDvGfsYMA\n'), isTrue);
    expect(looksLikeCheckInCode('https://example.com'), isFalse);
    expect(looksLikeCheckInCode('GCIN1.gym1.P.short'), isFalse);
  });

  test('the answer says whether they came in or went out', () {
    expect(readAnswer({'kind': 'in', 'message': 'Checked in.'}), (
      checkedIn: true,
      message: 'Checked in.',
    ));
    expect(readAnswer({'kind': 'out'}).checkedIn, isFalse);
  });
}
