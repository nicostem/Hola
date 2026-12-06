import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';
import 'notifications.dart' show native;

/// Une carte retrouvée, avec ses prix (Cardmarket en €, TCGplayer en $).
class CardHit {
  CardHit({required this.id, required this.name, required this.set, required this.number, this.rarity = '', this.image, this.lang = 'en', this.prices = const {}, this.usd, this.updated = ''});
  final String id, name, set, number, rarity, lang, updated;
  final String? image;
  final Map<String, double> prices; // trend, avg30, low, trend-holo…
  final double? usd;
  DateTime time = DateTime.now();

  /// Le prix qu'on affiche : tendance Cardmarket (version holo si la carte n'existe qu'en holo).
  double? get value => prices['trend'] ?? prices['avg30'] ?? prices['trend-holo'] ?? prices['avg'];
  double? get holo => prices['trend-holo'] ?? prices['avg30-holo'];

  Map<String, dynamic> toJson() => {
        'id': id, 'n': name, 's': set, 'no': number, 'r': rarity, 'i': image, 'l': lang, 'p': prices, 'u': usd, 'up': updated, 't': time.toIso8601String(),
      };
  static CardHit fromJson(Map m) => CardHit(
        id: m['id'] as String,
        name: m['n'] as String,
        set: m['s'] as String? ?? '',
        number: m['no'] as String? ?? '',
        rarity: m['r'] as String? ?? '',
        image: m['i'] as String?,
        lang: m['l'] as String? ?? 'en',
        prices: {for (final e in ((m['p'] as Map?) ?? {}).entries) e.key as String: (e.value as num).toDouble()},
        usd: (m['u'] as num?)?.toDouble(),
        updated: m['up'] as String? ?? '',
      )..time = DateTime.tryParse(m['t'] as String? ?? '') ?? DateTime.now();
}

/// Cote d'une carte Pokémon : photo de la carte → nom + numéro (lecture du texte) → prix
/// Cardmarket via l'API libre et gratuite TCGdex (tcgdex.dev). Aucune IA en ligne.
class CardsModule extends HaloModule {
  @override
  String get id => 'cards';
  @override
  String get title => t('Cote carte', 'Card value');
  @override
  String get subtitle => t('Combien vaut cette carte Pokémon ?', 'What’s this Pokémon card worth?');
  @override
  String get tagline => t('Elle vaut combien ?', 'How much is it?');
  @override
  PixelArt get icon => PxIcons.card;
  @override
  int get tint => 0xFFFFF4C2;
  @override
  int get deep => 0xFF6B5300;
  @override
  int get haloColor => HaloColor.yellow;
  @override
  String get status => busy ? t('je cherche…', 'searching…') : (history.isEmpty ? t('prêt', 'ready') : t('${history.length} cartes', '${history.length} cards'));
  @override
  String get gestures => t('Clic : estimer la carte que je regarde (bien en face, de près) · Double clic : autre version trouvée',
      'Click: price the card I’m looking at (close, straight on) · Double click: other match');
  @override
  bool get usesCamera => true;

  final snap = PhotoSnap();
  bool busy = false;
  String step = '';
  final List<CardHit> history = [];
  List<CardHit> matches = []; // versions possibles de la dernière carte
  int shown = 0;
  String lastText = ''; // texte lu (pour comprendre un échec)
  String screen = 'idle';

  static const _api = 'https://api.tcgdex.net/v2';
  final Map<String, List<Map>> _sets = {}; // langue -> séries (avec nombre de cartes)

  @override
  void onData(List<int> data) => snap.onData(data);

  @override
  Future<void> init() async {
    try {
      for (final j in jsonDecode(hub.prefs.getString('cards') ?? '[]') as List) {
        history.add(CardHit.fromJson(j as Map));
      }
    } catch (_) {}
  }

  Future<void> save() => hub.prefs.setString('cards', jsonEncode([for (final c in history.take(60)) c.toJson()]));

