import 'dart:io';

Future<bool> localFileExists(String path) async {
  if (path.isEmpty) return false;
  return File(path).exists();
}

Future<List<int>> readLocalFileBytes(String path) {
  return File(path).readAsBytes();
}

Future<void> deleteLocalFileIfExists(String path) async {
  if (path.isEmpty) return;
  final file = File(path);
  if (await file.exists()) {
    await file.delete();
  }
}

Future<void> writeLocalFileBytes(
  String path,
  List<int> bytes, {
  String? ensureDir,
}) async {
  if (ensureDir != null && ensureDir.isNotEmpty) {
    await Directory(ensureDir).create(recursive: true);
  }
  await File(path).writeAsBytes(bytes, flush: true);
}
