import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';

class VocabCard {
  const VocabCard(this.front, this.fr, this.en);
  final String front, fr, en;
  String get back => t(fr, en);
  String get key => front;
}

const _german = [
  VocabCard('Guten Morgen', 'Bonjour (le matin)', 'Good morning'),
  VocabCard('Danke schön', 'Merci beaucoup', 'Thank you very much'),
  VocabCard('Gern geschehen', 'De rien', 'You’re welcome'),
  VocabCard('Entschuldigung', 'Excusez-moi', 'Excuse me'),
  VocabCard('Wie geht’s?', 'Comment ça va ?', 'How are you?'),
  VocabCard('Ich verstehe nicht', 'Je ne comprends pas', 'I don’t understand'),
  VocabCard('Können Sie das wiederholen?', 'Pouvez-vous répéter ?', 'Could you repeat that?'),
  VocabCard('Etwas langsamer, bitte', 'Un peu plus lentement, s’il vous plaît', 'A bit slower, please'),
  VocabCard('Wo ist der Bahnhof?', 'Où est la gare ?', 'Where is the train station?'),
  VocabCard('Die Rechnung, bitte', 'L’addition, s’il vous plaît', 'The bill, please'),
  VocabCard('Ich hätte gern …', 'Je voudrais …', 'I’d like …'),
  VocabCard('Wie viel kostet das?', 'Combien ça coûte ?', 'How much is it?'),
  VocabCard('heute', 'aujourd’hui', 'today'),
  VocabCard('morgen', 'demain', 'tomorrow'),
  VocabCard('gestern', 'hier', 'yesterday'),
  VocabCard('die Besprechung', 'la réunion', 'the meeting'),
  VocabCard('der Termin', 'le rendez-vous', 'the appointment'),
  VocabCard('die Abteilung', 'le service (dans l’entreprise)', 'the department'),
  VocabCard('der Kollege', 'le collègue', 'the colleague'),
  VocabCard('die Frist', 'le délai', 'the deadline'),
  VocabCard('der Vertrag', 'le contrat', 'the contract'),
  VocabCard('die Rechnung', 'la facture / l’addition', 'the invoice / the bill'),
  VocabCard('der Urlaub', 'les congés', 'the holiday'),
  VocabCard('krank', 'malade', 'sick'),
  VocabCard('pünktlich', 'à l’heure', 'on time'),
  VocabCard('Feierabend', 'la fin de la journée de travail', 'end of the working day'),
  VocabCard('Mahlzeit!', 'Bon appétit ! (au travail)', 'Enjoy your lunch! (at work)'),
  VocabCard('Schönes Wochenende!', 'Bon week-end !', 'Have a nice weekend!'),
  VocabCard('Bis bald', 'À bientôt', 'See you soon'),
  VocabCard('Einverstanden', 'D’accord', 'Agreed'),
  VocabCard('Genau', 'Exactement', 'Exactly'),
  VocabCard('Vielleicht', 'Peut-être', 'Maybe'),
  VocabCard('Gleichfalls', 'Pareillement', 'Likewise'),
  VocabCard('Keine Ahnung', 'Aucune idée', 'No idea'),
  VocabCard('Das stimmt', 'C’est vrai', 'That’s right'),
  VocabCard('Ich bin gleich zurück', 'Je reviens tout de suite', 'I’ll be right back'),
];

const _luxembourgish = [
  VocabCard('Moien', 'Bonjour / salut', 'Hello'),
  VocabCard('Gudde Moien', 'Bonjour (le matin)', 'Good morning'),
  VocabCard('Äddi', 'Au revoir', 'Goodbye'),
  VocabCard('Merci', 'Merci', 'Thank you'),
  VocabCard('Wann ech gelift', 'S’il vous plaît', 'Please'),
  VocabCard('Jo', 'Oui', 'Yes'),
  VocabCard('Neen', 'Non', 'No'),
  VocabCard('Entschëllegt', 'Excusez-moi', 'Excuse me'),
  VocabCard('Wéi geet et?', 'Comment ça va ?', 'How are you?'),
  VocabCard('Et geet gutt', 'Ça va bien', 'I’m fine'),
  VocabCard('Bis muer', 'À demain', 'See you tomorrow'),
  VocabCard('Bis geschwënn', 'À bientôt', 'See you soon'),
  VocabCard('Schéinen Owend', 'Bonne soirée', 'Have a nice evening'),
  VocabCard('Schéine Weekend', 'Bon week-end', 'Have a nice weekend'),
  VocabCard('Gudden Appetit', 'Bon appétit', 'Enjoy your meal'),
  VocabCard('Prost', 'Santé !', 'Cheers!'),
  VocabCard('Ech verstinn net', 'Je ne comprends pas', 'I don’t understand'),
  VocabCard('Schwätzt Dir Franséisch?', 'Vous parlez français ?', 'Do you speak French?'),
  VocabCard('Wéi heescht Dir?', 'Comment vous appelez-vous ?', 'What’s your name?'),
  VocabCard('Ech heeschen …', 'Je m’appelle …', 'My name is …'),
  VocabCard('Wat kascht dat?', 'Combien ça coûte ?', 'How much is it?'),
  VocabCard('Keng Ursaach', 'De rien', 'You’re welcome'),
  VocabCard('Eng Taass Kaffi', 'Une tasse de café', 'A cup of coffee'),
];

