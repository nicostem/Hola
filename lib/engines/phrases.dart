/// Réponses simples en allemand, choisies selon le type de phrase entendue.
/// (Même logique que la version PC : la dernière phrase entendue est prioritaire.)
class Suggestion {
  const Suggestion(this.de, this.fr);
  final String de;
  final String fr;
}

class _Rule {
  const _Rule(this.pattern, this.answers);
  final String pattern;
  final List<Suggestion> answers;
}

const _rules = <_Rule>[
  _Rule(r"wie geht('s| es)", [
    Suggestion('Gut, danke! Und Ihnen?', 'Bien, merci ! Et vous ?'),
    Suggestion('Sehr gut, danke.', 'Très bien, merci.'),
    Suggestion('Es geht so.', 'Comme ci, comme ça.'),
  ]),
  _Rule(r'\b(hallo|guten (morgen|tag|abend)|servus|moin|grüezi)\b|grüß', [
    Suggestion('Guten Tag!', 'Bonjour !'),
    Suggestion("Hallo, wie geht's?", 'Salut, ça va ?'),
    Suggestion('Freut mich!', 'Enchanté !'),
  ]),
  _Rule(r'\b(danke|dankeschön|vielen dank)\b', [
    Suggestion('Bitte schön!', 'Je vous en prie !'),
    Suggestion('Gern geschehen.', 'Avec plaisir.'),
    Suggestion('Kein Problem.', 'Pas de problème.'),
  ]),
  _Rule(r'\b(tschüss|auf wiedersehen|bis bald|bis später|ciao|schönen tag)\b', [
    Suggestion('Auf Wiedersehen!', 'Au revoir !'),
    Suggestion('Tschüss, bis bald!', 'Salut, à bientôt !'),
    Suggestion('Ihnen auch!', 'Vous aussi !'),
  ]),
  _Rule(r'\b(entschuldigung|sorry|tut mir leid|verzeihung)\b', [
    Suggestion('Kein Problem.', 'Pas de problème.'),
    Suggestion('Alles gut.', 'Tout va bien.'),
    Suggestion('Schon gut, danke.', "Ce n'est rien, merci."),
  ]),
  _Rule(r'\bbar oder\b|\bmit karte\b|\bkarte oder bar\b', [
    Suggestion('Mit Karte, bitte.', "Par carte, s'il vous plaît."),
    Suggestion('Bar, bitte.', "En espèces, s'il vous plaît."),
    Suggestion('Geht auch kontaktlos?', "Sans contact, c'est possible ?"),
  ]),
  _Rule(r'\b(das macht|zusammen|euro|franken)\b', [
    Suggestion('Hier, bitte.', 'Voilà.'),
    Suggestion('Kann ich mit Karte zahlen?', 'Je peux payer par carte ?'),
    Suggestion('Stimmt so.', 'Gardez la monnaie.'),
  ]),
  _Rule(r'\b(wie viel|wieviel|was kostet|kostet)\b', [
    Suggestion('Wie viel kostet das?', 'Combien ça coûte ?'),
    Suggestion('Das ist zu teuer.', "C'est trop cher."),
    Suggestion('Ich nehme es.', 'Je le prends.'),
  ]),
  _Rule(r'\b(möchten sie|wollen sie|hätten sie gern|darf es)\b', [
    Suggestion('Ja, gerne.', 'Oui, volontiers.'),
    Suggestion('Nein, danke.', 'Non, merci.'),
    Suggestion('Was empfehlen Sie?', 'Que recommandez-vous ?'),
  ]),
  _Rule(r'^(wo|wann|was|wer|wie|warum|wieso|welche[rsnm]?|woher|wohin)\b', [
    Suggestion('Ich weiß es nicht.', 'Je ne sais pas.'),
    Suggestion('Einen Moment, bitte.', "Un instant, s'il vous plaît."),
    Suggestion('Können Sie das wiederholen?', 'Pouvez-vous répéter ?'),
  ]),
  _Rule(r'\?\s*$', [
    Suggestion('Ja.', 'Oui.'),
    Suggestion('Nein.', 'Non.'),
    Suggestion('Ich bin nicht sicher.', 'Je ne suis pas sûr.'),
  ]),
];

const _defaults = [
  Suggestion('Können Sie das wiederholen?', 'Pouvez-vous répéter ?'),
  Suggestion('Bitte langsamer.', "Plus lentement, s'il vous plaît."),
  Suggestion('Ich spreche wenig Deutsch.', 'Je parle peu allemand.'),
];

const _extra = [
  Suggestion('Ich verstehe.', 'Je comprends.'),
  Suggestion('Sprechen Sie Französisch?', 'Parlez-vous français ?'),
  Suggestion('Sprechen Sie Englisch?', 'Parlez-vous anglais ?'),
  Suggestion('Einen Moment, bitte.', "Un instant, s'il vous plaît."),
  Suggestion('Ja, genau.', 'Oui, exactement.'),
  Suggestion('Vielen Dank!', 'Merci beaucoup !'),
];

/// [contextualOnly] : ne renvoie que des réponses liées à ce qui a été entendu
/// (aucune réponse « passe-partout » si la phrase ne correspond à aucun cas connu).
List<Suggestion> suggestReplies(String heard, {List<String> avoid = const [], bool contextualOnly = false}) {
  final sentences = heard
      .trim()
      .toLowerCase()
      .split(RegExp(r'(?<=[.!?])\s+'))
      .where((s) => s.isNotEmpty)
      .toList();
  final pool = <Suggestion>[];
  for (final sentence in sentences.reversed) {
    for (final rule in _rules) {
      if (RegExp(rule.pattern, unicode: true).hasMatch(sentence)) {
        pool.addAll(rule.answers);
      }
    }
  }
  if (!contextualOnly) {
    pool
      ..addAll(_defaults)
      ..addAll(_extra);
  }
  final seen = avoid.toSet();
  final out = <Suggestion>[];
  for (final s in pool) {
    if (seen.add(s.de)) out.add(s);
    if (out.length == 3) break;
  }
  return out;
}
