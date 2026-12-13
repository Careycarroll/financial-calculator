import 'dart:io';
import '../engine/csv_ticker_parser.dart';

bool get supportsLocalFolderScan => true;

Future<Map<String, String>> scanLocalTickerFolder(String folderPath) async {
  final dir = Directory(folderPath.trim());
  if (!await dir.exists()) {
    throw FileSystemException('Folder does not exist', folderPath);
  }

  final index = <String, String>{};
  await for (final entity in dir.list(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final lower = entity.path.toLowerCase();
    if (!lower.endsWith('.txt') && !lower.endsWith('.csv')) continue;

    final ticker = extractTickerFromFilename(entity.path);
    if (ticker.isNotEmpty && ticker != 'CUSTOM') {
      index.putIfAbsent(ticker, () => entity.path);
    }
  }
  return index;
}

Future<String> readLocalFileText(String filePath) async {
  return File(filePath).readAsString();
}
