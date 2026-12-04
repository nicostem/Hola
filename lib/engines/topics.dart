import '../i18n.dart';
import '../render/screen.dart' show HaloColor;

/// Catégorie de sujets : nom, couleur dans les lunettes, couleurs du téléphone.
class TopicCat {
  const TopicCat(this.id, this.fr, this.en, this.emoji, this.halo, this.tint, this.deep);
  final String id, fr, en, emoji;
  final int halo, tint, deep;
  String get name => t(fr, en);
}

const topicCats = [
  TopicCat('animals', 'Animaux', 'Animals', '🦦', HaloColor.green, 0xFFDDF3E5, 0xFF25603E),
  TopicCat('science', 'Science', 'Science', '🧪', HaloColor.skyblue, 0xFFE2F0FF, 0xFF2A5384),
  TopicCat('space', 'Espace', 'Space', '🪐', HaloColor.cloudblue, 0xFFEAE6F7, 0xFF4B4470),
  TopicCat('history', 'Histoire', 'History', '🏺', HaloColor.orange, 0xFFFFE9D6, 0xFF8A4A12),
  TopicCat('body', 'Corps humain', 'Human body', '🧠', HaloColor.pink, 0xFFFFE0EC, 0xFF8A2E55),
  TopicCat('food', 'Bouffe', 'Food', '🍓', HaloColor.yellow, 0xFFFFF1CF, 0xFF7A5A00),
  TopicCat('words', 'Mots', 'Words', '💬', HaloColor.lightgreen, 0xFFE6F5D8, 0xFF3F6420),
  TopicCat('whatif', 'Et si… ?', 'What if…?', '🎲', HaloColor.white, 0xFFEDEAE4, 0xFF3A3842),
];

TopicCat topicCat(String id) => topicCats.firstWhere((c) => c.id == id, orElse: () => topicCats.last);

/// Un sujet : une accroche (question), une anecdote vraie (vide pour « Et si »)
/// et une relance pour faire parler les autres.
class Topic {
  const Topic(this.cat, this.hookFr, this.hookEn, this.factFr, this.factEn, this.nextFr, this.nextEn, {this.ai = false});
  final String cat, hookFr, hookEn, factFr, factEn, nextFr, nextEn;
  final bool ai; // inventé par Gemini Nano (à vérifier)

  String get hook => t(hookFr, hookEn);
  String get fact => t(factFr, factEn);
  String get next => t(nextFr, nextEn);
  TopicCat get category => topicCat(cat);
}

