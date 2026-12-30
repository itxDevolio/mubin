import 'dart:convert';
import 'package:flutter/services.dart';

class LineMarker {
  final int lineNumber;
  final String type; // 'ruku' or 'rub'
  final String text;
  
  const LineMarker({
    required this.lineNumber,
    required this.type,
    required this.text,
  });
}

class QuranMetadataService {
  static final QuranMetadataService _instance = QuranMetadataService._internal();
  factory QuranMetadataService() => _instance;
  QuranMetadataService._internal();

  Map<String, dynamic>? _rukuMap;
  Map<String, dynamic>? _rubMap;

  Future<void> init() async {
    if (_rukuMap != null) return;
    try {
      final rukuStr = await rootBundle.loadString('assets/quran/quran-metadata-ruku.json');
      _rukuMap = json.decode(rukuStr);
    } catch (_) {
      _rukuMap = {};
    }
    try {
      final rubStr = await rootBundle.loadString('assets/quran/quran-metadata-rub.json');
      _rubMap = json.decode(rubStr);
    } catch (_) {
      _rubMap = {};
    }
  }

  // Actual Juz start pages in the bundled 548-page IndoPak Mushaf.
  static const List<int> _indoPakJuzStartPages = [
    1, 20, 38, 56, 74, 92, 110, 128, 146, 164,
    182, 200, 218, 236, 254, 272, 290, 308, 326, 344,
    362, 380, 398, 416, 434, 452, 470, 488, 508, 528,
  ];

  int getJuzForIndoPakPage(int pageNumber) {
    for (var index = _indoPakJuzStartPages.length - 1;
        index >= 0;
        index--) {
      if (pageNumber >= _indoPakJuzStartPages[index]) return index + 1;
    }
    return 1;
  }

  Future<Map<int, List<LineMarker>>> getLineMarkersForPage(
    int pageNumber,
    Future<List<Map<String, int>>> Function(int page, int line) getLineVerses,
  ) async {
    await init();
    Map<int, List<LineMarker>> lineMarkers = {};

    Map<String, String> rukuEndVerses = {};
    Map<String, String> rubStartVerses = {};

    try {
      if (_rukuMap != null) {
        for (var entry in _rukuMap!.entries) {
          final val = entry.value;
          final lastVerseKey = val['last_verse_key']?.toString();
          final rukuNum = val['ruku_number']?.toString() ?? '';
          if (lastVerseKey != null) {
            rukuEndVerses[lastVerseKey] = rukuNum;
          }
        }
      }

      if (_rubMap != null) {
        for (var entry in _rubMap!.entries) {
          final val = entry.value;
          final firstVerseKey = val['first_verse_key']?.toString();
          final rubNum = int.tryParse(val['rub_number'].toString()) ?? 1;
          if (firstVerseKey != null) {
            String marker = 'ربع';
            if (rubNum % 4 == 2) {
              marker = 'نصف';
            } else if (rubNum % 4 == 3) {
              marker = 'ثلاثة';
            } else if (rubNum % 4 == 0) {
              marker = 'حزب';
            }
            rubStartVerses[firstVerseKey] = marker;
          }
        }
      }

      int? lastRukuLine;
      String? lastRukuText;

      int? firstRubLine;
      String? firstRubText;

      for (int l = 1; l <= 16; l++) {
        final verses = await getLineVerses(pageNumber, l);
        for (var v in verses) {
          final surah = v['surah'];
          final ayah = v['ayah'];
          if (surah != null && ayah != null) {
            final key = '$surah:$ayah';

            if (rukuEndVerses.containsKey(key)) {
              lastRukuLine = l;
              lastRukuText = rukuEndVerses[key]!;
            }

            if (rubStartVerses.containsKey(key)) {
              firstRubLine ??= l;
              firstRubText ??= rubStartVerses[key]!;
            }
          }
        }
      }

      if (lastRukuLine != null && lastRukuText != null) {
        lineMarkers.putIfAbsent(lastRukuLine, () => []).add(
          LineMarker(lineNumber: lastRukuLine, type: 'ruku', text: lastRukuText)
        );
      }

      if (firstRubLine != null && firstRubText != null) {
        lineMarkers.putIfAbsent(firstRubLine, () => []).add(
          LineMarker(lineNumber: firstRubLine, type: 'rub', text: firstRubText)
        );
      }
    } catch (_) {}

    return lineMarkers;
  }
}
