import Foundation

// The rules and file handling behind cloud save sync, without any Steam or UI code,
// so scripts/test_save_sync.sh can run them on a Mac.

enum CloudFileDiffStatus: String, Sendable {
    case synced
    case cloudNewer
    case localNewer
    case cloudOnly
    case localOnly
    /// Changed on both sides since the last sync, or never synced and different.
    case conflict
    /// A run in progress that was finished here; the cloud still has the old copy.
    case endedHere
    /// A run in progress that was finished on another device; this device still has the old copy.
    case endedElsewhere
}

enum SaveSyncRules {
    private static let settingsFiles: Set<String> = [
        "stsgameplaysettings", "stssound", "stsinputsettings", "stsinputsettings_controller",
    ]

    static func isCurrentRun(_ path: String) -> Bool {
        let low = path.lowercased()
        return (low.hasPrefix("saves/") || low.hasPrefix("betasaves/")) && low.hasSuffix(".autosave")
    }

    /// Settings stay on each device and are never synced. Other save slots prefix the name with their number ("1_STSSound").
    static func isSettings(_ path: String) -> Bool {
        var name = path.lowercased().split(separator: "/").last.map(String.init) ?? ""
        if let underscore = name.firstIndex(of: "_"), underscore != name.startIndex,
           name[..<underscore].allSatisfy(\.isNumber) {
            name = String(name[name.index(after: underscore)...])
        }
        return settingsFiles.contains(name)
    }

    /// Files that only make sense together: unlocks, stats and runs in progress.
    /// These are the only folders in the game's Steam Cloud rules. Steam refuses to store anything
    /// else (error 42, NoMatch), so run history (runs/) stays on each device.
    static func isProgress(_ path: String) -> Bool {
        let low = path.lowercased()
        return ["preferences/", "betapreferences/", "saves/"].contains(where: low.hasPrefix)
    }

    /// `base` is the content both sides had at the last sync, or nil if this file never synced.
    /// Modified times are not used to choose a side: a phone that was just played
    /// has newer files than a PC with far more progress.
    static func status(path: String, local: Data?, localModified: UInt64, cloud: Data?,
                       cloudDeletedAt: UInt64?, base: Data?) -> CloudFileDiffStatus? {
        switch (local, cloud) {
        case (nil, nil):
            return nil
        case let (l?, c?):
            if l == c { return .synced }
            if let base {
                if l == base { return .cloudNewer }
                if c == base { return .localNewer }
            }
            return .conflict
        case let (nil, c?):
            return isCurrentRun(path) && c == base ? .endedHere : .cloudOnly
        case let (l?, nil):
            guard isCurrentRun(path) else { return .localOnly }
            if let base { return l == base ? .endedElsewhere : .conflict }
            if let cloudDeletedAt, cloudDeletedAt >= localModified { return .endedElsewhere }
            return .localOnly
        }
    }

    struct SmartPlan: Equatable {
        var download: [String] = []
        var upload: [String] = []
        /// Progress changed on both sides, so nothing is transferred until the user picks one.
        var needsChoice = false
    }

    static func smartPlan(_ files: [(path: String, status: CloudFileDiffStatus)]) -> SmartPlan {
        var plan = SmartPlan()
        var progressDown = false, progressUp = false
        for file in files {
            let progress = isProgress(file.path)
            switch file.status {
            case .cloudOnly, .cloudNewer:
                plan.download.append(file.path)
                if progress { progressDown = true }
            case .localOnly, .localNewer:
                plan.upload.append(file.path)
                if progress { progressUp = true }
            case .conflict:
                if progress { plan.needsChoice = true }
            case .synced, .endedHere, .endedElsewhere:
                break
            }
        }
        if progressDown && progressUp { plan.needsChoice = true }
        return plan.needsChoice ? SmartPlan(needsChoice: true) : plan
    }

    /// Oldest folders beyond `keep`, counted separately for copies of the cloud and of this device.
    /// Names start with a timestamp, so they sort by age.
    static func backupsToPrune(_ names: [String], keep: Int, protecting: String?) -> [String] {
        [names.filter(isCloudCopy), names.filter { !isCloudCopy($0) }].flatMap { group in
            group.sorted(by: >).dropFirst(keep).filter { $0 != protecting }
        }
    }

    static func isCloudCopy(_ folderName: String) -> Bool { folderName.contains("_cloud") }
}

/// Downloaded or restored saves wait here and are put in place at the next launch, before the
/// game starts. A running game would otherwise write its old in-memory progress over them.
struct PendingSaves: Codable, Equatable {
    struct File: Codable, Equatable {
        var path: String
        var sha1: Data
        var modifiedAt: UInt64
    }

    var files: [File]
    var deletes: [String] = []
    /// Restoring a backup also removes files the backup doesn't have.
    var replacesProgress = false
    var replacesRunHistory = false
    /// Smart sync only: what the local files held when it compared them. If the game has
    /// changed them since, the download is dropped instead of overwriting the new progress.
    var expectedLocal: [String: Data]?
    var account: UInt32?
    var forgetsSyncHistory = false
    var restoredBackup: String?
}

enum PendingSavesOutcome: Equatable {
    case nothing
    case applied(Int)
    case localChanged
    case failed(String)
}

struct SaveSyncStore {
    struct Problem: Error { var text: String }

    /// Private app storage, not the shared Documents folder.
    var directory: URL
    var sha1: (Data) -> Data

