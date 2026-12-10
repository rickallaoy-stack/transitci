/// Validation et normalisation des numéros de téléphone ivoiriens.
///
/// Format actuel (plan de numérotation 2021) : `+225` suivi de 10 chiffres.
/// Les mobiles commencent par 01, 05 ou 07 ; les fixes par 25 ou 27, donc
/// `[02]` en première position. L'ancien format à 8 chiffres (ex. 01016883)
/// n'est plus valide.
class PhoneCI {
  PhoneCI._();

  static const String messageErreur =
      'Numéro invalide. Format attendu : +225 suivi de 10 chiffres '
      '(ex. +225 07 00 00 00 00).';

  static final RegExp _corpsValide = RegExp(r'^(?:01|05|07|25|27)\d{8}$');

  /// Retourne le numéro au format E.164 (`+225XXXXXXXXXX`) ou `null` si la
  /// saisie n'est pas un numéro ivoirien valide.
  ///
  /// Accepte les espaces, points, tirets et parenthèses, ainsi que les
  /// préfixes `+225`, `00225`, `225` ou l'absence de préfixe.
  static String? normaliser(String saisie) {
    var chiffres = saisie.replaceAll(RegExp(r'[^0-9+]'), '');

    if (chiffres.startsWith('+')) {
      if (!chiffres.startsWith('+225')) return null;
      chiffres = chiffres.substring(4);
    } else if (chiffres.startsWith('00225')) {
      chiffres = chiffres.substring(5);
    } else if (chiffres.length == 13 && chiffres.startsWith('225')) {
      chiffres = chiffres.substring(3);
    }

    if (!_corpsValide.hasMatch(chiffres)) return null;
    return '+225$chiffres';
  }
}
