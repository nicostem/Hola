/// Allège un script Lua avant l'envoi aux lunettes : retire les commentaires,
/// l'indentation et les lignes vides (moins d'octets à envoyer en Bluetooth,
/// et moins de travail pour les lunettes). Même règle que tools/minify_lua.py.
String minifyLua(String src) {
  final out = StringBuffer();
  for (var line in src.split('\n')) {
    line = line.trim();
    final i = line.indexOf('--');
    // commentaire en fin de ligne : coupé seulement s'il n'y a pas de texte entre guillemets avant
    if (i >= 0 && !line.substring(0, i).contains(RegExp('["\']'))) line = line.substring(0, i).trimRight();
    if (line.isEmpty) continue;
    out.writeln(line);
  }
  return out.toString();
}