  Future<dynamic> _get(String path) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse('$_api$path'));
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode == 404) return null;
      if (res.statusCode != 200) throw Exception('TCGdex ${res.statusCode}');
      return jsonDecode(await res.transform(utf8.decoder).join());
    } finally {
      client.close();
    }
  }

  Future<List<Map>> _setsOf(String lang) async {
    final hit = _sets[lang];
    if (hit != null) return hit;
    final l = (await _get('/$lang/sets') as List?)?.cast<Map>() ?? [];
    return _sets[lang] = l;
  }

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[àâä]'), 'a')
      .replaceAll(RegExp('[îï]'), 'i')
      .replaceAll(RegExp('[ôö]'), 'o')
      .replaceAll(RegExp('[ùûü]'), 'u')
      .replaceAll('ç', 'c')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');

  CardHit _hit(Map c, String lang) {
    final p = <String, double>{};
    final cm = (c['pricing'] as Map?)?['cardmarket'] as Map?;
    cm?.forEach((k, v) {
      if (v is num && v > 0) p[k as String] = v.toDouble();
    });
    final tp = (c['pricing'] as Map?)?['tcgplayer'] as Map?;
    double? usd;
    for (final v in ['holofoil', 'holo', 'normal', 'reverse', 'reverse-holofoil']) {
      final m = (tp?[v] as Map?)?['marketPrice'];
      if (m is num && m > 0) {
        usd = m.toDouble();
        break;
      }
    }
    final img = c['image'] as String?;
    return CardHit(
      id: c['id'] as String,
      name: c['name'] as String? ?? '?',
      set: ((c['set'] as Map?)?['name'] as String?) ?? '',
      number: '${c['localId'] ?? ''}/${((c['set'] as Map?)?['cardCount'] as Map?)?['official'] ?? '?'}',
      rarity: c['rarity'] as String? ?? '',
      image: img == null ? null : '$img/low.png',
      lang: lang,
      prices: p,
      usd: usd,
      updated: (cm?['updated'] as String?)?.substring(0, 10) ?? '',
    );
  }

  /// Le numéro « 025/165 » imprimé en bas de la carte.
  static (String, int)? numberIn(String text) {
    final m = RegExp(r'\b([A-Z]{0,3}\d{1,3})\s*/\s*([A-Z]{0,3}\d{2,3})\b').firstMatch(text.toUpperCase().replaceAll('O', '0').replaceAll(RegExp(r'(?<=\d)[IL]|[IL](?=\d)'), '1'));
    if (m == null) return null;
    final total = int.tryParse(m.group(2)!.replaceAll(RegExp('[A-Z]'), ''));
    return total == null ? null : (m.group(1)!, total);
  }

  /// Retrouve la carte à partir du texte lu : numéro + nombre de cartes de la série,
  /// puis vérifie le nom. Sans numéro : recherche par nom.
  Future<List<CardHit>> identify(String text) async {
    final langs = <String>{I18n.lang == 'en' ? 'en' : 'fr', 'en'};
    final words = _norm(text);
    final lines = text.split('\n').map((l) => l.trim()).where((l) => l.length >= 3 && l.length <= 24 && RegExp(r'[A-Za-zÀ-ÿ]{3}').hasMatch(l)).toList();
    final num = numberIn(text);
    final found = <CardHit>[];
    if (num != null) {
      final (local, total) = num;
      for (final lang in langs) {
        step = t('Je cherche la série…', 'Finding the set…');
        hub.refresh();
        final sets = (await _setsOf(lang)).where((s) {
          final cc = s['cardCount'] as Map?;
          return cc?['official'] == total || cc?['total'] == total;
        }).toList();
        final ids = {local, local.replaceFirst(RegExp(r'^0+(?=\d)'), ''), local.padLeft(3, '0')};
        for (final s in sets.reversed.take(12)) {
          for (final lid in ids) {
            final c = await _get('/$lang/cards/${s['id']}-$lid');
            if (c is Map) {
              found.add(_hit(c, lang));
              break;
            }
          }
        }
        if (found.isNotEmpty) break;
      }
      // le nom lu départage les séries qui ont le même nombre de cartes
      found.sort((a, b) => (words.contains(_norm(b.name)) ? 1 : 0).compareTo(words.contains(_norm(a.name)) ? 1 : 0));
      if (found.length > 1 && words.contains(_norm(found.first.name))) {
        found.removeWhere((c) => !words.contains(_norm(c.name)));
      }
    }
    if (found.isEmpty) {
      step = t('Je cherche par le nom…', 'Searching by name…');
      hub.refresh();
      for (final lang in langs) {
        for (final l in lines.take(4)) {
          final name = l.replaceAll(RegExp(r'\b(PV|HP|V|VMAX|VSTAR|EX|ex|GX)\b.*$'), '').replaceAll(RegExp(r'\d+'), '').trim();
          if (name.length < 3) continue;
          final list = (await _get('/$lang/cards?name=eq:${Uri.encodeComponent(name)}&pagination:itemsPerPage=6') as List?) ?? [];
          for (final b in list.reversed.take(4)) {
            final c = await _get('/$lang/cards/${(b as Map)['id']}');
            if (c is Map) found.add(_hit(c, lang));
          }
          if (found.isNotEmpty) break;
        }
        if (found.isNotEmpty) break;
      }
    }
    return found;
  }

  Future<void> scan() async {
    if (busy || !hub.running) return;
    busy = true;
    step = t('Photo…', 'Photo…');
    hub.refresh();
    unawaited(glasses.sound(sndBlip));
    unawaited(glasses.show([Block(t('Je regarde la carte…', 'Looking at the card…'), HaloColor.grey, 18, maxLines: 2)],
        arcs: haloRing(HaloColor.yellow, span: 360), arts: [Art(PxIcons.card, 104, 56, scale: 3)], top: 130, bottom: 190));
    try {
      final jpeg = await snap.take(glasses, quality: 4);
      if (jpeg == null) throw Exception(t('pas de photo reçue', 'no photo received'));
      step = t('Je lis la carte…', 'Reading the card…');
      hub.refresh();
      lastText = (await native.invokeMethod<String>('ocr', {'jpeg': jpeg}) ?? '').trim();
      await _search(lastText);
    } catch (e) {
      hub.note('⚠️ $e');
      screen = 'error';
    } finally {
      busy = false;
      step = '';
      hub.refresh();
    }
    if (isActive) await redraw();
  }

  /// Recherche à partir d'un texte (lu sur la photo ou tapé sur le téléphone).
  Future<void> _search(String text) async {
    matches = text.isEmpty ? [] : await identify(text);
    shown = 0;
    if (matches.isEmpty) {
      screen = 'none';
      return;
    }
    screen = 'card';
    final c = matches.first;
    history.removeWhere((h) => h.id == c.id && h.lang == c.lang);
    history.insert(0, c);
    await save();
    hub.note('🃏 ${c.name} · ${c.value == null ? '?' : '${_eur(c.value!)} €'}');
    unawaited(glasses.sound(sndPickup, level: 0.4));
  }

  Future<void> manual(String text) async {
    if (busy) return;
    busy = true;
    hub.refresh();
    try {
      lastText = text;
      await _search(text);
    } catch (e) {
      hub.note('⚠️ $e');
      screen = 'error';
    } finally {
      busy = false;
      step = '';
      hub.refresh();
    }
    if (isActive && hub.running) await redraw();
  }

  String _eur(double x) {
    final s = x >= 100 ? x.toStringAsFixed(0) : x.toStringAsFixed(2);
    return I18n.en ? s : s.replaceAll('.', ',');
  }

  @override
  Future<void> enter() => redraw();

  @override
  Future<void> redraw() {
    switch (screen) {
      case 'card':
        final c = matches[shown.clamp(0, matches.length - 1)];
        final v = c.value;
        return glasses.show(
          [
            Block(c.name, HaloColor.white, c.name.length > 16 ? 18 : 22, bold: true, maxLines: 2),
            Block('${c.set} · ${c.number}', HaloColor.grey, 12, maxLines: 2),
            Block(v == null ? t('pas de prix connu', 'no known price') : '≈ ${_eur(v)} €', v == null ? HaloColor.grey : HaloColor.yellow, v == null ? 16 : 34, bold: true),
            if (c.holo != null && c.prices['trend'] != null) Block(t('holo / reverse : ${_eur(c.holo!)} €', 'holo / reverse: ${_eur(c.holo!)} €'), HaloColor.orange, 13),
            Block(matches.length > 1 ? t('Cardmarket · ${shown + 1}/${matches.length} versions', 'Cardmarket · ${shown + 1}/${matches.length} matches') : t('tendance Cardmarket', 'Cardmarket trend'), HaloColor.grey, 11),
          ],
          arcs: haloRing(HaloColor.yellow, span: v == null ? 30 : (40 + (v.clamp(0, 100) * 3).round()).clamp(40, 340)),
          top: 54,
          bottom: 222,
        );
      case 'none':
        return glasses.show(
          [
            Block(t('Carte pas reconnue', 'Card not recognised'), HaloColor.grey, 18),
            Block(t('approche-la, bien à plat : le nom et le numéro en bas (ex. 025/165) doivent être lisibles', 'bring it closer, flat: the name and the number at the bottom (e.g. 025/165) must be readable'),
                HaloColor.grey, 12, maxLines: 4),
          ],
          arcs: haloRing(HaloColor.grey),
          top: 92,
          bottom: 200,
        );
      case 'error':
        return glasses.show([Block(t('Pas de connexion ?', 'No connection?'), HaloColor.grey, 18), Block(t('la cote vient d’Internet (TCGdex)', 'prices come from the Internet (TCGdex)'), HaloColor.grey, 12, maxLines: 2)],
            arcs: haloRing(HaloColor.grey), top: 100, bottom: 190);
      default:
        return glasses.show(
          [Block(t('Tiens la carte devant toi, puis clic', 'Hold the card in front of you, then click'), HaloColor.grey, 15, maxLines: 3)],
          arcs: haloRing(HaloColor.yellow),
          arts: [Art(PxIcons.card, 96, 40, scale: 4)],
          top: 128,
          bottom: 214,
        );
    }
  }

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        await scan();
      case inDouble:
      case inDown:
        if (matches.length > 1) {
          shown = (shown + 1) % matches.length;
          await redraw();
        }
      default:
        await redraw();
    }
  }

  void _openCardmarket(CardHit c) {
    final lang = I18n.en ? 'en' : 'fr';
    final q = Uri.encodeComponent(c.name);
    native.invokeMethod('openUrl', {'url': 'https://www.cardmarket.com/$lang/Pokemon/Products/Search?searchString=$q'});
  }

  final _field = TextEditingController();

  Widget _priceRow(String label, double? v, {String unit = '€', bool big = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(label, style: Px.body(13, color: Px.sub))),
          Text(v == null ? '—' : '${_eur(v)} $unit', style: big ? Px.title(20) : Px.body(14, bold: true)),
        ]),
      );

  Widget _cardTile(BuildContext context, CardHit c, {bool detail = false}) => PxCard(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (c.image != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.network(c.image!, width: detail ? 110 : 56, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => SizedBox(width: detail ? 110 : 56, height: detail ? 150 : 78)),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, style: Px.body(16, bold: true)),
              Text('${c.set} · ${c.number}${c.rarity.isEmpty ? '' : ' · ${c.rarity}'}', style: Px.body(12, color: Px.sub)),
              const SizedBox(height: 6),
              if (detail) ...[
                _priceRow(t('Tendance Cardmarket', 'Cardmarket trend'), c.prices['trend'] ?? c.prices['trend-holo'], big: true),
                _priceRow(t('Moyenne 30 jours', '30-day average'), c.prices['avg30'] ?? c.prices['avg30-holo']),
                _priceRow(t('Prix le plus bas', 'Lowest price'), c.prices['low'] ?? c.prices['low-holo']),
                if (c.holo != null && c.prices['trend'] != null) _priceRow(t('Version holo / reverse', 'Holo / reverse version'), c.holo),
                _priceRow('TCGplayer (US)', c.usd, unit: r'$'),
                if (c.updated.isNotEmpty) Text(t('prix du ${c.updated}', 'prices of ${c.updated}'), style: Px.body(11, color: Px.faint)),
                const SizedBox(height: 6),
                PxButton(t('Voir sur Cardmarket', 'See on Cardmarket'), small: true, filled: false, icon: Icons.open_in_new_rounded, onPressed: () => _openCardmarket(c)),
              ] else
                Text(c.value == null ? t('pas de prix', 'no price') : '≈ ${_eur(c.value!)} €', style: Px.title(16)),
            ]),
          ),
          if (!detail)
            IconButton(
              onPressed: () {
                history.remove(c);
                save();
                hub.refresh();
              },
              icon: const Icon(Icons.delete_outline_rounded, color: Px.sub, size: 20),
            ),
        ]),
      );

  @override
  Widget buildPanel(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PxCard(
          tint: Color(tint),
          child: Text(
              t('Regarde la carte de près, bien à plat, puis clic : les lunettes lisent son nom et son numéro (ex. 025/165) et donnent sa cote sur Cardmarket. C’est le prix d’une carte en bon état, pas gradée.',
                  'Look at the card close up, flat, then click: the glasses read its name and number (e.g. 025/165) and give its Cardmarket price. It’s the price of a card in good condition, not graded.'),
              style: Px.body(14, color: Color(deep))),
        ),
        PxButton(busy ? (step.isEmpty ? t('Je cherche…', 'Searching…') : step) : t('Estimer la carte', 'Price the card'), icon: Icons.style_rounded, expand: true,
            onPressed: isActive && hub.running && !busy ? scan : null),
        const SizedBox(height: 10),
        PxCard(
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _field,
                decoration: InputDecoration(border: InputBorder.none, hintText: t('ou tape : Dracaufeu 006/165', 'or type: Charizard 006/165')),
                onSubmitted: (v) => manual(v.trim()),
              ),
            ),
            IconButton(onPressed: busy ? null : () => manual(_field.text.trim()), icon: const Icon(Icons.search_rounded)),
          ]),
        ),
        if (matches.isNotEmpty) ...[
          SectionTitle(matches.length > 1 ? t('Versions trouvées', 'Matches') : t('Carte trouvée', 'Card found'), trailing: matches.length > 1 ? '${matches.length}' : null),
          for (final c in matches) _cardTile(context, c, detail: true),
        ] else if (screen == 'none' && lastText.isNotEmpty) ...[
          SectionTitle(t('Texte lu', 'Text read')),
          PxCard(child: Text(lastText, style: Px.body(12, color: Px.sub))),
        ],
        SectionTitle(t('Cartes estimées', 'Priced cards'), trailing: history.isEmpty ? null : '${history.length}'),
        if (history.isEmpty) PxCard(child: Text(t('Aucune pour l’instant.', 'None yet.'), style: Px.body(14, color: Px.sub))),
        for (final c in history) _cardTile(context, c),
        if (history.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
                t('Total : ${_eur(history.fold(0.0, (s, c) => s + (c.value ?? 0)))} €', 'Total: ${_eur(history.fold(0.0, (s, c) => s + (c.value ?? 0)))} €'),
                style: Px.title(16)),
          ),
        Text(t('Prix : Cardmarket et TCGplayer via TCGdex (tcgdex.dev), mis à jour chaque jour. Pokémon est une marque de Nintendo / Creatures / GAME FREAK ; Hola n’y est pas lié.',
                'Prices: Cardmarket and TCGplayer via TCGdex (tcgdex.dev), updated daily. Pokémon is a trademark of Nintendo / Creatures / GAME FREAK; Hola is not affiliated.'),
            style: Px.body(12, color: Px.faint)),
      ]);
}
