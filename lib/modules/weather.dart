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

class Hour {
  Hour(this.time, this.temp, this.rain, this.code);
  final DateTime time;
  final double temp;
  final int rain; // probabilité de pluie (%)
  final int code;
}

/// Météo de l'endroit où tu es (Open-Meteo, gratuit, sans compte).
class WeatherModule extends HaloModule {
  @override
  String get id => 'weather';
  @override
  String get title => t('Météo', 'Weather');
  @override
  String get subtitle => t('Température et pluie de l’heure qui vient', 'Temperature and rain for the hours ahead');
  @override
  String get tagline => t('Parapluie ou pas ?', 'Umbrella or not?');
  @override
  PixelArt get icon => PxIcons.weather;
  @override
  int get tint => 0xFFE2F0FF;
  @override
  int get deep => 0xFF2A5384;
  @override
  int get haloColor => HaloColor.skyblue;
  @override
  String get status => temp == null ? t('à charger', 'not loaded') : '${temp!.round()}° · ${describe(code)}';
  @override
  String get gestures => t('Clic : actualiser · Double clic : heures suivantes', 'Click: refresh · Double click: next hours');

  double? temp, feels, wind;
  int code = 0;
  List<Hour> hours = [];
  DateTime? updated;
  String error = '';
  bool loading = false;
  int page = 0;

  static String describe(int c) => switch (c) {
        0 => t('grand soleil', 'clear sky'),
        1 || 2 => t('éclaircies', 'partly cloudy'),
        3 => t('couvert', 'overcast'),
        45 || 48 => t('brouillard', 'fog'),
        >= 51 && <= 57 => t('bruine', 'drizzle'),
        >= 61 && <= 67 => t('pluie', 'rain'),
        >= 71 && <= 77 => t('neige', 'snow'),
        >= 80 && <= 82 => t('averses', 'showers'),
        85 || 86 => t('averses de neige', 'snow showers'),
        >= 95 => t('orage', 'thunderstorm'),
        _ => '',
      };

  static IconData iconOf(int c) => switch (c) {
        0 => Icons.wb_sunny_rounded,
        1 || 2 => Icons.wb_cloudy_outlined,
        3 || 45 || 48 => Icons.cloud_rounded,
        >= 71 && <= 77 || 85 || 86 => Icons.ac_unit_rounded,
        >= 95 => Icons.thunderstorm_rounded,
        >= 51 => Icons.umbrella_rounded,
        _ => Icons.cloud_rounded,
      };

  Future<void> refreshWeather() async {
    if (loading) return;
    loading = true;
    error = '';
    hub.refresh();
    try {
      var loc = await native.invokeMapMethod<String, dynamic>('lastLocation');
      if (loc == null) {
        await native.invokeMethod('askLocation');
        await Future.delayed(const Duration(seconds: 2));
        loc = await native.invokeMapMethod<String, dynamic>('lastLocation');
      }
      if (loc == null) throw Exception(t('position inconnue (autorise la position)', 'unknown location (allow location)'));
      final lat = (loc['lat'] as num).toStringAsFixed(3), lon = (loc['lon'] as num).toStringAsFixed(3);
      final uri = Uri.parse('https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon'
          '&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m'
          '&hourly=temperature_2m,precipitation_probability,weather_code&forecast_hours=12&timezone=auto');
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      try {
        final res = await (await client.getUrl(uri)).close().timeout(const Duration(seconds: 15));
        final body = await res.transform(utf8.decoder).join();
        if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
        final j = jsonDecode(body) as Map<String, dynamic>;
        final cur = j['current'] as Map<String, dynamic>;
        temp = (cur['temperature_2m'] as num?)?.toDouble();
        feels = (cur['apparent_temperature'] as num?)?.toDouble();
        wind = (cur['wind_speed_10m'] as num?)?.toDouble();
        code = (cur['weather_code'] as num?)?.toInt() ?? 0;
        final h = j['hourly'] as Map<String, dynamic>;
        final times = (h['time'] as List).cast<String>();
        hours = [
          for (var i = 0; i < times.length; i++)
            Hour(DateTime.parse(times[i]), ((h['temperature_2m'] as List)[i] as num).toDouble(),
                ((h['precipitation_probability'] as List)[i] as num?)?.toInt() ?? 0, ((h['weather_code'] as List)[i] as num?)?.toInt() ?? 0),
        ];
        updated = DateTime.now();
      } finally {
        client.close();
      }
    } catch (e) {
      error = '$e';
    } finally {
      loading = false;
      hub.refresh();
      if (isActive && hub.running) unawaited(redraw());
    }
  }