    private var pendingDir: URL { directory.appendingPathComponent("pending", isDirectory: true) }
    private var planURL: URL { pendingDir.appendingPathComponent("plan.json") }
    private func stagedURL(_ index: Int) -> URL { pendingDir.appendingPathComponent("\(index).save") }
    private func baseURL(_ account: UInt32) -> URL { directory.appendingPathComponent("last-sync-\(account).json") }

    init(directory: URL, sha1: @escaping (Data) -> Data) {
        self.directory = directory
        self.sha1 = sha1
    }

    // MARK: Last synced state

    func loadBase(account: UInt32) -> [String: Data] {
        guard let data = try? Data(contentsOf: baseURL(account)) else { return [:] }
        return (try? JSONDecoder().decode([String: Data].self, from: data)) ?? [:]
    }

    func saveBase(_ base: [String: Data], account: UInt32) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(base).write(to: baseURL(account), options: .atomic)
    }

    private func forgetAllBases() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name.hasPrefix("last-sync-") {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    // MARK: Pending saves

    var hasPending: Bool { FileManager.default.fileExists(atPath: planURL.path) }

    func stage(_ plan: PendingSaves, contents: [Data]) throws {
        guard plan.files.count == contents.count else { throw Problem(text: "staged file count mismatch") }
        discardPending()
        do {
            try FileManager.default.createDirectory(at: pendingDir, withIntermediateDirectories: true)
            for (index, data) in contents.enumerated() {
                guard sha1(data) == plan.files[index].sha1 else { throw Problem(text: "checksum mismatch") }
                try data.write(to: stagedURL(index), options: .atomic)
            }
            // Written last: without it the folder is ignored.
            try JSONEncoder().encode(plan).write(to: planURL, options: .atomic)
        } catch {
            discardPending()
            throw error
        }
    }

    func discardPending() {
        try? FileManager.default.removeItem(at: pendingDir)
    }

    /// Puts pending saves in place. Either everything is written or the old files are put back.
    /// `localFiles` lists the syncable files on this device, keyed by lowercase path.
    func applyPending(localFiles: () -> [String: (path: String, sha1: Data)],
                      resolve: (String) throws -> URL,
                      backUp: (_ protecting: String?) throws -> Void) -> PendingSavesOutcome {
        guard hasPending else { return .nothing }
        // Dropped whatever happens, so a bad download can't block every launch.
        defer { discardPending() }
        let fm = FileManager.default
        do {
            let plan = try JSONDecoder().decode(PendingSaves.self, from: Data(contentsOf: planURL))
            var contents: [Data] = []
            for (index, file) in plan.files.enumerated() {
                let data = try Data(contentsOf: stagedURL(index))
                guard sha1(data) == file.sha1 else { throw Problem(text: "checksum mismatch") }
                contents.append(data)
            }
            let staged = Dictionary(plan.files.map { ($0.path.lowercased(), $0.sha1) }, uniquingKeysWith: { $1 })
            let locals = localFiles()

            if let expected = plan.expectedLocal {
                var watched = Set(staged.keys)
                if watched.contains(where: SaveSyncRules.isProgress) {
                    watched.formUnion(locals.keys.filter(SaveSyncRules.isProgress))
                    watched.formUnion(expected.keys.filter(SaveSyncRules.isProgress))
                }
                for key in watched where locals[key]?.sha1 != expected[key] {
                    // Already holding the new content is fine: an earlier launch was cut short.
                    if let now = locals[key]?.sha1, now == staged[key] { continue }
                    return .localChanged
                }
            }

            var removals = plan.deletes
            for (key, file) in locals where staged[key] == nil {
                let replaced = SaveSyncRules.isProgress(key) ? plan.replacesProgress : plan.replacesRunHistory
                if replaced { removals.append(file.path) }
            }

            try backUp(plan.restoredBackup)

            var undo: [(url: URL, old: Data?)] = []
            do {
                for path in removals {
                    let url = try resolve(path)
                    // The game and the app each keep a spare copy that could bring a finished run back.
                    let spares = SaveSyncRules.isCurrentRun(path) ? [".bak", ".backUp"] : []
                    let targets = [url] + spares.map { URL(fileURLWithPath: url.path + $0) }
                    for target in targets where fm.fileExists(atPath: target.path) {
                        undo.append((target, try Data(contentsOf: target)))
                        try fm.removeItem(at: target)
                    }
                }
                for (index, file) in plan.files.enumerated() {
                    let url = try resolve(file.path)
                    undo.append((url, fm.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil))
                    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try contents[index].write(to: url, options: .atomic)
                    if file.modifiedAt > 0 {
                        let date = Date(timeIntervalSince1970: TimeInterval(file.modifiedAt))
                        try? fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
                    }
                }
            } catch {
                for step in undo.reversed() {
                    if let old = step.old {
                        try? old.write(to: step.url, options: .atomic)
                    } else {
                        try? fm.removeItem(at: step.url)
                    }
                }
                throw error
            }

            if plan.forgetsSyncHistory {
                // A restored backup is neither side's latest, so the next sync has to ask.
                forgetAllBases()
            } else if let account = plan.account {
                var base = loadBase(account: account)
                for (key, sha) in staged { base[key] = sha }
                for path in plan.deletes { base[path.lowercased()] = nil }
                try? saveBase(base, account: account)
            }
            return .applied(plan.files.count + plan.deletes.count)
        } catch {
            return .failed((error as? Problem)?.text ?? error.localizedDescription)
        }
    }
}
