/// Valida el formato y el dígito verificador de una cédula dominicana
/// (algoritmo módulo 10 con pesos 1,2,1,2...).
bool isValidCedula(String input) {
  final c = input.replaceAll('-', '').trim();
  if (!RegExp(r'^\d{11}$').hasMatch(c)) return false;
  const weights = [1, 2, 1, 2, 1, 2, 1, 2, 1, 2];
  var sum = 0;
  for (var i = 0; i < 10; i++) {
    var p = int.parse(c[i]) * weights[i];
    if (p > 9) p = (p ~/ 10) + (p % 10);
    sum += p;
  }
  final check = (10 - (sum % 10)) % 10;
  return check == int.parse(c[10]);
}

String normalizeCedula(String input) => input.replaceAll('-', '').trim();
