/// Suggests people who were invited before. Works like src/recentEmails.ts.
const _most = 8;

bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

/// Puts the people who were just invited first.
List<String> rememberEmails(List<String> invited, List<String> recent) {
  final list = <String>[];
  for (final email in [...invited, ...recent]) {
    if (list.length < _most && !list.any((e) => _same(e, email))) list.add(email);
  }
  return list;
}

/// What to suggest while someone types addresses. The unfinished last one filters the suggestions,
/// and picking one completes it.
({List<String> emails, String Function(String email) pick}) suggestEmails(
  String typed,
  List<String> recent,
) {
  final parts = typed.split(RegExp(r'[,;\s]+'));
  final last = parts.last.toLowerCase();
  final left = recent.where((e) => !parts.any((p) => _same(p, e))).toList();
  final matches = last.isEmpty
      ? const <String>[]
      : left.where((e) => e.toLowerCase().startsWith(last)).toList();
  final kept = matches.isEmpty ? parts : parts.take(parts.length - 1);
  return (
    emails: matches.isEmpty ? left : matches,
    pick: (email) => [...kept.where((p) => p.isNotEmpty), email].join(', '),
  );
}
