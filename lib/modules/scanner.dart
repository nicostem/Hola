import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../hub/glasses.dart';
import '../hub/module.dart';
import '../i18n.dart';
import '../render/pixel.dart';
import '../render/screen.dart';
import '../ui/theme.dart';
import 'notifications.dart' show native;

class Scanned {
  Scanned(this.type, this.raw, {this.url, this.title, this.ssid, this.password});
  final String type, raw;
  final String? url, title, ssid, password;
  final DateTime time = DateTime.now();
}

class Price {
  Price(this.amount, this.currency);
  final double amount;
  final String currency;
}

/// QR codes et prix : un clic lit un QR code, ou convertit les prix vus en euros.
class ScannerModule extends HaloModule {
  @override
  String get id => 'scan';
  @override
  String get title => t('Scanner', 'Scanner');
  @override
  String get subtitle => t('QR codes, et prix étrangers convertis en euros', 'QR codes, and foreign prices in euros');
  @override
  String get tagline => t('Combien en euros ?', 'How much in euros?');
  @override
  PixelArt get icon => PxIcons.qr;
  @override
  int get tint => 0xFFEDEAE4;
  @override
  int get deep => 0xFF3A3842;
  @override
  int get haloColor => HaloColor.white;
  @override
  String get status => busy ? t('je lis…', 'reading…') : (history.isEmpty ? t('prêt', 'ready') : t('${history.length} codes', '${history.length} codes'));
  @override
  String get gestures => t('Clic : lire un QR code ou des prix · Double clic : ouvrir le dernier lien sur le téléphone',
      'Click: read a QR code or prices · Double click: open the last link on the phone');
  @override
  bool get usesCamera => true;

  final snap = PhotoSnap();
  bool busy = false;
  final List<Scanned> history = [];
  List<(Price, double)> prices = []; // prix, en euros
  String currency = 'CHF'; // devise étrangère par défaut (sans symbole sur l'étiquette)
  Map<String, double> rates = {}; // 1 € = x devise
  String ratesDate = '';
  String screen = 'idle';

  static const currencies = ['CHF', 'GBP', 'USD', 'JPY', 'CNY', 'SEK', 'NOK', 'DKK', 'PLN', 'CZK', 'HUF', 'TRY', 'CAD', 'AUD'];

  @override
  void onData(List<int> data) => snap.onData(data);

  @override
  Future<void> init() async {
    currency = hub.prefs.getString('scanCurrency') ?? 'CHF';
    ratesDate = hub.prefs.getString('ratesDate') ?? '';
    try {
      (jsonDecode(hub.prefs.getString('rates') ?? '{}') as Map).forEach((k, v) => rates[k as String] = (v as num).toDouble());
    } catch (_) {}
  }

