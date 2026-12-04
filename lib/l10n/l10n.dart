/// Interface text in Indonesian (default) and English.
library;

import 'strings_en.dart';
import 'strings_id.dart';

/// Label of an inspection category; an unknown one reads as its name.
String categoryLabel(String language, String category) {
  final key = 'cat_$category';
  final label = tr(language, key);
  return label == key ? category.replaceAll('_', ' ') : label;
}

String tr(String language, String key, [Map<String, Object> args = const {}]) {
  var text = (language == 'id' ? stringsId[key] : null) ?? stringsEn[key] ?? key;
  args.forEach((name, value) => text = text.replaceAll('{$name}', '$value'));
  return text;
}
