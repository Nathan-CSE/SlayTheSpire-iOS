import Foundation

// Run with scripts/test_save_sync.sh. Not part of the app.

var failures = 0
func check(_ ok: Bool, _ name: String) {
    print(ok ? "  ok    \(name)" : "  FAIL  \(name)")
    if !ok { failures += 1 }
}

func d(_ s: String) -> Data { Data(s.utf8) }
let player = "preferences/STSPlayer", run = "saves/IRONCLAD.autosave"

func status(_ path: String, _ local: String?, _ cloud: String?, base: String? = nil,
            modified: UInt64 = 100, deletedAt: UInt64? = nil) -> CloudFileDiffStatus? {
    SaveSyncRules.status(path: path, local: local.map(d), localModified: modified, cloud: cloud.map(d),
                         cloudDeletedAt: deletedAt, base: base.map(d))
}

print("Which side changed")
check(status(player, "a", "a") == .synced, "same content is synced")
check(status(player, "phone", "pc", modified: 9_999) == .conflict, "never synced and different asks, even if the phone is newer")
check(status(player, "a", "pc", base: "a") == .cloudNewer, "only the cloud changed")
check(status(player, "phone", "a", base: "a") == .localNewer, "only the phone changed")
check(status(player, "phone", "pc", base: "a") == .conflict, "both changed")
check(status(player, nil, "a", base: "a") == .cloudOnly, "a missing profile is downloaded again")
check(status(run, nil, "a", base: "a") == .endedHere, "run finished on the phone stays finished")
check(status(run, nil, "new", base: "a") == .cloudOnly, "a new run on the PC is downloaded")
check(status(run, "a", nil, base: "a") == .endedElsewhere, "run finished on the PC isn't uploaded again")
check(status(run, "a", nil, deletedAt: 200) == .endedElsewhere, "same, without sync history")
check(status(run, "new", nil, deletedAt: 50) == .localOnly, "a run started after the cloud deletion is new")
check(status(run, "new", nil, base: "a") == .conflict, "continued on the phone, finished on the PC")

print("Smart sync plan")
func plan(_ files: [(String, CloudFileDiffStatus)]) -> SaveSyncRules.SmartPlan {
    SaveSyncRules.smartPlan(files.map { (path: $0.0, status: $0.1) })
}
let history = "runs/IRONCLAD/1.run"
check(plan([(player, .conflict), (run, .localOnly)]) == .init(needsChoice: true), "a conflict stops everything")
check(plan([(player, .cloudNewer), (run, .localNewer)]) == .init(needsChoice: true), "progress is never mixed from both sides")
check(plan([(run, .endedHere), (run, .endedElsewhere)]) == .init(), "finished runs are left alone")
for name in ["STSGameplaySettings", "STSSound", "STSInputSettings", "STSInputSettings_Controller"] {
    check(SaveSyncRules.isSettings("preferences/" + name), "\(name) is a setting and stays on the device")
}
for name in ["STSPlayer", "STSDataTheSilent", "STSSaveSlots", "STSSeenCards", "STSAchievements", "STSUnlocks"] {
    check(!SaveSyncRules.isSettings("preferences/" + name), "\(name) is progress and still syncs")
}
check(SaveSyncRules.isSettings("preferences/1_STSInputSettings_Controller"), "settings are recognised in other save slots")
check(!SaveSyncRules.isSettings("preferences/1_STSPlayer"), "progress in other save slots isn't settings")

for path in [player, run, "betaPreferences/STSPlayer"] {
    check(SaveSyncRules.isProgress(path), "\(path) is in Steam's cloud rules")
}
for path in [history, "betaSaves/IRONCLAD.autosave"] {
    check(!SaveSyncRules.isProgress(path), "\(path) isn't, so it's never uploaded")
}

print("Backup rotation")
let names = (1...9).map { "2026122\($0)_100000" } + ["20261201_100000_cloud"]
check(SaveSyncRules.backupsToPrune(names, keep: 8, protecting: nil) == ["20261221_100000"], "only the oldest goes; cloud copies are counted separately")
check(SaveSyncRules.backupsToPrune(names, keep: 8, protecting: "20261221_100000").isEmpty, "the backup being restored is kept")

// MARK: Applying saves

let fm = FileManager.default
let sandbox = fm.temporaryDirectory.appendingPathComponent("sts1-sync-test-\(UUID().uuidString)")
defer { try? fm.removeItem(at: sandbox) }

final class Device {
    let docs: URL
    let store: SaveSyncStore
    var backups = 0
    var backupFails = false
    var failOn: String?

