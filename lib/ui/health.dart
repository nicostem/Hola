import 'package:flutter/material.dart';

import '../i18n.dart';
import 'theme.dart';

enum Health { ok, warn, bad, unknown }

class HealthItem {
  const HealthItem(this.group, this.name, this.state, this.detail, {this.weight = 1, this.fix});
  final String group, name, detail;
  final Health state;
  final double weight;
  final String? fix; // conseil quand ça ne va pas
}

/// Score de 0 à 100 : les éléments en panne pèsent lourd, les avertissements à moitié.
int healthScore(List<HealthItem> items) {
  var total = 0.0, got = 0.0;
  for (final i in items) {
    if (i.state == Health.unknown) continue;
    total += i.weight;
    got += switch (i.state) { Health.ok => i.weight, Health.warn => i.weight * 0.5, _ => 0 };
  }
  return total == 0 ? 0 : (100 * got / total).round();
}

/// Page « Santé » : l'état de chaque composant des lunettes et du téléphone.
class HealthPage extends StatelessWidget {
  const HealthPage({super.key, required this.items, required this.onBack, required this.onRefresh, required this.actions, this.busy = false, this.updated});
  final List<HealthItem> items;
  final VoidCallback onBack;
  final VoidCallback onRefresh;
  final List<(String, IconData, VoidCallback?)> actions;
  final bool busy;
  final DateTime? updated;

  Color _color(Health h) => switch (h) {
        Health.ok => const Color(0xFF2E9E62),
        Health.warn => const Color(0xFFE0A21B),
        Health.bad => const Color(0xFFD64545),
        Health.unknown => Px.faint,
      };

  IconData _icon(Health h) => switch (h) {
        Health.ok => Icons.check_circle_rounded,
        Health.warn => Icons.error_rounded,
        Health.bad => Icons.cancel_rounded,
        Health.unknown => Icons.help_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final score = healthScore(items);
    final bad = items.where((i) => i.state == Health.bad).toList();
    final warn = items.where((i) => i.state == Health.warn).toList();
    final scoreColor = score >= 85 ? const Color(0xFF2E9E62) : (score >= 60 ? const Color(0xFFE0A21B) : const Color(0xFFD64545));
    final groups = <String, List<HealthItem>>{};
    for (final i in items) {
      groups.putIfAbsent(i.group, () => []).add(i);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
      children: [
        Row(children: [
          IconButton(onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded), padding: EdgeInsets.zero),
          const Spacer(),
          if (busy) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
          IconButton(onPressed: busy ? null : onRefresh, icon: const Icon(Icons.refresh_rounded)),
        ]),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: Px.dark, borderRadius: BorderRadius.circular(26)),
          child: Row(children: [
            SizedBox(
              width: 96,
              height: 96,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox(
                  width: 96,
                  height: 96,
                  child: CircularProgressIndicator(value: score / 100, strokeWidth: 9, color: scoreColor, backgroundColor: Px.dark2),
                ),
                Text('$score', style: Px.title(32, color: Px.onDark)),
              ]),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t('Santé de Hola', 'Hola health'), style: Px.title(20, color: Px.onDark)),
                const SizedBox(height: 4),
                Text(
                    bad.isEmpty && warn.isEmpty
                        ? t('Tout va bien ✨', 'All good ✨')
                        : t('${bad.length} problème${bad.length > 1 ? 's' : ''} · ${warn.length} à surveiller', '${bad.length} problem${bad.length == 1 ? '' : 's'} · ${warn.length} to watch'),
                    style: Px.body(14, color: Px.onDarkSub)),
                if (updated != null)
                  Text(t('vérifié à ${updated!.hour}:${updated!.minute.toString().padLeft(2, '0')}', 'checked at ${updated!.hour}:${updated!.minute.toString().padLeft(2, '0')}'),
                      style: Px.px(11, color: Px.onDarkSub)),
              ]),
            ),
          ]),
        ),
        if (bad.isNotEmpty || warn.isNotEmpty) ...[
          SectionTitle(t('À régler', 'To fix')),
          for (final i in [...bad, ...warn])
            PxCard(
              tint: i.state == Health.bad ? const Color(0xFFFFE3E0) : const Color(0xFFFFF1CF),
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(_icon(i.state), color: _color(i.state)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${i.name} · ${i.detail}', style: Px.body(14, bold: true)),
                    if (i.fix != null) Text(i.fix!, style: Px.body(13, color: Px.sub)),
                  ]),
                ),
              ]),
            ),
        ],
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (label, icon, onTap) in actions) PxButton(label, small: true, filled: false, icon: icon, onPressed: onTap),
        ]),
        for (final g in groups.entries) ...[
          SectionTitle(g.key, trailing: '${g.value.where((i) => i.state == Health.ok).length}/${g.value.length}'),
          PxCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(children: [
              for (final i in g.value)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(children: [
                    Icon(_icon(i.state), color: _color(i.state), size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Text(i.name, style: Px.body(14, bold: true))),
                    Flexible(child: Text(i.detail, style: Px.body(13, color: Px.sub), textAlign: TextAlign.right)),
                  ]),
                ),
            ]),
          ),
        ],
      ],
    );
  }
}
