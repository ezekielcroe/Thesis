// Snapshot.swift — Thesis
// A document's text at a moment in time, the darlings cut from it, and when snapshots are taken.
// The app calls these versions: a “version” is one the writer named, an “automatic version” any
// other. The code and the files keep the older name, so that libraries go on opening.

import Foundation

struct Snapshot: Identifiable, Codable, Equatable {
    let id: UUID
    let content: String
    let timestamp: Date
    /// nil for automatic snapshots; named snapshots are the writer's own checkpoints.
    var name: String?
    /// What changed in the writer's thinking, in their words (optional).
    var note: String

    var isAutomatic: Bool { name == nil }

    /// The name of the snapshot an import starts with.
    nonisolated static let importedName = "Imported"

    /// What it is called in a sentence: “First draft”, or the automatic version from 3 Dec 2026
    /// at 4:15 PM.
    var reference: String {
        name.map { "“\($0)”" }
            ?? "the automatic version from \(timestamp.formatted(date: .abbreviated, time: .shortened))"
    }

    /// Whether the text has changed since this one, in the words used wherever the app says so.
    func statement(isChanged: Bool) -> String {
        "\(isChanged ? "Changes" : "No changes") since \(reference)"
    }

    init(content: String, name: String? = nil, note: String = "") {
        self.id = UUID()
        self.content = content
        self.timestamp = Date()
        self.name = name
        self.note = note
    }

    private enum CodingKeys: String, CodingKey { case id, content, timestamp, name, note }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        content = try c.decode(String.self, forKey: .content)
        timestamp = try c.decodeIfPresent(Date.self, forKey: .timestamp) ?? Date()
        name = try c.decodeIfPresent(String.self, forKey: .name)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(content, forKey: .content)
        try c.encode(timestamp, forKey: .timestamp)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encode(note, forKey: .note)
    }
}

/// What the writer has typed for their next named snapshot and not saved yet.
struct SnapshotDraft: Codable, Equatable {
    /// nil until they type one; a date and time is suggested.
    var name: String?
    var thinking = ""

    var isEmpty: Bool { name == nil && thinking.isEmpty }
}

/// Text that was cut or rewritten away, kept so nothing the writer wrote is ever lost.
struct Darling: Identifiable, Codable, Equatable {
    let id: UUID
    let text: String
    /// For rewritten sentences, what replaced it.
    let replacedBy: String?
    let cutAt: Date
    /// The `ProseChange.fingerprint` of the change that removed it (to find its reason).
    let fingerprint: String
    /// True for a cut captured the moment it was made (d, c, ⌘X) that hasn't yet been
    /// through a snapshot. At the next snapshot it is confirmed, or dropped if the text is
    /// back in the document (it was moved, or the cut was undone). Absent in older files.
    var pending: Bool?

    var isPending: Bool { pending ?? false }

    init(text: String, replacedBy: String?, fingerprint: String, cutAt: Date = Date(),
         id: UUID = UUID(), pending: Bool? = nil) {
        self.id = id
        self.text = text
        self.replacedBy = replacedBy
        self.cutAt = cutAt
        self.fingerprint = fingerprint
        self.pending = pending
    }
}

// MARK: - When snapshots are taken

enum SnapshotTrigger: String, CaseIterable, Identifiable {
    case pause, interval, manual

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pause: return "When I pause writing"
        case .interval: return "At regular intervals while I write"
        case .manual: return "Never"
        }
    }

    var detail: String {
        switch self {
        case .pause:
            return "An automatic version is kept after a short break in typing, and when you switch documents or quit."
        case .interval:
            return "An automatic version is kept on a fixed schedule while there are new changes, and when you switch documents or quit."
        case .manual:
            return "No automatic versions are kept, so text you cut between the ones you save won't reach Darlings."
        }
    }
}

enum SnapshotSettings {
    static let triggerKey = "snapshot.trigger"
    static let pauseKey = "snapshot.pauseSeconds"
    static let intervalKey = "snapshot.intervalMinutes"
    static let defaultPauseSeconds = 30
    static let defaultIntervalMinutes = 10

    struct Configuration: Equatable {
        var trigger: SnapshotTrigger
        var pauseSeconds: Int
        var intervalMinutes: Int
    }

    static var current: Configuration {
        let defaults = UserDefaults.standard
        let trigger = defaults.string(forKey: triggerKey).flatMap(SnapshotTrigger.init(rawValue:)) ?? .pause
        let pause = defaults.object(forKey: pauseKey) as? Int ?? defaultPauseSeconds
        let interval = defaults.object(forKey: intervalKey) as? Int ?? defaultIntervalMinutes
        return Configuration(trigger: trigger, pauseSeconds: max(5, pause), intervalMinutes: max(1, interval))
    }
}
