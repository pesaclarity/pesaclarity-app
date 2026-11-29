import Foundation

/// Messages the Shortcuts automation hands over, kept in a protected file
/// until the app has read them.
///
/// The file is readable only after the first unlock, so messages that
/// arrive while the iPhone is locked can still be added.
final class MessageQueue {
  static let shared = MessageQueue()

  /// Posted on the main queue with the new message under "message".
  static let didAppend = Notification.Name("PesaClarityMessageQueued")

  /// Messages left unread this long are dropped.
  static let retention: TimeInterval = 35 * 24 * 60 * 60

  /// The same message from the same sender handed over again within this
  /// long of the first time is the automation running again for it, not a
  /// second message: it keeps the first hand-over, the one the app knows
  /// it by. Shortcuts passes only the text and the sender, and a message
  /// that prints no time or code reads the same for every payment like it,
  /// so the app tells two apart by when each was handed over.
  static let handedOverAgainWithin: TimeInterval = 30 * 60

  private static let lastArrivalKey = "lastShortcutMessageMillis"

  /// Recent hand-overs, by [handoverKey], with when each first came.
  private static let handoversKey = "shortcutHandovers"

  struct Message: Codable {
    let sender: String
    let body: String
    let receivedAtMillis: Int64

    var asMap: [String: Any] {
      ["sender": sender, "body": body, "receivedAtMillis": receivedAtMillis]
    }
  }

  private let lock = NSLock()

  private var fileURL: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("shortcut_messages.json")
  }

  func append(sender: String, body: String, receivedAt: Date = Date()) throws {
    let message = Message(
      sender: sender.trimmingCharacters(in: .whitespacesAndNewlines),
      body: body,
      receivedAtMillis: Int64(receivedAt.timeIntervalSince1970 * 1000)
    )
    let key = Self.handoverKey(sender: message.sender, body: body)
    let added = try locked { () throws -> Bool in
      // Handed over again: the first hand-over, queued or already read,
      // stands for it.
      if handedOverRecently(key, at: message.receivedAtMillis) { return false }
      let oldest = Int64((receivedAt.timeIntervalSince1970 - Self.retention) * 1000)
      var all = load().filter { $0.receivedAtMillis >= oldest }
      all.append(message)
      try save(all)
      noteHandover(key, at: message.receivedAtMillis)
      return true
    }
    guard added else { return }
    UserDefaults.standard.set(message.receivedAtMillis, forKey: Self.lastArrivalKey)
    DispatchQueue.main.async {
      NotificationCenter.default.post(
        name: Self.didAppend, object: nil, userInfo: ["message": message])
    }
  }

  /// Queued messages from [senders] received at or after [sinceMillis],
  /// oldest first. Senders match without regard to case or spaces.
  func messages(senders: [String], sinceMillis: Int64) -> [Message] {
    let watched = Set(senders.map(Self.normalise))
    return locked { load() }
      .filter { watched.contains(Self.normalise($0.sender)) && $0.receivedAtMillis >= sinceMillis }
      .sorted { $0.receivedAtMillis < $1.receivedAtMillis }
  }

  /// Drops the messages from [senders] received from [sinceMillis] up to
  /// [beforeMillis], once a scan has read them. Other senders' messages
  /// stay: another space may read them.
  func release(senders: [String], sinceMillis: Int64, beforeMillis: Int64) throws {
    let read = Set(senders.map(Self.normalise))
    try locked {
      let all = load()
      let kept = all.filter {
        !read.contains(Self.normalise($0.sender))
          || $0.receivedAtMillis < sinceMillis
          || $0.receivedAtMillis >= beforeMillis
      }
      if kept.count != all.count { try save(kept) }
    }
  }

  /// When the last message arrived, or nil before the first.
  var lastArrivalMillis: Int64? {
    let value = UserDefaults.standard.object(forKey: Self.lastArrivalKey) as? NSNumber
    return value?.int64Value
  }

  static func normalise(_ sender: String) -> String {
    sender.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
  }

  /// A key for [sender]'s message [body] that keeps none of its text: a
  /// 64-bit FNV-1a hash of both.
  static func handoverKey(sender: String, body: String) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in (normalise(sender) + "\n" + body).utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x0000_0100_0000_01b3
    }
    return String(hash, radix: 16)
  }

  /// Whether a message with [key] was first handed over within
  /// [handedOverAgainWithin] before [millis].
  private func handedOverRecently(_ key: String, at millis: Int64) -> Bool {
    guard let first = recentHandovers()[key] else { return false }
    let apart = millis - first
    return apart >= 0 && apart <= Int64(Self.handedOverAgainWithin * 1000)
  }

  /// Notes that a message with [key] was first handed over at [millis],
  /// forgetting hand-overs older than [handedOverAgainWithin].
  private func noteHandover(_ key: String, at millis: Int64) {
    let window = Int64(Self.handedOverAgainWithin * 1000)
    var recent = recentHandovers().filter { millis - $0.value <= window }
    recent[key] = millis
    UserDefaults.standard.set(
      recent.mapValues { NSNumber(value: $0) }, forKey: Self.handoversKey)
  }

  private func recentHandovers() -> [String: Int64] {
    let saved = UserDefaults.standard.dictionary(forKey: Self.handoversKey) ?? [:]
    var recent: [String: Int64] = [:]
    for (key, value) in saved {
      if let number = value as? NSNumber { recent[key] = number.int64Value }
    }
    return recent
  }

  private func locked<T>(_ body: () throws -> T) rethrows -> T {
    lock.lock()
    defer { lock.unlock() }
    return try body()
  }

  private func load() -> [Message] {
    guard let data = try? Data(contentsOf: fileURL) else { return [] }
    return (try? JSONDecoder().decode([Message].self, from: data)) ?? []
  }

  private func save(_ messages: [Message]) throws {
    try FileManager.default.createDirectory(
      at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = try JSONEncoder().encode(messages)
    try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }
}