    init(_ files: [String: String]) {
        let root = sandbox.appendingPathComponent(UUID().uuidString)
        docs = root.appendingPathComponent("docs")
        store = SaveSyncStore(directory: root.appendingPathComponent("private")) { $0 }
        for (path, text) in files { write(path, text) }
    }
    func write(_ path: String, _ text: String) {
        let url = docs.appendingPathComponent(path)
        try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! d(text).write(to: url)
    }
    func read(_ path: String) -> String? {
        (try? Data(contentsOf: docs.appendingPathComponent(path))).map { String(decoding: $0, as: UTF8.self) }
    }
    func locals() -> [String: (path: String, sha1: Data)] {
        var found: [String: (path: String, sha1: Data)] = [:]
        for path in fm.enumerator(atPath: docs.path)?.compactMap({ $0 as? String }) ?? []
        where !path.hasSuffix(".bak") && !path.hasSuffix(".backUp") {
            if let text = read(path) { found[path.lowercased()] = (path, d(text)) }
        }
        return found
    }
    func stage(_ files: [String: String], _ change: (inout PendingSaves) -> Void = { _ in }) {
        let sorted = files.sorted { $0.key < $1.key }
        var plan = PendingSaves(files: sorted.map { .init(path: $0.key, sha1: d($0.value), modifiedAt: 1_000) })
        plan.account = 7
        change(&plan)
        try! store.stage(plan, contents: sorted.map { d($0.value) })
    }
    func launch() -> PendingSavesOutcome {
        store.applyPending(localFiles: locals, resolve: { path in
            if path == self.failOn { throw SaveSyncStore.Problem(text: "disk") }
            return self.docs.appendingPathComponent(path)
        }, backUp: { _ in
            if self.backupFails { throw SaveSyncStore.Problem(text: "backup") }
            self.backups += 1
        })
    }
}

print("Applying saves at launch")
do {
    let phone = Device([player: "old", run: "old run"])
    check(phone.launch() == .nothing && phone.backups == 0, "nothing pending does nothing")
    phone.stage([player: "pc"]) { $0.deletes = [run] }
    phone.write(run + ".bak", "old run"); phone.write(run + ".backUp", "old run")
    check(phone.read(player) == "old", "a pull doesn't touch files while the game runs")
    phone.write(player, "game wrote this after the pull")
    check(phone.launch() == .applied(2) && phone.read(player) == "pc", "the pull wins at the next launch")
    check(phone.backups == 1, "after a backup")
    check(phone.read(run) == nil && phone.read(run + ".bak") == nil && phone.read(run + ".backUp") == nil, "a finished run is removed with its spare copies")
    check(phone.store.loadBase(account: 7) == [player.lowercased(): d("pc")], "the synced state is remembered")
    check(phone.launch() == .nothing, "it only happens once")
}
do {
    let phone = Device([player: "old"])
    let compared = [player.lowercased(): d("old")]
    phone.stage([player: "pc"]) { $0.expectedLocal = compared }
    check(phone.launch() == .applied(1), "smart sync applies when nothing changed")
    phone.write(player, "old")
    phone.stage([player: "pc"]) { $0.expectedLocal = compared }
    phone.write(run, "started a run afterwards")
    check(phone.launch() == .localChanged && phone.read(player) == "old", "smart sync is dropped if you kept playing")
    check(!phone.store.hasPending, "and doesn't come back")
}
do {
    let phone = Device([player: "old", run: "old run"])
    phone.backupFails = true
    phone.stage([player: "pc"])
    check(phone.launch() == .failed("backup") && phone.read(player) == "old", "no backup, no overwrite")
    phone.backupFails = false
    phone.failOn = "preferences/STSUnlocks"
    phone.stage([player: "pc", "preferences/STSUnlocks": "pc"]) { $0.deletes = [run] }
    check(phone.launch() == .failed("disk") && phone.read(player) == "old" && phone.read(run) == "old run", "a failure halfway puts every old file back")
}
do {
    let phone = Device([player: "now", run: "now", history: "kept"])
    try! phone.store.saveBase([player.lowercased(): d("x")], account: 7)
    phone.stage([player: "backup"]) { $0.replacesProgress = true; $0.forgetsSyncHistory = true }
    check(phone.launch() == .applied(1) && phone.read(player) == "backup" && phone.read(run) == nil, "restoring replaces all progress")
    check(phone.read(history) == "kept", "and keeps run history when restoring a cloud copy")
    check(phone.store.loadBase(account: 7).isEmpty, "the next sync asks which side to keep")
}
do {
    let phone = Device([player: "old"])
    phone.stage([player: "pc"])
    let staged = phone.store.directory.appendingPathComponent("pending/0.save")
    try! d("damaged").write(to: staged)
    check(phone.launch() == .failed("checksum mismatch") && phone.read(player) == "old", "a damaged download is never used")
}

print(failures == 0 ? "All save sync tests passed" : "\(failures) failed")
if failures > 0 { try? fm.removeItem(at: sandbox); exit(1) }
