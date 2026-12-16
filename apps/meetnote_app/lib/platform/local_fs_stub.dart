Future<bool> localFileExists(String path) async => false;

Future<List<int>> readLocalFileBytes(String path) async {
  throw UnsupportedError('Local files are not available on web');
}

Future<void> deleteLocalFileIfExists(String path) async {}

Future<void> writeLocalFileBytes(
  String path,
  List<int> bytes, {
  String? ensureDir,
}) async {
  throw UnsupportedError('Local files are not available on web');
}
