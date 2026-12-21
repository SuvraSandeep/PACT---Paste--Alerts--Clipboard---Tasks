/// Note names. Every saved note has a name, which is also its topic. When the
/// person leaves the name blank, PACT suggests one from the note itself.
library;

/// The longest automatic name. Topic names allow 60 characters, which leaves
/// room for a " (2)" suffix when the name is already taken.
const int autoTitleMaxLength = 40;

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

final _listPrefix = RegExp(
  r'^\s*(?:#{1,6}\s+|>\s*|[-*+•]\s+|\d+[.)]\s+|\[[ xX]?\]\s*)+',
);
final _spaces = RegExp(r'\s+');
final _edgePunctuation = RegExp(r'^[\s:;,.\-–—]+|[\s:;,\-–—]+$');

/// The first written line of [body], cleaned up to read as a name: list
/// markers, headings, checkboxes and code fences are left out, and long lines
/// are cut at a word. Returns an empty string when no line has words.
String titleFromText(String body) {
  for (final raw in body.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('```')) continue;
    var text = line.replaceFirst(_listPrefix, '');
    text = text.replaceAll(RegExp(r'[*_`]'), '');
    text = text.replaceAll(_spaces, ' ').replaceAll(_edgePunctuation, '');
    if (!RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(text)) continue;
    if (text.length <= autoTitleMaxLength) return text;
    final cut = text.substring(0, autoTitleMaxLength);
    final space = cut.lastIndexOf(' ');
    return (space >= 12 ? cut.substring(0, space) : cut).replaceAll(
      _edgePunctuation,
      '',
    );
  }
  return '';
}

/// The name PACT gives a note saved without one: its first line, or the date
/// when there is nothing to use. To-do lists are named by date, because their
/// first item is rarely a good name for the whole list.
String defaultNoteTitle(String body, {bool todo = false, DateTime? now}) {
  final when = (now ?? DateTime.now()).toLocal();
  final date = '${when.day} ${_months[when.month - 1]} ${when.year}';
  if (todo) return 'To-do list $date';
  final fromText = titleFromText(body);
  return fromText.isNotEmpty ? fromText : 'Note $date';
}