const topics = [
  // ---------------------------------------------------------------- animaux
  Topic('animals', 'Tu savais que les loutres se tiennent la main ?', 'Did you know otters hold hands?',
      'Les loutres de mer se tiennent par la patte en dormant pour ne pas dériver.', 'Sea otters hold paws while sleeping so they don’t drift apart.',
      'Quel animal aimerais-tu être pour une journée ?', 'Which animal would you be for a day?'),
  Topic('animals', 'Combien de cœurs a une pieuvre ?', 'How many hearts does an octopus have?',
      'Trois ! Et son sang est bleu, grâce au cuivre.', 'Three! And its blood is blue, thanks to copper.',
      'Si tu avais un super-pouvoir animal, ce serait lequel ?', 'If you had one animal superpower, which one?'),
  Topic('animals', 'Quel animal fait des crottes en forme de cube ?', 'Which animal poops cubes?',
      'Le wombat, un marsupial australien. Ça évite qu’elles roulent.', 'The wombat, an Australian marsupial. They don’t roll away.',
      'Quel est l’animal le plus bizarre que tu aies vu en vrai ?', 'What’s the weirdest animal you’ve seen in real life?'),
  Topic('animals', 'Un corbeau peut-il te garder rancune ?', 'Can a crow hold a grudge against you?',
      'Oui : les corbeaux reconnaissent les visages humains et s’en souviennent des années.', 'Yes: crows recognise human faces and remember them for years.',
      'Ton animal a déjà été plus malin que toi ?', 'Has a pet ever outsmarted you?'),
  Topic('animals', 'Pourquoi les flamants sont-ils roses ?', 'Why are flamingos pink?',
      'À cause de ce qu’ils mangent : algues et crevettes pleines de pigments.', 'Because of what they eat: algae and shrimp full of pigments.',
      'Si ta couleur dépendait de ton assiette, tu serais de quelle couleur ?', 'If your colour depended on your diet, what colour would you be?'),
  Topic('animals', 'Quel animal survit dans le vide spatial ?', 'Which animal survives in outer space?',
      'Le tardigrade, un minuscule « ourson d’eau » quasi indestructible.', 'The tardigrade, a tiny, nearly indestructible “water bear”.',
      'Où partirais-tu si tu étais indestructible ?', 'Where would you go if you were indestructible?'),
  Topic('animals', 'Les dauphins ont-ils des prénoms ?', 'Do dolphins have names?',
      'En quelque sorte : chacun a un sifflement « signature » que les autres utilisent pour l’appeler.', 'Sort of: each has a “signature whistle” others use to call it.',
      'Tu aurais aimé t’appeler comment ?', 'What name would you have liked instead?'),
  Topic('animals', 'Un koala pourrait-il fausser une enquête ?', 'Could a koala mess up a crime scene?',
      'Ses empreintes digitales ressemblent tellement aux nôtres qu’on les confond au microscope.', 'Its fingerprints look so much like ours they’re hard to tell apart under a microscope.',
      'Quel film policier t’a le plus marqué ?', 'Which crime film stuck with you the most?'),

  // ---------------------------------------------------------------- science
  Topic('science', 'Ta banane est-elle radioactive ?', 'Is your banana radioactive?',
      'Un tout petit peu, à cause du potassium qu’elle contient. Sans aucun danger.', 'A tiny bit, because of its potassium. Totally harmless.',
      'Quel aliment emporterais-tu sur une île déserte ?', 'Which food would you take to a desert island?'),
  Topic('science', 'Quel aliment ne se périme presque jamais ?', 'Which food almost never goes off?',
      'Le miel : on en a trouvé, encore mangeable, dans des tombes égyptiennes.', 'Honey: some still edible was found in Egyptian tombs.',
      'Quel est le truc le plus vieux que tu aies encore chez toi ?', 'What’s the oldest thing you still have at home?'),
  Topic('science', 'La tour Eiffel grandit-elle l’été ?', 'Does the Eiffel Tower grow in summer?',
      'Oui, le métal se dilate avec la chaleur : jusqu’à une quinzaine de centimètres.', 'Yes, the metal expands in the heat: up to about fifteen centimetres.',
      'Tu préfères la canicule ou le grand froid ?', 'Heatwave or deep freeze?'),
  Topic('science', 'Plus d’arbres sur Terre ou d’étoiles dans la galaxie ?', 'More trees on Earth or stars in our galaxy?',
      'Les arbres gagnent : environ 3 000 milliards, contre quelques centaines de milliards d’étoiles.', 'Trees win: about 3 trillion, versus a few hundred billion stars.',
      'Tu as un arbre préféré quelque part ?', 'Do you have a favourite tree somewhere?'),
  Topic('science', 'Un éclair est-il plus chaud que le Soleil ?', 'Is lightning hotter than the Sun?',
      'Oui : environ 30 000 °C, à peu près cinq fois la surface du Soleil.', 'Yes: around 30,000 °C, about five times the Sun’s surface.',
      'Ton pire souvenir d’orage ?', 'Your wildest thunderstorm memory?'),
  Topic('science', 'L’eau chaude peut-elle geler plus vite que la froide ?', 'Can hot water freeze faster than cold?',
      'Parfois, oui : c’est l’effet Mpemba. Les scientifiques débattent encore du pourquoi.', 'Sometimes, yes: it’s the Mpemba effect. Scientists still argue about why.',
      'Quel « fait » de l’école s’est révélé faux pour toi ?', 'Which school “fact” turned out to be wrong?'),

  // ---------------------------------------------------------------- espace
  Topic('space', 'Sur Vénus, le jour est plus long que l’année ?', 'On Venus, is a day longer than a year?',
      'Oui : elle tourne si lentement sur elle-même qu’un jour dure plus qu’un tour du Soleil.', 'Yes: it spins so slowly that one day lasts longer than one orbit of the Sun.',
      'Que ferais-tu d’un jour qui dure 8 mois ?', 'What would you do with a day lasting 8 months?'),
  Topic('space', 'Les pas des astronautes sont-ils encore sur la Lune ?', 'Are the astronauts’ footprints still on the Moon?',
      'Oui : sans vent ni pluie, ils peuvent y rester des millions d’années.', 'Yes: with no wind or rain, they can last millions of years.',
      'Quelle trace aimerais-tu laisser ?', 'What mark would you like to leave behind?'),
  Topic('space', 'Quelle odeur a l’espace ?', 'What does space smell like?',
      'Des astronautes décrivent une odeur de métal chaud, voire de steak grillé, sur leurs combinaisons.', 'Astronauts describe hot metal, even seared steak, on their suits.',
      'Quelle odeur te rappelle ton enfance ?', 'Which smell takes you back to childhood?'),
  Topic('space', 'Quelle planète flotterait dans une baignoire ?', 'Which planet would float in a bathtub?',
      'Saturne : elle est moins dense que l’eau. Il faudrait juste une très grande baignoire.', 'Saturn: it’s less dense than water. You’d just need a very big tub.',
      'Tu irais dans l’espace si on te le proposait demain ?', 'Would you go to space if offered tomorrow?'),

  // ---------------------------------------------------------------- histoire
  Topic('history', 'Cléopâtre est-elle plus proche des pyramides ou de nous ?', 'Is Cleopatra closer to the pyramids or to us?',
      'De nous ! Elle a vécu plus près des premiers pas sur la Lune que de la construction de Khéops.', 'To us! She lived closer to the Moon landing than to the building of the Great Pyramid.',
      'À quelle époque aurais-tu aimé vivre ?', 'Which era would you have liked to live in?'),
  Topic('history', 'Oxford est-elle plus vieille que les Aztèques ?', 'Is Oxford older than the Aztecs?',
      'Oui : on enseignait à Oxford avant la fondation de Tenochtitlan.', 'Yes: Oxford was teaching before Tenochtitlan was founded.',
      'Quel cours ajouterais-tu à l’école ?', 'Which class would you add at school?'),
  Topic('history', 'Napoléon était-il vraiment petit ?', 'Was Napoleon really short?',
      'Non : environ 1,69 m, la taille moyenne de l’époque. La légende vient en partie de la propagande anglaise.', 'No: about 1.69 m, average for his time. The myth partly comes from British propaganda.',
      'Quelle rumeur sur toi était complètement fausse ?', 'What rumour about you was completely false?'),
  Topic('history', 'Les Vikings avaient-ils des casques à cornes ?', 'Did Vikings wear horned helmets?',
      'Non, c’est une invention du XIXe siècle, popularisée par l’opéra.', 'No, it’s a 19th-century invention, popularised by opera.',
      'Quel cliché sur ton pays t’agace le plus ?', 'Which cliché about your country annoys you most?'),
  Topic('history', 'Les mammouths ont-ils vu les pyramides ?', 'Did mammoths see the pyramids?',
      'Presque : les derniers vivaient encore sur une île arctique quand on construisait les pyramides.', 'Almost: the last ones still lived on an Arctic island while the pyramids were being built.',
      'Quel animal disparu aimerais-tu voir revivre ?', 'Which extinct animal would you bring back?'),
  Topic('history', 'Le fax est-il plus vieux que le téléphone ?', 'Is the fax older than the telephone?',
      'Oui ! Le premier brevet de fax date de 1843, plus de trente ans avant le téléphone.', 'Yes! The first fax patent dates from 1843, over thirty years before the telephone.',
      'Quelle invention trouves-tu complètement sous-estimée ?', 'Which invention is totally underrated?'),
  Topic('history', 'Combien de temps a duré la guerre la plus courte ?', 'How long did the shortest war last?',
      'Moins d’une heure : la guerre anglo-zanzibarite de 1896.', 'Under an hour: the Anglo-Zanzibar War of 1896.',
      'Ta dispute la plus courte et la plus ridicule ?', 'Your shortest, silliest argument?'),

  // ---------------------------------------------------------------- corps humain
  Topic('body', 'Pourquoi on ne peut pas se chatouiller soi-même ?', 'Why can’t you tickle yourself?',
      'Le cerveau prévoit tes propres gestes et coupe la surprise.', 'Your brain predicts your own movements and cancels the surprise.',
      'Tu es chatouilleux, toi ?', 'Are you ticklish?'),
  Topic('body', 'Combien d’énergie consomme ton cerveau ?', 'How much energy does your brain use?',
      'Environ 20 % de ton énergie, pour 2 % de ton poids.', 'About 20% of your energy, for 2% of your weight.',
      'À quel moment de la journée ton cerveau marche le mieux ?', 'When during the day does your brain work best?'),
  Topic('body', 'Ton squelette a-t-il ton âge ?', 'Is your skeleton as old as you?',
      'Non : les os se renouvellent en continu, environ un squelette complet tous les dix ans.', 'No: bones constantly renew, roughly a whole skeleton every ten years.',
      'Qu’est-ce qui a le plus changé chez toi en dix ans ?', 'What changed most about you in ten years?'),
  Topic('body', 'Combien d’odeurs ton nez sait-il distinguer ?', 'How many smells can your nose tell apart?',
      'Une étude avance plus de mille milliards. Le chiffre fait débat, mais c’est énorme.', 'One study claims over a trillion. The number is debated, but it’s huge.',
      'Quelle odeur détestes-tu que tout le monde aime ?', 'Which smell do you hate that everyone loves?'),

  // ---------------------------------------------------------------- bouffe
  Topic('food', 'La fraise est-elle une baie ?', 'Is a strawberry a berry?',
      'Non ! Mais la banane, oui, au sens botanique.', 'No! But a banana is, botanically speaking.',
      'Le fruit que tu ne supportes pas ?', 'Which fruit can’t you stand?'),
  Topic('food', 'Le ketchup a-t-il été un médicament ?', 'Was ketchup once a medicine?',
      'Oui, vers 1830 aux États-Unis, on vendait des pilules à la tomate contre l’indigestion.', 'Yes, around 1830 in the US, tomato pills were sold against indigestion.',
      'Ton remède de grand-mère préféré ?', 'Your favourite grandma remedy?'),
  Topic('food', 'Les carottes ont-elles toujours été orange ?', 'Were carrots always orange?',
      'Non : elles étaient surtout violettes ou jaunes. L’orange s’est imposée aux Pays-Bas.', 'No: they were mostly purple or yellow. Orange took over in the Netherlands.',
      'Un plat que tu rêves de goûter un jour ?', 'A dish you dream of tasting one day?'),
  Topic('food', 'Quel légume a poussé le premier dans l’espace ?', 'Which vegetable first grew in space?',
      'La pomme de terre, en 1995, à bord de la navette Columbia.', 'The potato, in 1995, aboard the Space Shuttle Columbia.',
      'Frites, purée ou gratin ?', 'Fries, mash or gratin?'),
  Topic('food', 'Le croissant est-il français ?', 'Is the croissant French?',
      'Pas vraiment : il descend du kipferl autrichien, adopté à Paris au XIXe siècle.', 'Not really: it descends from the Austrian kipferl, adopted in Paris in the 19th century.',
      'Quelle spécialité « de chez toi » vient en fait d’ailleurs ?', 'Which “local” speciality actually comes from elsewhere?'),

  // ---------------------------------------------------------------- mots
  Topic('words', 'D’où vient le mot « OK » ?', 'Where does “OK” come from?',
      'D’une blague de journal de 1839 : « oll korrect », une faute volontaire pour « all correct ».', 'From an 1839 newspaper joke: “oll korrect”, a deliberate misspelling of “all correct”.',
      'Un mot que tu utilises beaucoup trop ?', 'A word you use way too much?'),
  Topic('words', 'Tu fais du tsundoku ?', 'Are you into tsundoku?',
      'C’est un mot japonais : acheter des livres et les empiler sans les lire.', 'It’s a Japanese word: buying books and piling them up unread.',
      'Le livre qui attend sur ta pile depuis trop longtemps ?', 'Which book has been waiting on your pile too long?'),
  Topic('words', 'Anticonstitutionnellement, le mot le plus long ?', 'Is “anticonstitutionnellement” the longest French word?',
      'Non : « intergouvernementalisations » le bat de deux lettres.', 'No: “intergouvernementalisations” beats it by two letters.',
      'Un mot étranger que tu adores ?', 'A foreign word you love?'),
  Topic('words', 'Pourquoi dit-on « avoir un poil dans la main » ?', 'Why do the French say “a hair in the hand” for lazy?',
      'L’image : une main qui ne travaille jamais finirait par avoir le temps de faire pousser des poils.', 'The idea: a hand that never works would have time to grow hair.',
      'Ton expression préférée, dans n’importe quelle langue ?', 'Your favourite idiom, in any language?'),

  // ---------------------------------------------------------------- et si…
  Topic('whatif', 'Dîner avec une personne de l’histoire : qui ?', 'Dinner with anyone from history: who?', '', '',
      'Et qu’est-ce que tu lui demanderais en premier ?', 'And what would you ask first?'),
  Topic('whatif', 'Parler aux animaux, ou parler toutes les langues ?', 'Talk to animals, or speak every language?', '', '',
      'Quel animal aurait le plus de choses à raconter ?', 'Which animal would have the most to say?'),
  Topic('whatif', 'Quel objet d’aujourd’hui finira au musée dans 500 ans ?', 'Which everyday object ends up in a museum in 500 years?', '', '',
      'Et quelle légende les archéologues inventeront autour ?', 'And what legend will archaeologists invent about it?'),
  Topic('whatif', 'Si ta vie était un film, quel serait son titre ?', 'If your life were a film, what’s the title?', '', '',
      'Et qui jouerait ton rôle ?', 'And who would play you?'),
  Topic('whatif', 'Quel métier qui n’existe pas inventerais-tu ?', 'Which job that doesn’t exist would you invent?', '', '',
      'Combien tu te paierais ?', 'How much would you pay yourself?'),
  Topic('whatif', 'Le pire super-pouvoir possible ?', 'The worst possible superpower?', '', '',
      'Et le plus inutile mais génial ?', 'And the most useless but awesome one?'),
  Topic('whatif', 'Une loi absurde que tu ajouterais au quotidien ?', 'An absurd law you’d add to daily life?', '', '',
      'Qui serait chargé de la faire respecter ?', 'Who would enforce it?'),
  Topic('whatif', 'Un jour dans le passé ou un jour dans le futur ?', 'One day in the past or one day in the future?', '', '',
      'Tu emporterais quoi dans tes poches ?', 'What would you bring in your pockets?'),
  Topic('whatif', 'Quel goût aurait la couleur bleue ?', 'What would the colour blue taste like?', '', '',
      'Et le lundi matin, il aurait quel goût ?', 'And what would Monday morning taste like?'),
];