  /// « pluie vers 15 h » si la pluie arrive dans les heures qui viennent.
  String rainHint() {
    for (final h in hours.take(6)) {
      if (h.rain >= 50) {
        if (h.time.difference(DateTime.now()).inMinutes < 50) return t('pluie probable maintenant', 'rain likely now');
        return t('pluie vers ${h.time.hour} h', 'rain around ${h.time.hour}:00');
      }
    }
    return t('pas de pluie avant ${hours.length >= 6 ? hours[5].time.hour : '…'} h', 'no rain before ${hours.length >= 6 ? hours[5].time.hour : '…'}:00');
  }

  @override
  Future<void> enter() async {
    page = 0;
    if (updated == null || DateTime.now().difference(updated!).inMinutes > 20) {
      unawaited(glasses.show([Block(t('Je regarde le ciel…', 'Checking the sky…'), HaloColor.grey, 18)],
          arcs: haloRing(HaloColor.skyblue), arts: [Art(PxIcons.weather, 96, 46, scale: 4)], top: 130, bottom: 180));
      await refreshWeather();
    }
    await redraw();
  }

  @override
  Future<void> redraw() {
    if (temp == null) {
      return glasses.show([Block(error.isEmpty ? t('Pas de météo', 'No weather') : error, HaloColor.grey, 15, maxLines: 4)],
          arcs: haloRing(HaloColor.skyblue), arts: [Art(PxIcons.weather, 96, 40, scale: 4)], top: 120, bottom: 214);
    }
    if (page == 1 && hours.isNotEmpty) {
      final hs = hours.take(6).toList();
      return glasses.show(
        [for (final h in hs) Block('${h.time.hour.toString().padLeft(2, '0')} h   ${h.temp.round()}°   ${h.rain >= 20 ? '${h.rain} %' : ''}', h.rain >= 50 ? HaloColor.skyblue : HaloColor.white, 15)],
        arcs: haloRing(HaloColor.skyblue, at: 180),
        top: 44,
        bottom: 224,
      );
    }
    final rain = hours.take(6).any((h) => h.rain >= 50);
    return glasses.show(
      [
        Block(describe(code), HaloColor.white, 18),
        Block(rainHint(), rain ? HaloColor.skyblue : HaloColor.grey, 14, maxLines: 2),
        if (feels != null) Block(t('ressenti ${feels!.round()}° · vent ${wind?.round() ?? 0} km/h', 'feels ${feels!.round()}° · wind ${wind?.round() ?? 0} km/h'), HaloColor.grey, 12),
      ],
      arcs: haloRing(rain ? HaloColor.skyblue : HaloColor.yellow, span: 70),
      arts: [Art(PxIcons.weather, 50, 46, scale: 3)],
      labels: [Label('${temp!.round()}°', 150, 46, HaloColor.white, 40, font: HaloFont.arcade)],
      top: 112,
      bottom: 224,
    );
  }

  @override
  Future<void> onInput(int kind) async {
    switch (kind) {
      case inClick:
        await refreshWeather();
      case inDouble:
        page = 1 - page;
        await redraw();
      case inTap:
      case inDoubleTap:
        await redraw();
    }
  }

  @override
  Widget buildPanel(BuildContext context) {
    if (updated == null && !loading && error.isEmpty) Future.microtask(refreshWeather);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PxCard(
        tint: Color(tint),
        child: Row(children: [
          Icon(iconOf(code), size: 48, color: Color(deep)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(temp == null ? '—' : '${temp!.round()}°', style: Px.title(36, color: Color(deep))),
              Text(temp == null ? (loading ? t('chargement…', 'loading…') : error) : '${describe(code)} · ${rainHint()}', style: Px.body(14, color: Color(deep))),
            ]),
          ),
          IconButton(onPressed: loading ? null : refreshWeather, icon: const Icon(Icons.refresh_rounded)),
        ]),
      ),
      if (hours.isNotEmpty)
        PxCard(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final h in hours)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(children: [
                    Text('${h.time.hour} h', style: Px.px(11, color: Px.sub)),
                    const SizedBox(height: 4),
                    Icon(iconOf(h.code), size: 22, color: Color(deep)),
                    Text('${h.temp.round()}°', style: Px.body(14, bold: true)),
                    Text(h.rain > 0 ? '${h.rain} %' : '', style: Px.body(11, color: const Color(0xFF2A5384))),
                  ]),
                ),
            ]),
          ),
        ),
      Text(t('Données Open-Meteo (open-meteo.com), gratuites et sans compte. Seule ta position approximative est envoyée.',
              'Data from Open-Meteo (open-meteo.com), free and account-free. Only your approximate location is sent.'),
          style: Px.body(12, color: Px.faint)),
    ]);
  }
}
