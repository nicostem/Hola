import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:brilliant_msg/brilliant_msg.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

final _log = Logger('MiniMap');

/// Mini-carte pour les lunettes : les rues autour de soi, tête en haut,
/// en traits bleus discrets (l'écran des lunettes est transparent : le noir
/// ne cache rien de la vraie rue).
///
/// Fond de carte : tuiles OpenStreetMap standard (gratuites, sans clé ni
/// compte, usage personnel modéré), gardées en mémoire. Les rues y sont
/// blanches et les grands axes jaunes / orange / roses : on les reconnaît à
/// leur couleur et on ne garde qu'elles.
class MiniMap {
  static const zoom = 17;
  static const attribution = '© les contributeurs d’OpenStreetMap';

  /// Statistiques du dernier rendu (réglage des seuils).
  String debugStats = '';

  final _tiles = <String, _Tile?>{};
  final _pending = <String, Future<_Tile?>>{};
  http.Client? _c;
  http.Client get _client => _c ??= http.Client();

  Future<_Tile?> _tile(int x, int y) {
    final key = '$x/$y';
    if (_tiles.containsKey(key)) return Future.value(_tiles[key]);
    return _pending[key] ??= () async {
      try {
        final r = await _client
            .get(Uri.parse('https://tile.openstreetmap.org/$zoom/$x/$y.png'),
                headers: {'User-Agent': 'Hola/1.0 (lunettes Halo, usage personnel)'})
            .timeout(const Duration(seconds: 10));
        final im = r.statusCode == 200 ? await _decode(r.bodyBytes) : null;
        if (im == null) _log.warning('tuile $key : HTTP ${r.statusCode}');
        if (_tiles.length > 120) _tiles.remove(_tiles.keys.first);
        _tiles[key] = im;
        return im;
      } catch (e) {
        _log.warning('tuile $key : $e');
        return null;
      } finally {
        _pending.remove(key);
      }
    }();
  }

  /// Décodage par Flutter (couleurs indexées, transparence… tout est géré).
  static Future<_Tile?> _decode(Uint8List png) async {
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    final im = frame.image;
    final data = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
    final t = data == null ? null : _Tile(im.width, im.height, data.buffer.asUint8List());
    im.dispose();
    codec.dispose();
    return t;
  }

  static double _worldX(double lon) => (lon + 180) / 360 * 256 * (1 << zoom);
  static double _worldY(double lat) {
    final r = lat * math.pi / 180;
    return (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * 256 * (1 << zoom);
  }

  /// Carte de [n]x[n] pixels couvrant [meters] mètres autour de (lat, lon),
  /// tournée pour que [bearing] (degrés, 0 = nord) soit en haut.
  /// Renvoie null si les tuiles ne sont pas disponibles (pas de réseau…).
  Future<MapImage?> render(double lat, double lon, double bearing, {int n = 56, double meters = 280}) async {
    final cx = _worldX(lon), cy = _worldY(lat);
    final mpp = 156543.03392 * math.cos(lat * math.pi / 180) / (1 << zoom);
    final span = meters / mpp; // en pixels du monde
    final reach = span * 0.75;
    final tx0 = ((cx - reach) / 256).floor(), tx1 = ((cx + reach) / 256).floor();
    final ty0 = ((cy - reach) / 256).floor(), ty1 = ((cy + reach) / 256).floor();
    final tiles = <String, _Tile?>{};
    await Future.wait([
      for (var tx = tx0; tx <= tx1; tx++)
        for (var ty = ty0; ty <= ty1; ty++) _tile(tx, ty).then((t) => tiles['$tx/$ty'] = t),
    ]);
    if (tiles.values.every((t) => t == null)) return null;

    // 0 = rien, 1 = petite rue (blanche), 2 = grand axe (jaune, orange, rose)
    int kind(double wx, double wy) {
      final tx = (wx / 256).floor(), ty = (wy / 256).floor();
      final t = tiles['$tx/$ty'];
      if (t == null) return 0;
      final px = ((wx - tx * 256) * t.width / 256).floor().clamp(0, t.width - 1);
      final py = ((wy - ty * 256) * t.height / 256).floor().clamp(0, t.height - 1);
      final i = (py * t.width + px) * 4;
      final d = t.rgba;
      final r = d[i], g = d[i + 1], b = d[i + 2];
      if (r >= 250 && g >= 250 && b >= 250) return 1;
      if (r > 215 && g > 135 && r - b > 40) return 2;
      return 0;
    }

    final b = bearing * math.pi / 180;
    final cosb = math.cos(b), sinb = math.sin(b);
    final level = Uint8List(n * n);
    final r = n / 2;
    var roads = 0;
    const sub = 3; // sous-échantillons par pixel : on garde la rue la plus importante (les rues fines restent)
    for (var v = 0; v < n; v++) {
      for (var u = 0; u < n; u++) {
        final dx = u + 0.5 - r, dy = v + 0.5 - r;
        if (dx * dx + dy * dy > r * r) continue; // carte ronde
        var best = 0;
        for (var j = 0; j < sub && best < 2; j++) {
          for (var i = 0; i < sub && best < 2; i++) {
            final sx = ((u + (i + 0.5) / sub) / n - 0.5) * span;
            final sy = ((v + (j + 0.5) / sub) / n - 0.5) * span;
            final k = kind(cx + sx * cosb - sy * sinb, cy + sx * sinb + sy * cosb);
            if (k > best) best = k;
          }
        }
        level[v * n + u] = best;
        if (best > 0) roads++;
      }
    }
    debugStats = 'rues : ${(100 * roads / (n * n * 0.785)).toStringAsFixed(0)} % des pixels';
    return MapImage(level, n);
  }

  void dispose() => _c?.close();
}

/// Carte calculée : 0 = rien, 1 = petite rue, 2 = grande rue.
class MapImage {
  MapImage(this.levels, this.size);
  final Uint8List levels;
  final int size;

  static const _palette = [
    [0, 0, 0],
    [24, 70, 150], // petites rues : bleu sombre
    [70, 150, 235], // grandes rues : bleu clair
    [255, 210, 63], // réservé
  ];

  /// Sprite 4 couleurs avec sa palette, pour les lunettes.
  TxSprite get sprite => TxSprite(
        width: size,
        height: size,
        numColors: 4,
        paletteData: Uint8List.fromList([for (final c in _palette) ...c]),
        pixelData: levels,
      );

  /// Même image en RGBA, pour l'aperçu sur le téléphone.
  Uint8List get rgba {
    final out = Uint8List(size * size * 4);
    for (var i = 0; i < levels.length; i++) {
      final c = _palette[levels[i]];
      out[i * 4] = c[0];
      out[i * 4 + 1] = c[1];
      out[i * 4 + 2] = c[2];
      out[i * 4 + 3] = levels[i] == 0 ? 0 : 255;
    }
    return out;
  }
}

class _Tile {
  _Tile(this.width, this.height, this.rgba);
  final int width, height;
  final Uint8List rgba;
}
