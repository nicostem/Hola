import '../i18n.dart';
import '../render/screen.dart' show HaloColor;

/// Drapeau simplifié (bandes ou croix nordique), en couleurs de la palette Halo.
class FlagSpec {
  const FlagSpec.h(this.colors)
      : vertical = false,
        cross = null,
        crossBg = null;
  const FlagSpec.v(this.colors)
      : vertical = true,
        cross = null,
        crossBg = null;
  const FlagSpec.nordic(int bg, int c)
      : colors = const [],
        vertical = false,
        crossBg = bg,
        cross = c;
  final List<int> colors;
  final bool vertical;
  final int? crossBg, cross;
}

class Language {
  const Language(this.code, this.fr, this.en, this.native, this.flag);
  final String code, fr, en, native;
  final FlagSpec flag;
  String get name => t(fr, en);
}

/// Langues que la reconnaissance vocale (Parakeet) ET la traduction (ML Kit) savent faire.
const languages = <Language>[
  Language('de', 'Allemand', 'German', 'Deutsch', FlagSpec.h([HaloColor.grey, HaloColor.red, HaloColor.yellow])),
  Language('en', 'Anglais', 'English', 'English', FlagSpec.nordic(HaloColor.seablue, HaloColor.red)),
  Language('fr', 'Français', 'French', 'Français', FlagSpec.v([HaloColor.seablue, HaloColor.white, HaloColor.red])),
  Language('es', 'Espagnol', 'Spanish', 'Español', FlagSpec.h([HaloColor.red, HaloColor.yellow, HaloColor.red])),
  Language('it', 'Italien', 'Italian', 'Italiano', FlagSpec.v([HaloColor.green, HaloColor.white, HaloColor.red])),
  Language('pt', 'Portugais', 'Portuguese', 'Português', FlagSpec.v([HaloColor.darkgreen, HaloColor.red, HaloColor.red])),
  Language('nl', 'Néerlandais', 'Dutch', 'Nederlands', FlagSpec.h([HaloColor.red, HaloColor.white, HaloColor.seablue])),
  Language('pl', 'Polonais', 'Polish', 'Polski', FlagSpec.h([HaloColor.white, HaloColor.red])),
  Language('ru', 'Russe', 'Russian', 'Русский', FlagSpec.h([HaloColor.white, HaloColor.seablue, HaloColor.red])),
  Language('uk', 'Ukrainien', 'Ukrainian', 'Українська', FlagSpec.h([HaloColor.seablue, HaloColor.yellow])),
  Language('sv', 'Suédois', 'Swedish', 'Svenska', FlagSpec.nordic(HaloColor.seablue, HaloColor.yellow)),
  Language('da', 'Danois', 'Danish', 'Dansk', FlagSpec.nordic(HaloColor.red, HaloColor.white)),
  Language('fi', 'Finnois', 'Finnish', 'Suomi', FlagSpec.nordic(HaloColor.white, HaloColor.seablue)),
  Language('cs', 'Tchèque', 'Czech', 'Čeština', FlagSpec.h([HaloColor.white, HaloColor.red])),
  Language('el', 'Grec', 'Greek', 'Ελληνικά',
      FlagSpec.h([HaloColor.seablue, HaloColor.white, HaloColor.seablue, HaloColor.white, HaloColor.seablue])),
  Language('hu', 'Hongrois', 'Hungarian', 'Magyar', FlagSpec.h([HaloColor.red, HaloColor.white, HaloColor.green])),
  Language('ro', 'Roumain', 'Romanian', 'Română', FlagSpec.v([HaloColor.seablue, HaloColor.yellow, HaloColor.red])),
  Language('bg', 'Bulgare', 'Bulgarian', 'Български', FlagSpec.h([HaloColor.white, HaloColor.green, HaloColor.red])),
  Language('hr', 'Croate', 'Croatian', 'Hrvatski', FlagSpec.h([HaloColor.red, HaloColor.white, HaloColor.seablue])),
  Language('sk', 'Slovaque', 'Slovak', 'Slovenčina', FlagSpec.h([HaloColor.white, HaloColor.seablue, HaloColor.red])),
  Language('sl', 'Slovène', 'Slovenian', 'Slovenščina', FlagSpec.h([HaloColor.white, HaloColor.seablue, HaloColor.red])),
  Language('lt', 'Lituanien', 'Lithuanian', 'Lietuvių', FlagSpec.h([HaloColor.yellow, HaloColor.green, HaloColor.red])),
  Language('lv', 'Letton', 'Latvian', 'Latviešu', FlagSpec.h([HaloColor.brown, HaloColor.white, HaloColor.brown])),
  Language('et', 'Estonien', 'Estonian', 'Eesti', FlagSpec.h([HaloColor.seablue, HaloColor.grey, HaloColor.white])),
];

/// Luxembourgeois : reconnu comme de l'allemand, avec son propre drapeau.
const luxembourgish =
    Language('lb', 'Luxembourgeois', 'Luxembourgish', 'Lëtzebuergesch', FlagSpec.h([HaloColor.red, HaloColor.white, HaloColor.skyblue]));

Language languageOf(String code) {
  if (code == 'lb') return luxembourgish;
  return languages.firstWhere((l) => l.code == code, orElse: () => languages.first);
}

/// Nom anglais de la langue (pour les consignes données à Gemini Nano).
String englishName(String code) => languageOf(code).en;
