import '../i18n.dart';
import '../render/screen.dart' show HaloColor;

/// Un niveau de l'échelle du Bullshit-o-mètre.
class Grade {
  const Grade(this.max, this.fr, this.en, this.haloColor, this.argb);
  final int max; // score maximum (inclus) de ce niveau
  final String fr, en;
  String get label => I18n.en ? en : fr;
  final int haloColor; // couleur dans les lunettes
  final int argb; // couleur sur le téléphone
}

/// 0 = vrai et solide, 100 = complètement faux.
const levels = [
  Grade(15, 'Béton', 'Rock solid', HaloColor.green, 0xFF2BD97C),
  Grade(35, 'Ça tient', 'Holds up', HaloColor.lightgreen, 0xFFB6F25C),
  Grade(55, 'À nuancer', 'It’s complicated', HaloColor.yellow, 0xFFFFD23F),
  Grade(75, 'Ça sent le flan', 'Smells fishy', HaloColor.orange, 0xFFFF9F3F),
  Grade(90, 'Pipeau', 'Baloney', HaloColor.red, 0xFFFF5A3D),
  Grade(100, 'Bullshit cosmique', 'Cosmic bullshit', HaloColor.pink, 0xFFFF3D8B),
];

int levelIndex(int score) {
  for (var i = 0; i < levels.length; i++) {
    if (score <= levels[i].max) return i;
  }
  return levels.length - 1;
}

Grade levelOf(int score) => levels[levelIndex(score)];

class Verdict {
  Verdict({
    required this.said,
    required this.score,
    required this.claim,
    required this.short,
    required this.why,
    required this.source,
  });

  final String said; // phrase entendue
  final int score; // 0..100
  final String claim; // affirmation reformulée
  final String short; // résumé pour l'écran des lunettes
  final String why; // explication
  final String source; // « Idée reçue connue » ou « Gemini Nano »
  final DateTime time = DateTime.now();

  Grade get level => levelOf(score);
  bool get unsure => why.toLowerCase().startsWith('pas sûr');

  /// Phrase dite à voix haute dans les lunettes.
  String get spoken => '${level.label}. $short. $why';
}

/// Lit la réponse de Gemini Nano, en restant tolérant sur la forme :
/// ligne 1 = note (ou X), ligne 2 = verdict court, ligne 3 = explication.
/// L'ancien format « SCORE|CLAIM|SHORT|WHY » est aussi accepté.
Verdict? parseVerdict(String raw, String said) {
  final lines = raw
      .split('\n')
      .map((l) => l.trim().replaceAll(RegExp(r'^[`*#>\-\s]+|[`*\s]+$'), ''))
      .map((l) => l.replaceFirst(RegExp(r'^(line|ligne)\s*\d\s*:\s*', caseSensitive: false), ''))
      .where((l) => l.isNotEmpty && !RegExp(r'^answer\s*:?$', caseSensitive: false).hasMatch(l))
      .toList();
  if (lines.isEmpty) return null;

  // ancien format sur une ligne
  if (lines.first.contains('|')) {
    final parts = lines.first.split('|').map(_unlabel).toList();
    final m = RegExp(r'\d{1,3}').firstMatch(parts.first);
    if (m != null) {
      final score = int.parse(m.group(0)!).clamp(0, 100);
      return Verdict(
        said: said,
        score: score,
        claim: parts.length > 1 && parts[1].isNotEmpty ? parts[1] : said,
        short: parts.length > 2 && parts[2].isNotEmpty ? parts[2] : levelOf(score).label,
        why: parts.length > 3 ? parts.sublist(3).join(' ') : '',
        source: 'Gemini Nano',
      );
    }
  }

  // la note : premier nombre de 0 à 100 dans les deux premières lignes
  int? score;
  var at = -1;
  for (var k = 0; k < lines.length && k < 2; k++) {
    final m = RegExp(r'\b(\d{1,3})\b').firstMatch(lines[k]);
    if (m != null && int.parse(m.group(1)!) <= 100) {
      score = int.parse(m.group(1)!);
      at = k;
      break;
    }
  }
  // « X », « NONE »… ou réponse illisible : rien à noter (le journal montre la réponse brute)
  if (score == null) return null;
  final rest = lines.sublist(at + 1).map(_unlabel).where((l) => l.isNotEmpty).toList();
  // si la note est suivie de texte sur la même ligne (« 85 - Faux… »), on le garde
  final sameLine = _unlabel(lines[at].replaceFirst(RegExp(r'^\D*\d{1,3}\s*(/\s*100)?\s*[-:.,]?\s*'), ''));
  if (sameLine.isNotEmpty) rest.insert(0, sameLine);
  return Verdict(
    said: said,
    score: score,
    claim: said,
    short: rest.isNotEmpty ? _shorten(rest.first, 10) : levelOf(score).label,
    why: rest.length > 1 ? rest.sublist(1).join(' ') : '',
    source: 'Gemini Nano',
  );
}

