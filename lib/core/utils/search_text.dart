class SearchText {
  SearchText._();

  static String normalize(String value) {
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED]'), '')
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ئ', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]+'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Matches full phrases and partial words; tolerates one-character typos in
  /// longer words so a near miss doesn't hide an otherwise relevant result.
  static bool matches(String query, Iterable<String?> values) {
    final normalizedQuery = normalize(query);
    if (normalizedQuery.isEmpty) return true;

    final fields = values
        .whereType<String>()
        .map(normalize)
        .where((value) => value.isNotEmpty)
        .toList();
    final compactQuery = normalizedQuery.replaceAll(' ', '');
    if (fields.any((value) =>
        value.contains(normalizedQuery) ||
        value.replaceAll(' ', '').contains(compactQuery))) {
      return true;
    }

    final queryTokens = normalizedQuery.split(' ');
    return queryTokens.every((token) => fields.any((field) {
      final words = field.split(' ');
      return words.any((word) {
        if (word.contains(token) || token.contains(word)) return true;
        return token.length >= 4 &&
            word.length >= 4 &&
            _editDistanceAtMostOne(token, word);
      });
    }));
  }

  static bool _editDistanceAtMostOne(String a, String b) {
    if ((a.length - b.length).abs() > 1) return false;
    var i = 0;
    var j = 0;
    var edits = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        i++;
        j++;
      } else {
        if (++edits > 1) return false;
        if (a.length > b.length) {
          i++;
        } else if (b.length > a.length) {
          j++;
        } else {
          i++;
          j++;
        }
      }
    }
    if (i < a.length || j < b.length) edits++;
    return edits <= 1;
  }
}
