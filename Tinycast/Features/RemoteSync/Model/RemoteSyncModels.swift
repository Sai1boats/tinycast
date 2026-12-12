import Foundation

struct RemoteHealthResponse: Codable, Equatable, Sendable {
    var status: String
    var app: String
    var version: String
    var capabilities: Set<String>?
    var tlsCertSHA256: String?
    var caCertSHA256: String?

    enum CodingKeys: String, CodingKey {
        case status, app, version, capabilities
        case tlsCertSHA256 = "tls_cert_sha256", caCertSHA256 = "ca_cert_sha256"
    }
}

struct RemoteNoteSummary: Codable, Sendable {
    var filename: String
    var sha256: String
    var updatedAt: String
    var pinned: Bool
    var deletedAt: String?
    var size: Int
    var preview: String
    var tags: [String]
    var taskDone: Int
    var taskTotal: Int
    var imageCount: Int

    enum CodingKeys: String, CodingKey {
        case filename, sha256, pinned, size, preview, tags
        case updatedAt = "updated_at", deletedAt = "deleted_at"
        case taskDone = "task_done", taskTotal = "task_total", imageCount = "image_count"
    }
}

struct RemoteNotesListResponse: Codable, Sendable {
    var notes: [RemoteNoteSummary]
    var serverTime: String
    enum CodingKeys: String, CodingKey { case notes, serverTime = "server_time" }
}

struct RemoteNoteDocument: Codable, Sendable {
    var filename: String
    var content: String
    var sha256: String
    var updatedAt: String
    var pinned: Bool
    enum CodingKeys: String, CodingKey { case filename, content, sha256, pinned, updatedAt = "updated_at" }
}

struct RemoteNotePutRequest: Codable, Sendable {
    var content: String
    var baseSHA256: String
    var pinned: Bool?
    var renameFrom: String?
    var force = false
    enum CodingKeys: String, CodingKey {
        case content, pinned, force, baseSHA256 = "base_sha256", renameFrom = "rename_from"
    }
}

struct RemoteNoteReceipt: Codable, Sendable {
    var filename: String
    var sha256: String
    var updatedAt: String
    var pinned: Bool
    enum CodingKeys: String, CodingKey { case filename, sha256, pinned, updatedAt = "updated_at" }
}

struct RemoteNoteConflict: Codable, Error, Sendable {
    var serverContent: String
    var serverSHA256: String
    var serverUpdatedAt: String?
    var serverPinned: Bool
    enum CodingKeys: String, CodingKey {
        case serverContent = "server_content", serverSHA256 = "server_sha256"
        case serverUpdatedAt = "server_updated_at", serverPinned = "server_pinned"
    }
}

struct RemoteAssetUploadResponse: Codable, Sendable {
    var path: String
    var sha256: String
    var size: Int
}

struct RemoteTodoItem: Codable, Equatable, Sendable {
    var item: LocalTodo
    var updatedAt: String

    init(_ item: LocalTodo, updatedAt: String) {
        self.item = item
        self.updatedAt = updatedAt
    }

    static let includesPlannedDay = CodingUserInfoKey(rawValue: "includesPlannedDay")!
    static let includesSourceNote = CodingUserInfoKey(rawValue: "includesSourceNote")!

    enum CodingKeys: String, CodingKey { case updatedAt, plannedDay, sourceNote }

    init(from decoder: Decoder) throws {
        item = try LocalTodo(from: decoder)
        updatedAt = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .updatedAt)
    }

    func encode(to encoder: Encoder) throws {
        try item.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(updatedAt, forKey: .updatedAt)
        if encoder.userInfo[Self.includesPlannedDay] as? Bool == true, item.plannedDay == nil {
            try container.encodeNil(forKey: .plannedDay)
        }
        if encoder.userInfo[Self.includesSourceNote] as? Bool == true, item.sourceNote == nil {
            try container.encodeNil(forKey: .sourceNote)
        }
    }
}

struct RemoteTodoBoardResponse: Codable, Equatable, Sendable {
    var projects: [String]
    var items: [RemoteTodoItem]
    var projectColors: [String: String]
    var revision: Int
    var updatedAt: String
    var updatedBy: String
    var deletedIDs: [UUID]

    var board: TodoBoard {
        TodoBoard(
            projects: projects, items: items.map(\.item),
            projectColors: projectColors.isEmpty ? nil : projectColors)
    }

    enum CodingKeys: String, CodingKey {
        case projects, items, projectColors, revision
        case updatedAt = "updated_at", updatedBy = "updated_by", deletedIDs = "deleted_ids"
    }
}

struct RemoteTodoBoardPutRequest: Codable, Sendable {
    var projects: [String]
    var items: [RemoteTodoItem]
    var projectColors: [String: String]?
    var baseRevision: Int
    var updatedBy: String
    var deletedIDs: [UUID]

    enum CodingKeys: String, CodingKey {
        case projects, items, projectColors
        case baseRevision = "base_revision", updatedBy = "updated_by", deletedIDs = "deleted_ids"
    }
}

struct RemotePomodoroState: Codable, Equatable, Sendable {
    var activeTaskID: UUID?
    var activeTaskTitle: String
    var phaseKind: String
    var endsAt: String?
    var remainingSeconds: TimeInterval
    var isRunning: Bool
    var todayCount: Int
    var todayMinutes: Int
    var statsDate: String?
    var timeZone: String?
    var configuration: PomodoroConfiguration?
    var cycleIndex: Int?
    var startedAt: String?
    var elapsedSeconds: TimeInterval?
    var todayFocusSeconds: TimeInterval?
    var statsThrough: String?
    var revision: Int?
    var mutationID: UUID?
    var notifiedForEndsAt: String?
}

struct NoteSyncBaseline: Codable, Equatable, Sendable {
    var sha256: String
    var localSHA256: String
    var pinned: Bool
    var assetPaths: [String: String]?
}

struct RemoteSyncSnapshot: Codable, Equatable, Sendable {
    var noteBaselines: [String: NoteSyncBaseline] = [:]
    var notePinsSynced: Set<String> = []
    var notesDirectory: URL?
    var todoRevision: Int?
    var todoItemTimestamps: [UUID: String] = [:]
    var todoDeletedIDs: [UUID: String] = [:]
    var pendingTodoResponse: RemoteTodoBoardResponse?
    var todoBaseline: TodoBoard?
    var observedBoard: TodoBoard?
    var lastPomodoro: RemotePomodoroState?
    var pendingPomodoro: RemotePomodoroState?
    var lastSyncedAt: Date?
}