/// Vocabulaire : cartes à réviser (allemand, luxembourgeois, et tes propres traductions).
class VocabModule extends HaloModule {
  VocabModule({required this.myTranslations});

  /// Phrases déjà traduites par le mode Traduction (texte entendu, traduction).
  final List<(String, String)> Function() myTranslations;

  @override
  String get id => 'vocab';
  @override
  String get title => t('Vocabulaire', 'Vocabulary');
  @override
  String get subtitle => t('Des cartes à réviser pendant les temps morts', 'Flashcards for idle moments');
  @override
  String get tagline => t('Un mot de plus !', 'One more word!');
  @override
  PixelArt get icon => PxIcons.cards;
  @override
  int get tint => 0xFFDDF3E5;
  @override
  int get deep => 0xFF25603E;
  @override
  int get haloColor => HaloColor.green;
  @override
  String get status => t('${known()}/${cards.length} sus', '${known()}/${cards.length} known');
  @override
  String get gestures => t('Clic : voir la réponse, puis « je savais » · Double clic : à revoir · Appui long : passer',
      'Click: show answer, then “I knew it” · Double click: review again · Long press: skip');

  String deck = 'de'; // de, lb, mine, custom
  final List<VocabCard> custom = [];
  final Map<String, int> box = {}; // 0..4 (Leitner)
  VocabCard? current;
  bool revealed = false;
  final _rnd = math.Random();
  int streak = 0;

  List<VocabCard> get cards => switch (deck) {
        'lb' => _luxembourgish,
        'mine' => [for (final (h, tr) in myTranslations()) VocabCard(h, tr, tr)],
        'custom' => custom,
        _ => _german,
      };

  int known() => cards.where((c) => (box[c.key] ?? 0) >= 3).length;

  @override
  Future<void> init() async {
    final p = hub.prefs;
    deck = p.getString('vocabDeck') ?? 'de';
    try {
      (jsonDecode(p.getString('vocabBox') ?? '{}') as Map).forEach((k, v) => box[k as String] = v as int);
      for (final j in jsonDecode(p.getString('vocabCustom') ?? '[]') as List) {
        final m = j as Map;
        custom.add(VocabCard(m['f'] as String, m['b'] as String, m['b'] as String));
      }
    } catch (_) {}
  }

  Future<void> save() async {
    final p = hub.prefs;
    await p.setString('vocabDeck', deck);
    await p.setString('vocabBox', jsonEncode(box));
    await p.setString('vocabCustom', jsonEncode([for (final c in custom) {'f': c.front, 'b': c.fr}]));
  }

  /// Les cartes peu sues reviennent bien plus souvent.
  VocabCard? _pick() {
    final l = cards;
    if (l.isEmpty) return null;
    final weights = [for (final c in l) 1 << (4 - (box[c.key] ?? 0).clamp(0, 4))];
    var r = _rnd.nextInt(weights.reduce((a, b) => a + b));
    for (var i = 0; i < l.length; i++) {
      r -= weights[i];
      if (r < 0) {
        if (l[i] == current && l.length > 1) return _pick();
        return l[i];
      }
    }
    return l.last;
  }

  void next() {
    current = _pick();
    revealed = false;
    hub.refresh();
  }

  void answer(bool knew) {
    final c = current;
    if (c == null) return;
    final b = box[c.key] ?? 0;
    box[c.key] = knew ? math.min(4, b + 1) : 0;
    streak = knew ? streak + 1 : 0;
    unawaited(save());
    next();
  }

  @override
  Future<void> enter() async {
    if (current == null || !cards.contains(current)) next();
    await redraw();
  }