  /// Taux de la Banque centrale européenne (publiés chaque jour ouvré, gratuits).
  Future<void> refreshRates() async {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    if (ratesDate == today && rates.isNotEmpty) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final res = await (await client.getUrl(Uri.parse('https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml'))).close().timeout(const Duration(seconds: 12));
      final body = await res.transform(utf8.decoder).join();
      final r = <String, double>{};
      for (final m in RegExp(r'''currency=['"]([A-Z]{3})['"]\s+rate=['"]([0-9.]+)['"]''').allMatches(body)) {
        r[m.group(1)!] = double.parse(m.group(2)!);
      }
      if (r.isNotEmpty) {
        rates = r;
        ratesDate = today;
        await hub.prefs.setString('rates', jsonEncode(rates));
        await hub.prefs.setString('ratesDate', today);
      }
    } catch (_) {
      // hors ligne : on garde les derniers taux connus
    } finally {
      client.close();
    }
  }

  static const _symbols = {
    r'$': 'USD', '£': 'GBP', '¥': 'JPY', '₺': 'TRY', 'zł': 'PLN', 'Kč': 'CZK', 'Ft': 'HUF',
    'CHF': 'CHF', 'Fr.': 'CHF', 'SFr': 'CHF', 'US\$': 'USD', 'C\$': 'CAD', 'A\$': 'AUD', '元': 'CNY', 'RMB': 'CNY',
  };

  static double? _number(String s) {
    var x = s.replaceAll(RegExp(r"[\s'’]"), '').replaceAll(RegExp(r'[.,]-$'), '');
    final lastDot = x.lastIndexOf('.'), lastComma = x.lastIndexOf(',');
    if (lastDot >= 0 && lastComma >= 0) {
      final dec = lastDot > lastComma ? '.' : ',';
      final thou = dec == '.' ? ',' : '.';
      x = x.replaceAll(thou, '').replaceAll(dec, '.');
    } else if (lastComma >= 0) {
      final after = x.length - lastComma - 1;
      x = after == 3 && RegExp(r',').allMatches(x).length >= 1 && x.length > 4 ? x.replaceAll(',', '') : x.replaceAll(',', '.');
    } else if (lastDot >= 0) {
      final after = x.length - lastDot - 1;
      if (after == 3 && RegExp(r'\.').allMatches(x).length > 1) x = x.replaceAll('.', '');
    }
    return double.tryParse(x);
  }

  /// Les prix d'un texte (étiquette, menu, vitrine).
  List<Price> findPrices(String text) {
    final out = <Price>[];
    final codes = [...currencies, 'EUR'].join('|');
    final sym = _symbols.keys.map(RegExp.escape).join('|');
    final num = r"\d{1,3}(?:[ '’.,]\d{3})*(?:[.,]\d{1,2})?(?:[.,]-)?|\d+(?:[.,]\d{1,2})?";
    final re = RegExp('(?:($sym|$codes)\\s?($num))|(?:($num)\\s?($sym|$codes))');
    for (final m in re.allMatches(text)) {
      final cur = m.group(1) ?? m.group(4)!;
      final n = _number(m.group(2) ?? m.group(3)!);
      if (n == null || n <= 0) continue;
      var code = _symbols[cur] ?? cur;
      if (code == 'USD' && cur == r'$' && ['CAD', 'AUD'].contains(currency)) code = currency;
      if (cur == '¥' && currency == 'CNY') code = 'CNY';
      if (code == 'EUR') continue;
      out.add(Price(n, code));
    }
    if (out.isEmpty) {
      // étiquette sans devise : on prend la devise choisie
      for (final m in RegExp(r"\b\d{1,4}(?:[.,]\d{2}|[.,]-)\b").allMatches(text)) {
        final n = _number(m.group(0)!);
        if (n != null && n > 0) out.add(Price(n, currency));
      }
    }
    return out.take(6).toList();
  }

  double? toEuro(Price p) {
    final r = rates[p.currency];
    return r == null ? null : p.amount / r;
  }

  Future<void> scan() async {
    if (busy || !hub.running) return;
    busy = true;
    hub.refresh();
    unawaited(glasses.sound(sndBlip));
    unawaited(refreshRates());
    unawaited(glasses.show([Block(t('Je lis…', 'Reading…'), HaloColor.grey, 20)],
        arcs: haloRing(HaloColor.white, span: 360), arts: [Art(PxIcons.qr, 104, 60, scale: 2)], top: 130, bottom: 180));
    try {
      final jpeg = await snap.take(glasses);
      if (jpeg == null) throw Exception(t('pas de photo reçue', 'no photo received'));
      final codes = await native.invokeListMethod<Map>('codes', {'jpeg': jpeg}) ?? [];
      if (codes.isNotEmpty) {
        final c = codes.first;
        final s = Scanned(c['type'] as String? ?? 'text', c['raw'] as String? ?? '',
            url: c['url'] as String?, title: c['title'] as String?, ssid: c['ssid'] as String?, password: c['password'] as String?);
        history.insert(0, s);
        if (history.length > 30) history.removeLast();
        screen = 'code';
        hub.note('🔳 ${s.raw}');
        if (s.url != null || s.type == 'url') unawaited(_open(s));
      } else {
        await refreshRates();
        final text = await native.invokeMethod<String>('ocr', {'jpeg': jpeg}) ?? '';
        final found = findPrices(text);
        prices = [for (final p in found) (p, toEuro(p) ?? -1)];
        screen = prices.isEmpty ? 'none' : 'prices';
      }
      unawaited(glasses.sound(sndPickup, level: 0.4));
    } catch (e) {
      hub.note('⚠️ $e');
      screen = 'none';
    } finally {
      busy = false;
      hub.refresh();
    }
    if (isActive) await redraw();
  }

  Future<void> _open(Scanned s) async {
    final url = s.url ?? s.raw;
    try {
      await native.invokeMethod('openUrl', {'url': url});
    } catch (_) {}
  }

  String _fmt(double x) {
    final s = x >= 100 ? x.toStringAsFixed(0) : x.toStringAsFixed(2);
    return I18n.en ? s : s.replaceAll('.', ',');
  }

  @override
  Future<void> enter() async {
    unawaited(refreshRates());
    await redraw();
  }

  @override
  Future<void> redraw() {
    switch (screen) {
      case 'code':
        final s = history.first;
        final isWifi = s.type == 'wifi';
        final isUrl = s.url != null || s.type == 'url';
        return glasses.show(
          [
            Block(isWifi ? 'Wi-Fi ${s.ssid ?? ''}' : (s.title ?? (isUrl ? Uri.tryParse(s.url ?? s.raw)?.host ?? s.raw : s.raw)), HaloColor.white, 18, bold: true, maxLines: 3),
            if (isWifi && (s.password ?? '').isNotEmpty) Block(t('mot de passe : ${s.password}', 'password: ${s.password}'), HaloColor.yellow, 15, maxLines: 2),
            if (isUrl) Block(t('ouvert sur le téléphone', 'opened on the phone'), HaloColor.grey, 13),
            if (!isWifi && !isUrl && s.raw.length > 40) Block(s.raw, HaloColor.grey, 12, maxLines: 4),
          ],
          arcs: haloRing(HaloColor.white, span: 90),
          arts: [Art(PxIcons.qr, 112, 30, scale: 2)],
          top: 76,
          bottom: 222,
        );
      case 'prices':
        return glasses.show(
          [
            for (final (p, eur) in prices.take(4))
              Block('${_fmt(p.amount)} ${p.currency}  →  ${eur < 0 ? '?' : '${_fmt(eur)} €'}', HaloColor.white, prices.length > 2 ? 17 : 22, maxLines: 1),
            Block(ratesDate.isEmpty ? t('taux inconnus (hors ligne)', 'rates unknown (offline)') : t('taux BCE du $ratesDate', 'ECB rates $ratesDate'), HaloColor.grey, 11),
          ],
          arcs: haloRing(HaloColor.yellow, span: 70),
          labels: [Label('€', 128, 30, HaloColor.yellow, 22, font: HaloFont.arcade)],
          top: 62,
          bottom: 224,
        );
      case 'none':
        return glasses.show(
          [Block(t('Ni QR code ni prix', 'No QR code or price'), HaloColor.grey, 18), Block(t('approche-toi, bien en face', 'get closer, straight on'), HaloColor.grey, 13)],
          arcs: haloRing(HaloColor.grey),
          top: 100,
          bottom: 180,
        );
      default:
        return glasses.show(
          [Block(t('Vise un QR code ou une étiquette de prix, puis clic', 'Aim at a QR code or a price tag, then click'), HaloColor.grey, 15, maxLines: 3)],
          arcs: haloRing(HaloColor.white),
          arts: [Art(PxIcons.qr, 96, 40, scale: 4)],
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
        final s = history.where((h) => h.url != null || h.type == 'url').firstOrNull;
        if (s != null) await _open(s);
      default:
        await redraw();
    }
  }

  @override
  Widget buildPanel(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PxButton(busy ? t('Je lis…', 'Reading…') : t('Scanner', 'Scan'), icon: Icons.qr_code_scanner_rounded, expand: true,
            onPressed: isActive && hub.running && !busy ? scan : null),
        if (prices.isNotEmpty) ...[
          SectionTitle(t('Derniers prix', 'Last prices')),
          PxCard(
            child: Column(children: [
              for (final (p, eur) in prices)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(child: Text('${_fmt(p.amount)} ${p.currency}', style: Px.body(16))),
                    Text(eur < 0 ? '?' : '${_fmt(eur)} €', style: Px.title(18)),
                  ]),
                ),
            ]),
          ),
        ],
        SectionTitle(t('Devise étrangère', 'Foreign currency')),
        PxCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('Utilisée quand l’étiquette n’indique pas la devise.', 'Used when the tag doesn’t show the currency.'), style: Px.body(13, color: Px.sub)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in currencies)
                ChoiceChip(
                  label: Text(c),
                  selected: currency == c,
                  onSelected: (_) {
                    currency = c;
                    hub.prefs.setString('scanCurrency', c);
                    hub.refresh();
                  },
                ),
            ]),
            const SizedBox(height: 8),
            Text(
                rates[currency] == null
                    ? t('Taux pas encore chargés.', 'Rates not loaded yet.')
                    : t('1 € = ${_fmt(rates[currency]!)} $currency (BCE, $ratesDate)', '1 € = ${_fmt(rates[currency]!)} $currency (ECB, $ratesDate)'),
                style: Px.body(12, color: Px.sub)),
          ]),
        ),
        SectionTitle(t('Codes scannés', 'Scanned codes'), trailing: history.isEmpty ? null : '${history.length}'),
        if (history.isEmpty) PxCard(child: Text(t('Aucun pour l’instant.', 'None yet.'), style: Px.body(14, color: Px.sub))),
        for (final s in history)
          PxCard(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Icon(s.type == 'wifi' ? Icons.wifi_rounded : (s.url != null ? Icons.link_rounded : Icons.qr_code_rounded), color: Px.sub),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.type == 'wifi' ? 'Wi-Fi ${s.ssid ?? ''}' : (s.title ?? s.raw), style: Px.body(14, bold: true), maxLines: 2, overflow: TextOverflow.ellipsis),
                  if (s.type == 'wifi' && s.password != null) Text(t('mot de passe : ${s.password}', 'password: ${s.password}'), style: Px.body(12, color: Px.sub)),
                ]),
              ),
              if (s.url != null || s.type == 'url') IconButton(onPressed: () => _open(s), icon: const Icon(Icons.open_in_new_rounded)),
              IconButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: s.type == 'wifi' ? (s.password ?? '') : s.raw));
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('Copié', 'Copied'))));
                },
                icon: const Icon(Icons.copy_rounded, color: Px.sub),
              ),
            ]),
          ),
        Text(t('Taux de change : Banque centrale européenne (une requête par jour au plus).', 'Exchange rates: European Central Bank (at most one request a day).'),
            style: Px.body(12, color: Px.faint)),
      ]);
}
