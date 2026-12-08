/// Limita intentos por clave dentro de una ventana de tiempo, en memoria.
class AttemptLimiter {
  final int max;
  final Duration window;
  AttemptLimiter(this.max, this.window);

  final _attempts = <String, ({int count, DateTime since})>{};

  /// Cuenta el intento antes de comprobarlo, para que las peticiones
  /// simultáneas no se salten el límite. Devuelve false si ya se agotó.
  bool tryAcquire(String key) {
    final now = DateTime.now();
    if (_attempts.length > 1000) {
      _attempts.removeWhere((_, a) => now.difference(a.since) > window);
    }
    var a = _attempts[key];
    if (a == null || now.difference(a.since) > window) a = (count: 0, since: now);
    if (a.count >= max) return false;
    _attempts[key] = (count: a.count + 1, since: a.since);
    return true;
  }

  /// Devuelve un intento que resultó legítimo.
  void refund(String key) {
    final a = _attempts[key];
    if (a != null && a.count > 0) _attempts[key] = (count: a.count - 1, since: a.since);
  }

  void reset(String key) => _attempts.remove(key);
}
