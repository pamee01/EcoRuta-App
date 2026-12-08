/// Lee el contenido de un `.env` con las mismas reglas básicas que docker
/// compose: comillas, `export` y comentarios al final de la línea.
Map<String, String> parseDotEnv(List<String> lines) {
  final vars = <String, String>{};
  for (final raw in lines) {
    final line = raw.trim().replaceFirst(RegExp(r'^export\s+'), '');
    final i = line.indexOf('=');
    if (i < 1 || line.startsWith('#')) continue;
    final value = line.substring(i + 1).trim();
    final quoted = RegExp(r'''^(["'])(.*?)\1\s*(#.*)?$''').firstMatch(value);
    vars[line.substring(0, i).trim()] =
        quoted?.group(2) ?? value.replaceFirst(RegExp(r'(^|\s+)#.*$'), '');
  }
  return vars;
}

class ConfigException implements Exception {
  final String message;
  ConfigException(this.message);
  @override
  String toString() => message;
}

/// Variables de configuración. Una variable vacía cuenta como no definida, y
/// las del sistema tienen prioridad sobre las de `.env`.
class Config {
  final Map<String, String> _vars;
  Config({required Map<String, String> dotEnv, required Map<String, String> system})
      : _vars = {
          ...dotEnv,
          for (final e in system.entries)
            if (e.value.isNotEmpty) e.key: e.value,
        };

  String? optional(String key) {
    final v = _vars[key];
    return v == null || v.isEmpty ? null : v;
  }

  String text(String key, String fallback) => optional(key) ?? fallback;

  String required(String key, {int minLength = 1}) {
    final v = optional(key);
    if (v == null) {
      throw ConfigException('Falta la variable $key. Copia .env.example a .env y complétala.');
    }
    if (v.length < minLength) {
      throw ConfigException('$key debe tener al menos $minLength caracteres.');
    }
    return v;
  }

  int positiveInt(String key, int fallback) {
    final v = optional(key);
    if (v == null) return fallback;
    final n = int.tryParse(v);
    if (n == null || n < 1) throw ConfigException('$key debe ser un entero positivo.');
    return n;
  }
}
