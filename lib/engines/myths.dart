import '../i18n.dart';
import 'verdict.dart';

/// Idées reçues connues, reconnues sans IA (instantané, toujours la même
/// réponse). Chaque entrée : des groupes de mots-clés ; la phrase doit
/// contenir au moins un mot de CHAQUE groupe (texte sans accents, minuscules).
class Myth {
  const Myth(this.keys, this.score, this.claim, this.short, this.why);
  final List<List<String>> keys;
  final int score;
  final String claim, short, why;
}

const myths = <Myth>[
  Myth([['cerveau'], ['10 pourcent', 'dix pourcent', '10pourcent']], 95, "On n'utilise que 10 % de notre cerveau",
      'Faux : on utilise tout le cerveau', "Toutes les zones servent, pas toutes en même temps."),
  Myth([['muraille'], ['espace', 'lune', 'orbite', 'satellite']], 85, "La Grande Muraille se voit depuis l'espace",
      "Invisible à l'œil nu depuis la Lune", "Elle est très longue mais trop étroite : même en orbite basse, on ne la distingue quasiment pas."),
  Myth([['poisson rouge', 'poissons rouges'], ['seconde', 'memoire']], 90, 'Les poissons rouges ont 3 secondes de mémoire',
      'Faux : ils retiennent des mois', 'Des expériences montrent qu’ils apprennent et se souviennent pendant des mois.'),
  Myth([['cafe'], ['deshydrat']], 70, 'Le café déshydrate', "Léger effet diurétique, c'est tout",
      'Chez un buveur habituel, un café hydrate presque autant que de l’eau.'),
  Myth([['foudre', 'eclair'], ['deux fois', '2 fois', 'meme endroit']], 95, 'La foudre ne tombe jamais deux fois au même endroit',
      'Faux : elle adore les mêmes endroits', 'Les points hauts, comme l’Empire State Building, sont frappés des dizaines de fois par an.'),
  Myth([['chauve souris', 'chauves souris'], ['aveugle']], 90, 'Les chauves-souris sont aveugles', 'Faux : elles voient',
      'Elles voient, et beaucoup chassent en plus par écholocation.'),
  Myth([['sucre'], ['hyperacti', 'excite', 'surexcit']], 80, 'Le sucre rend les enfants hyperactifs',
      'Pas d’effet dans les études', 'Les études en double aveugle ne trouvent pas d’effet : c’est surtout le contexte (fête, attentes des parents).'),
  Myth([['napoleon'], ['petit', 'taille', 'nain']], 80, 'Napoléon était petit', 'Taille normale pour l’époque',
      'Environ 1,68 m. La légende vient de la différence entre pouces français et anglais et de la propagande anglaise.'),
  Myth([['viking'], ['corne']], 90, 'Les Vikings portaient des casques à cornes', 'Faux : invention du XIXe siècle',
      'Aucun casque à cornes viking retrouvé ; l’image vient des costumes d’opéra des années 1870.'),
  Myth([['taureau'], ['rouge']], 85, 'Le rouge énerve les taureaux', 'C’est le mouvement, pas la couleur',
      'Les taureaux voient mal le rouge : c’est l’agitation de la cape qui les fait charger.'),
  Myth([['craquer', 'craque'], ['doigt'], ['arthrose', 'arthrite', 'articulation']], 80,
      'Craquer ses doigts donne de l’arthrose', 'Aucun lien démontré', 'Le bruit vient de bulles de gaz dans l’articulation ; les études ne trouvent pas plus d’arthrose.'),
  Myth([['chaleur', 'froid'], ['par la tete']], 80, 'On perd la plupart de sa chaleur par la tête',
      'Pas plus qu’ailleurs', 'La tête ne perd pas plus de chaleur que n’importe quelle autre partie découverte du corps.'),
  Myth([['autruche'], ['sable']], 90, 'Les autruches mettent la tête dans le sable', 'Faux : elles retournent leurs œufs',
      'Vu de loin, quand elles baissent la tête vers le nid, on a l’impression qu’elle est enfouie.'),
  Myth([['chewing gum', 'chewing-gum', 'chwingum'], ['ans', 'annee', 'estomac', 'ventre']], 90,
      'Un chewing-gum avalé reste 7 ans dans l’estomac', 'Faux : éliminé en quelques jours', 'Il n’est pas digéré, mais il passe dans le tube digestif comme le reste.'),
  Myth([['einstein'], ['math', 'mauvais eleve', 'nul']], 95, 'Einstein était mauvais en maths', 'Faux : excellent en maths',
      'Il maîtrisait le calcul différentiel avant 15 ans.'),
  Myth([['cheveux', 'ongles', 'barbe'], ['mort', 'deces', 'apres la mort']], 85, 'Les cheveux et les ongles poussent après la mort',
      'Illusion : la peau se rétracte', 'En se déshydratant, la peau se rétracte et fait paraître ongles et poils plus longs.'),
  Myth([['2 litres', 'deux litres', '1 litre 5', '1,5 litre'], ['eau', 'boire']], 50, 'Il faut boire 2 litres d’eau par jour',
      'Ordre de grandeur, pas une règle', 'Les recommandations incluent l’eau des aliments, et les besoins varient selon la personne, la chaleur et l’effort.'),
  Myth([['5 sens', 'cinq sens']], 50, 'L’humain a cinq sens', 'On en compte bien plus',
      'En plus des cinq classiques : équilibre, position du corps, température, douleur…'),
  Myth([['langue'], ['sucre', 'sale', 'amer', 'acide'], ['zone', 'bout', 'cote', 'carte']], 90,
      'La langue a une zone pour chaque goût', 'Faux : toute la langue sent tout', 'La « carte de la langue » vient d’une mauvaise traduction d’une étude de 1901.'),
  Myth([['araignee'], ['dormant', 'sommeil', 'dort', 'avale']], 95, 'On avale des araignées en dormant',
      'Faux : aucune donnée', 'Une araignée évite un humain qui respire et vibre ; le chiffre de « 8 par an » est inventé.'),
  Myth([['luxembourg'], ['pib', 'riche', 'richesse']], 20, 'Le Luxembourg a le PIB par habitant le plus élevé du monde',
      'Vrai, avec un bémol', 'Il est en tête des classements, mais le chiffre est gonflé par les frontaliers qui produisent sans y habiter.'),
  Myth([['sang'], ['bleu']], 95, 'Le sang est bleu dans les veines', 'Faux : il est toujours rouge',
      'Les veines paraissent bleues à cause de la façon dont la peau filtre la lumière.'),
  Myth([['homme', 'humain', 'on'], ['descend du singe', 'descendons du singe', 'descend des singes']], 45,
      'L’homme descend du singe', 'Ancêtre commun, pas descendant', 'On partage un ancêtre commun avec les grands singes actuels ; on ne descend pas d’eux.'),
  Myth([['vaccin'], ['autisme', 'autiste']], 98, 'Les vaccins causent l’autisme', 'Faux, étude d’origine frauduleuse',
      'L’étude de Wakefield a été retirée pour fraude ; de très grandes études n’ont trouvé aucun lien.'),
  Myth([['terre'], ['plate']], 100, 'La Terre est plate', 'Faux, et depuis longtemps',
      'Sa forme ronde est connue depuis l’Antiquité et photographiée depuis l’espace.'),
  Myth([['carotte'], ['vue', 'yeux', 'voir dans le noir', 'voir la nuit', 'voir mieux', 'mieux voir']], 75, 'Les carottes améliorent la vue', 'Seulement en cas de carence',
      'La vitamine A aide si on en manque. Le mythe a été lancé par la propagande britannique pendant la guerre.'),
  Myth([['baigner', 'baignade', 'nager'], ['manger', 'repas', 'digestion', 'heures']], 65,
      'Il faut attendre 2 h après manger pour se baigner', 'Pas de risque prouvé', 'Aucune étude ne montre de danger ; l’hydrocution vient surtout d’un choc thermique.'),
  Myth([['marie antoinette'], ['brioche', 'gateau']], 85, 'Marie-Antoinette a dit « qu’ils mangent de la brioche »',
      'Aucune preuve', 'Rousseau cite déjà la phrase quand elle n’est qu’une enfant en Autriche.'),
  Myth([['dromadaire', 'chameau'], ['bosse'], ['eau']], 90, 'Le dromadaire stocke l’eau dans sa bosse',
      'Faux : c’est de la graisse', 'La bosse est une réserve de graisse ; l’eau est dans le sang et les tissus.'),
  Myth([['tour eiffel'], ['grandit', 'ete', 'chaleur', 'dilat']], 15, 'La tour Eiffel grandit l’été', 'Vrai : dilatation du métal',
      'Avec la chaleur, le fer se dilate : elle peut prendre une dizaine de centimètres.'),
  Myth([['alcool'], ['rechauffe', 'donne chaud', 'tient chaud', 'contre le froid']], 85, 'L’alcool réchauffe', 'Sensation trompeuse',
      'Il dilate les vaisseaux de la peau : on a chaud, mais le corps perd plus de chaleur.'),
  Myth([['raser', 'rasage', 'rase'], ['repousse', 'plus epais', 'plus fort', 'plus dru']], 90,
      'Se raser fait repousser les poils plus épais', 'Faux', 'Le poil coupé a juste un bout plus net ; ni le nombre ni l’épaisseur ne changent.'),
  Myth([['chat'], ['retombe', 'toujours sur ses pattes', 'toujours sur leurs pattes']], 45, 'Les chats retombent toujours sur leurs pattes', 'Souvent, pas toujours',
      'Ils ont un vrai réflexe de redressement, mais ils peuvent quand même se blesser gravement.'),
  Myth([['sahara'], ['plus grand desert']], 50, 'Le Sahara est le plus grand désert du monde', 'Le plus grand désert chaud',
      'Le plus grand désert du monde, c’est l’Antarctique.'),
  Myth([['pere noel', 'saint nicolas'], ['coca']], 75, 'Coca-Cola a inventé le Père Noël en rouge',
      'Il était rouge avant', 'Il portait déjà souvent du rouge bien avant les publicités Coca-Cola des années 1930, qui ont surtout fixé son image.'),
  Myth([['dinosaure'], ['meme epoque', 'meme temps', 'vivaient avec', 'cotoye', 'cohabite', 'chassaient']], 98, 'Les humains ont vécu avec les dinosaures',
      'Faux : 66 millions d’années d’écart', 'Les grands dinosaures ont disparu bien avant l’apparition des humains.'),
  Myth([['eternue', 'eternuement'], ['coeur']], 95, 'Le cœur s’arrête quand on éternue', 'Faux',
      'Le rythme peut changer un instant, mais le cœur ne s’arrête pas.'),
  Myth([['bacterie'], ['10 fois', 'dix fois', 'plus de bacteries que']], 65, 'On a dix fois plus de bactéries que de cellules',
      'Estimation dépassée', 'Le calcul récent donne à peu près autant de bactéries que de cellules humaines.'),
  Myth([['colomb'], ['ronde', 'plate']], 85, 'Christophe Colomb a prouvé que la Terre était ronde',
      'Faux : on le savait déjà', 'Les savants le savaient depuis l’Antiquité ; on discutait plutôt de sa taille.'),
  Myth([['antibiotique'], ['grippe', 'rhume', 'virus', 'covid']], 95, 'Les antibiotiques soignent la grippe ou le rhume',
      'Faux : inutiles contre les virus', 'Les antibiotiques agissent sur les bactéries, pas sur les virus.'),
  Myth([['micro onde', 'micro-onde', 'microonde'], ['radioacti', 'cancer', 'irradi']], 98,
      'Le micro-ondes rend les aliments radioactifs', 'Faux', 'Les micro-ondes chauffent l’eau des aliments ; elles ne les rendent pas radioactifs.'),
  Myth([['5g'], ['covid', 'virus', 'corona']], 100, 'La 5G propage le Covid', 'Faux', 'Un virus ne se transmet pas par les ondes radio.'),
  Myth([['face cachee'], ['lune'], ['sombre', 'noir', 'nuit', 'jamais eclair']], 80, 'La face cachée de la Lune est toujours dans le noir',
      'Faux : elle est éclairée aussi', 'On ne la voit jamais depuis la Terre, mais elle reçoit le Soleil comme l’autre face.'),
  Myth([['everest'], ['plus haute', 'plus haut', 'plus grande']], 20, 'L’Everest est la plus haute montagne du monde',
      'Vrai en altitude', 'C’est le plus haut sommet au-dessus du niveau de la mer ; de la base au sommet, le Mauna Kea est plus grand.'),
];

