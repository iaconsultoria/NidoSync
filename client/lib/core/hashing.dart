/// Cálculo de huellas SHA-256 (contrato compartido con el servidor).
///
/// El servidor identifica cada contenido por su SHA-256 en hexadecimal y en
/// minúsculas (ver `server/nidosync_server/hashing.py`). El cliente calcula la
/// misma huella leyendo los archivos por bloques de 1 MiB para no cargar
/// archivos grandes enteros en memoria.
library;

import 'dart:io';

import 'package:crypto/crypto.dart';

/// Tamaño del bloque de lectura (1 MiB), igual que en el servidor.
const int kHashChunk = 1024 * 1024;

/// Huella SHA-256 (hex en minúsculas) de unos bytes en memoria.
String sha256Bytes(List<int> data) => sha256.convert(data).toString();

/// Huella SHA-256 (hex en minúsculas) de un archivo, leído por bloques.
///
/// `openRead` entrega el contenido en trozos, así que archivos grandes no se
/// cargan enteros en memoria.
Future<String> sha256File(File file) async {
  final digest = await sha256.bind(file.openRead(0, null)).first;
  return digest.toString();
}
