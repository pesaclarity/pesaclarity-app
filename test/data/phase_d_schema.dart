// Version 102, Phase D (doc 20 §5, §6): what takes a current file back to
// version 101, for the upgrade tests (old_schema.dart). Each group of the
// step adds what it made; nothing older is touched.

/// Takes a current file back to version 101. D6 (DB-31) adds rows only
/// (journal entries in the open month), which an older version reads as
/// it reads any entry: nothing to undo.
final v102Downgrades = <String>[];
