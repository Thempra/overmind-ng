import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Almacén de ajustes local-first: un único `settings.json` en el directorio de
/// soporte de la aplicación.
///
/// Sin plugins, sin servicios ni cuentas — mismo principio que el resto del
/// proyecto. Cada escritura hace **read-merge-write**, así que dos
/// funcionalidades distintas (idioma, modo de potencia, línea base) no se pisan.
///
/// Todo es best-effort: si el disco falla, la app sigue funcionando con los
/// valores por defecto de la sesión.
class SettingsStore {
  SettingsStore({
    Future<Directory> Function()? dirProvider,
    this.fileName = defaultFileName,
  }) : _dirProvider = dirProvider ?? getApplicationSupportDirectory;

  static const defaultFileName = 'settings.json';

  final String fileName;
  final Future<Directory> Function() _dirProvider;

  Future<File> _file() async {
    final dir = await _dirProvider();
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/$fileName');
  }

  /// Devuelve todo el contenido, o `{}` si no hay fichero o está corrupto.
  Future<Map<String, dynamic>> readAll() async {
    try {
      final f = await _file();
      if (!await f.exists()) return <String, dynamic>{};
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! Map) return <String, dynamic>{};
      return decoded.cast<String, dynamic>();
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<Object?> get(String key) async => (await readAll())[key];

  /// Escribe una clave conservando el resto del fichero.
  Future<void> set(String key, Object? value) async {
    try {
      final f = await _file();
      final data = await readAll();
      data[key] = value;
      await f.writeAsString(jsonEncode(data));
    } catch (_) {
      // Persistir es best-effort.
    }
  }

  Future<void> remove(String key) async {
    try {
      final f = await _file();
      final data = await readAll();
      if (!data.containsKey(key)) return;
      data.remove(key);
      await f.writeAsString(jsonEncode(data));
    } catch (_) {}
  }
}