  @override
  Future<void> redraw() {
    final c = current;
    if (c == null) {
      return glasses.show([Block(t('Aucune carte ici', 'No cards here'), HaloColor.grey, 18)],
          arcs: haloRing(HaloColor.green), arts: [Art(PxIcons.cards, 96, 46, scale: 4)], top: 130, bottom: 180);
    }
    final b = box[c.key] ?? 0;
    return glasses.show(
      [
        Block(c.front, HaloColor.white, c.front.length > 22 ? 22 : 28, bold: true, maxLines: 3),
        if (revealed) Block(c.back, HaloColor.green, 18, maxLines: 3),
        Block(revealed ? t('clic : je savais · double : à revoir', 'click: knew it · double: review') : t('clic : réponse', 'click: answer'),
            HaloColor.grey, 12),
      ],
      arcs: [
        Arc(0, 358, HaloColor.darkgreen, r: 122, thickness: 2),
        if (b > 0) Arc(0, 90 * b - 2, HaloColor.green, r: 122, thickness: 4),
      ],
      labels: [if (streak >= 3) Label(t('$streak d’affilée !', '$streak in a row!'), 128, 30, HaloColor.yellow, 11, font: HaloFont.arcade)],
      top: 56,
      bottom: 224,
    );
  }

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        if (!revealed) {
          revealed = true;
        } else {
          answer(true);
          unawaited(glasses.sound(sndPickup, level: 0.4));
        }
      case inDouble:
        if (revealed) answer(false);
      case inLong:
        next();
      default:
        break;
    }
    hub.refresh();
    await redraw();
  }

  Future<void> _add(BuildContext context) async {
    final f = TextEditingController(), b = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('Nouvelle carte', 'New card'), style: Px.title(18)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: f, decoration: InputDecoration(hintText: t('Mot ou phrase (langue étrangère)', 'Word or phrase (foreign language)'))),
          TextField(controller: b, decoration: InputDecoration(hintText: t('Traduction', 'Translation'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok != true || f.text.trim().isEmpty) return;
    custom.add(VocabCard(f.text.trim(), b.text.trim(), b.text.trim()));
    deck = 'custom';
    await save();
    next();
  }

  @override
  Widget buildPanel(BuildContext context) {
    final l = cards;
    final c = current;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (id, label) in [
          ('de', t('Allemand', 'German')),
          ('lb', t('Luxembourgeois', 'Luxembourgish')),
          ('mine', t('Mes traductions', 'My translations')),
          ('custom', t('Mes cartes', 'My cards')),
        ])
          ChoiceChip(
            label: Text(label, style: Px.body(14, bold: true)),
            selected: deck == id,
            onSelected: (_) {
              deck = id;
              save();
              next();
              if (isActive) unawaited(redraw());
            },
          ),
      ]),
      const SizedBox(height: 12),
      if (c != null)
        PxCard(
          tint: Color(tint),
          onTap: () {
            onInput(inClick);
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.front, style: Px.title(22, color: Color(deep))),
            const SizedBox(height: 8),
            Text(revealed ? c.back : t('touche pour voir la réponse', 'tap to see the answer'), style: Px.body(16, bold: revealed, color: revealed ? Px.ink : Px.sub)),
            if (revealed) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: PxButton(t('Je savais', 'I knew it'), small: true, onPressed: () => onInput(inClick))),
                const SizedBox(width: 8),
                Expanded(child: PxButton(t('À revoir', 'Review'), small: true, filled: false, onPressed: () => onInput(inDouble))),
              ]),
            ],
          ]),
        )
      else
        PxCard(
            child: Text(
                deck == 'mine'
                    ? t('Les phrases traduites par le mode Traduction apparaîtront ici.', 'Sentences translated by Translate mode will show up here.')
                    : t('Aucune carte : ajoutes-en une.', 'No cards: add one.'),
                style: Px.body(14, color: Px.sub))),
      Row(children: [
        Expanded(child: SectionTitle(t('Progression', 'Progress'), trailing: '${known()}/${l.length}')),
        TextButton.icon(onPressed: () => _add(context), icon: const Icon(Icons.add_rounded), label: Text(t('Carte', 'VocabCard'))),
      ]),
      PxCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PxProgress(l.isEmpty ? 0 : known() / l.length, color: Color(deep)),
          const SizedBox(height: 8),
          Text(t('Une carte est « sue » après 3 bonnes réponses de suite. Les cartes ratées reviennent plus souvent.',
                  'A card is “known” after 3 right answers in a row. Missed cards come back more often.'),
              style: Px.body(12, color: Px.sub)),
        ]),
      ),
    ]);
  }
}
