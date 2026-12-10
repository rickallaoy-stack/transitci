import 'package:flutter_test/flutter_test.dart';
import 'package:transit_ci/utils/phone_ci.dart';

void main() {
  group('PhoneCI.normaliser', () {
    test('accepte un numéro avec +225 et des espaces', () {
      expect(PhoneCI.normaliser('+225 07 00 00 00 00'), '+2250700000000');
      expect(PhoneCI.normaliser('+225 01 01 68 83 00'), '+2250101688300');
    });

    test('accepte les préfixes 00225 et 225', () {
      expect(PhoneCI.normaliser('002250700000000'), '+2250700000000');
      expect(PhoneCI.normaliser('2250700000000'), '+2250700000000');
    });

    test('accepte la saisie locale à 10 chiffres', () {
      expect(PhoneCI.normaliser('07 00 00 00 00'), '+2250700000000');
      expect(PhoneCI.normaliser('2500000000'), '+2252500000000');
    });

    test('refuse l\'ancien format à 8 chiffres', () {
      expect(PhoneCI.normaliser('01016883'), isNull);
      expect(PhoneCI.normaliser('+225 01 01 68 83'), isNull);
    });

    test('refuse les préfixes inconnus et les saisies vides', () {
      expect(PhoneCI.normaliser('09 00 00 00 00'), isNull);
      expect(PhoneCI.normaliser(''), isNull);
      expect(PhoneCI.normaliser('+33 6 12 34 56 78'), isNull);
      expect(PhoneCI.normaliser('abc'), isNull);
    });
  });
}
