bool get supportsLocalFolderScan => false;

Future<Map<String, String>> scanLocalTickerFolder(String folderPath) async {
  throw UnsupportedError(
    'Direct folder path scanning requires the macOS/desktop app. On Web, paste CSV/Stooq data below.',
  );
}

Future<String> readLocalFileText(String filePath) async {
  throw UnsupportedError('Direct local file reading is only available on desktop.');
}