String normalize(String s) {
  var t = s.toLowerCase();
  const from = 'àâäáãçéèêëíìîïñóòôöõúùûüÿœæ';
  const to = 'aaaaaceeeeiiiinooooouuuuyoa';
  final b = StringBuffer();
  for (final r in t.runes) {
    final c = String.fromCharCode(r);
    final i = from.indexOf(c);
    if (c == 'œ') {
      b.write('oe');
    } else if (c == 'æ') {
      b.write('ae');
    } else {
      b.write(i >= 0 ? to[i] : c);
    }
  }
  t = b.toString()
      .replaceAll('%', ' pourcent ')
      .replaceAll('pour cent', 'pourcent')
      .replaceAll(RegExp(r"[^a-z0-9,]+"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ');
  return ' ${t.trim()} ';
}

/// Cherche une idée reçue connue dans la phrase entendue.
Verdict? matchMyth(String said) {
  final norm = normalize(said);
  for (final m in myths) {
    // chaque mot-clé doit commencer un mot (« chat » ne trouve pas « achat »)
    final ok = m.keys.every((group) => group.any((k) => norm.contains(' ${normalize(k).trim()}')));
    if (ok) {
      return Verdict(said: said, score: m.score, claim: m.claim, short: m.short, why: m.why, source: t('Idée reçue connue', 'Known myth'));
    }
  }
  return null;
}
