import 'cedula.dart';

class JceResult {
  final bool valid;
  final String? fullName;
  final String? message;
  JceResult(this.valid, {this.fullName, this.message});
}

/// La JCE no tiene API pública abierta. Esta interfaz permite cambiar la
/// implementación cuando exista un convenio real.
abstract class JceService {
  Future<JceResult> verify(String cedula);
}

/// Simulación: solo valida formato y dígito verificador.
class MockJceService implements JceService {
  @override
  Future<JceResult> verify(String cedula) async {
    if (!isValidCedula(cedula)) {
      return JceResult(false, message: 'Cédula inválida');
    }
    return JceResult(true);
  }
}
