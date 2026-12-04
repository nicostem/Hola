/// Langue de l'app (et de la voix, et des traductions) : français ou anglais.
class I18n {
  static String lang = 'fr';
  static bool get en => lang == 'en';
}

/// Texte selon la langue de l'app : t('Bonjour', 'Hello').
String t(String fr, String en) => I18n.en ? en : fr;
