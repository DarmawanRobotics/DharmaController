double? asNum(Object? value) => value is num && value.isFinite ? value.toDouble() : null;

String asStr(Object? value, [String fallback = '']) => value is String ? value : fallback;

List<String> asStrings(Object? value) =>
    value is List ? value.whereType<String>().toList() : const <String>[];