String _shorten(String s, int words) {
  final w = s.split(RegExp(r'\s+'));
  return w.length <= words ? s : '${w.take(words).join(' ')}…';
}

/// Retire un éventuel « CLAIM: », « SHORT: »… recopié par le modèle.
String _unlabel(String s) => s
    .replaceFirst(RegExp(r'^(score|claim|short|why|affirmation|résumé|pourquoi)\s*:\s*', caseSensitive: false), '')
    .replaceAll(RegExp(r'^["«“\s]+|["»”\s]+$'), '')
    .trim();

/// Lit une réponse « étiquette » (TRUE, MOSTLY_TRUE, DEBATABLE, MOSTLY_FALSE,
/// FALSE, NOT_A_FACT) puis une courte explication. Renvoie null si la phrase
/// n'est pas un fait, et aussi si aucune étiquette n'est trouvée (on essaie
/// alors l'ancien format).
Verdict? parseLabelVerdict(String raw, String said) {
  final lines = raw
      .split('\n')
      .map((l) => l.trim().replaceAll(RegExp(r'^[`*#>\-\s]+|[`*\s]+$'), ''))
      .where((l) => l.isNotEmpty && !RegExp(r'^answer\s*:?$', caseSensitive: false).hasMatch(l))
      .toList();
  if (lines.isEmpty) return null;
  // l'étiquette, dans les deux premières lignes (la plus spécifique d'abord)
  const labels = <(String, int, String)>[
    ('NOT_A_FACT', -1, ''),
    ('NOT A FACT', -1, ''),
    ('MOSTLY_TRUE', 25, 'Plutôt vrai|Mostly true'),
    ('MOSTLY TRUE', 25, 'Plutôt vrai|Mostly true'),
    ('MOSTLY_FALSE', 75, 'Plutôt faux|Mostly false'),
    ('MOSTLY FALSE', 75, 'Plutôt faux|Mostly false'),
    ('DEBATABLE', 50, 'Discutable|Debatable'),
    ('FALSE', 88, 'Faux|False'),
    ('TRUE', 6, 'Vrai|True'),
  ];
  for (var k = 0; k < lines.length && k < 2; k++) {
    final up = lines[k].toUpperCase();
    for (final (label, score, fr) in labels) {
      if (!RegExp('\\b$label\\b').hasMatch(up)) continue;
      if (score < 0) return null; // pas un fait
      var why = lines.sublist(k + 1).map(_unlabel).where((l) => l.isNotEmpty).join(' ');
      if (why.isEmpty) {
        why = _unlabel(lines[k].replaceFirst(RegExp(label, caseSensitive: false), '').replaceFirst(RegExp(r'^[\s:.,\-–]+'), ''));
      }
      final short = fr.split('|')[I18n.en ? 1 : 0];
      return Verdict(said: said, score: score, claim: said, short: short, why: _shorten(why, 16), source: 'Gemini Nano');
    }
  }
  return null;
}
