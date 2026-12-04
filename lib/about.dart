/// À propos : le développeur et le lien « payez-moi un café ».
/// Modifier ces trois lignes suffit (rien d'autre à toucher).
class About {
  /// Nom affiché comme développeur.
  static const developer = 'nicostem';

  /// Page du développeur (ou du projet).
  static const developerUrl = 'https://github.com/nicostem';

  /// Lien de don (Ko-fi, PayPal.me, Buy Me a Coffee…). Vide = bouton masqué.
  static const coffeeUrl = 'https://paypal.me/nicolasstemart';

  static const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');
}
