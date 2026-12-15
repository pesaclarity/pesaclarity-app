// What Profile › Storage shows and what clearing may touch (mockup 19,
// docs/audit/17-upgrade-safety.md §6). Pure: sizes in bytes, no files.

/// Below this much free space the phone is low on space: say so.
const lowSpaceBytes = 1000 * 1000 * 1000;

/// Below this much free space, backups and Ask model downloads wait.
const pauseBytes = 500 * 1000 * 1000;

/// Cache over this size is cleared by itself when the person allows it.
const autoClearBytes = 200 * 1000 * 1000;

/// Exports older than this go with "Also clear exports older than 30 days".
const oldExportAge = Duration(days: 30);

bool isLowOnSpace(int? freeBytes) =>
    freeBytes != null && freeBytes < lowSpaceBytes;

/// Whether backups and model downloads should wait for space.
bool shouldPauseForSpace(int? freeBytes) =>
    freeBytes != null && freeBytes < pauseBytes;

bool shouldAutoClear({required int cacheBytes, required bool enabled}) =>
    enabled && cacheBytes > autoClearBytes;

/// A part of what the app keeps on the phone.
enum StorageKind {
  /// A space's database: the person's records. Never cleared here.
  moneyData,

  /// Receipts and documents, kept inside the database. Never cleared here.
  documents,

  /// The copy taken before an upgrade; removed only by its own button.
  preUpdateCopy,

  /// Backup files on the phone; never cleared here.
  backups,

  /// One installed Ask model; removed only by its own button.
  askModel,

  /// PDFs made to share or export: made again on request.
  exports,

  /// Previews, picked files and partial downloads: made again when needed.
  cache,
}

/// One file or folder, or one row of the screen.
class StorageItem {
  const StorageItem({
    required this.kind,
    required this.name,
    required this.bytes,
    this.path,
    this.modified,
    this.space,
  });

  final StorageKind kind;
  final String name;
  final int bytes;

  /// Where it is, for the files the app may clear or remove.
  final String? path;
  final DateTime? modified;

  /// The space whose database or copy it is.
  final String? space;
}

/// What "Clear cache" removes: every cache item and, with [oldExports],
/// exports older than 30 days at [now]. Nothing else, ever: money data,
/// documents (incl. those of unissued invoices), backups, the pre-update
/// copy and Ask models are never in it.
List<StorageItem> clearPlan(
  Iterable<StorageItem> items, {
  required DateTime now,
  bool oldExports = false,
}) => [
  for (final i in items)
    if (i.path != null &&
        (i.kind == StorageKind.cache ||
            (oldExports &&
                i.kind == StorageKind.exports &&
                i.modified != null &&
                now.difference(i.modified!) > oldExportAge)))
      i,
];

int totalBytes(Iterable<StorageItem> items) =>
    items.fold(0, (s, i) => s + i.bytes);

/// `2.31 GB`, `84 MB`, `12 KB`, in powers of 1000 as phones show them.
String formatBytes(int bytes) {
  String one(double v) =>
      v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(v >= 10 ? 1 : 2);
  if (bytes >= 1000 * 1000 * 1000) return '${one(bytes / 1e9)} GB';
  if (bytes >= 1000 * 1000) return '${(bytes / 1e6).round()} MB';
  if (bytes >= 1000) return '${(bytes / 1e3).round()} KB';
  return '$bytes B';
}
