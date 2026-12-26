import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - C Exports for StS1-iOS Host & Java JNI

@_cdecl("sts1_sync_workshop_mods")
public func sts1_sync_workshop_mods() -> Int32 {
    StS1Workshop.syncAtStartup()
    return 0
}

@_cdecl("sts1_open_workshop_ui")
public func sts1_open_workshop_ui(_ initialTab: Int32) -> Int32 {
    DispatchQueue.main.async {
        StS1WorkshopPresenter.present(initialTab: Int(initialTab))
    }
    return 0
}

@MainActor
enum StS1WorkshopPresenter {
    private static weak var activeController: UIViewController?

    static func present(initialTab: Int) {
        if activeController?.presentingViewController != nil {
            return
        }
        guard let presenter = topViewController() else {
            SteamLog.event("[sts1-workshop] could not find active UIViewController to present Mod Hub")
            return
        }

        let rootView = StS1ModHubRootView(initialTab: initialTab) {
            StS1OverlayHost.shared.workshopModalActive = false
            sts1_set_workshop_paused(0)
            activeController?.dismiss(animated: true) {
                StS1OverlayHost.shared.scheduleAutoHideIfNeeded()
            }
            activeController = nil
        }
        let host = StS1LandscapeHostingController(rootView: rootView)
        host.modalPresentationStyle = .fullScreen
        activeController = host
        StS1OverlayHost.shared.workshopModalActive = true
        sts1_set_workshop_paused(1)
        presenter.present(host, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        if let overlayTop = StS1OverlayHost.shared.rootPresenterController {
            return overlayTop
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

private final class StS1LandscapeHostingController<Content: View>: UIHostingController<Content> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .landscape
    }
    override var prefersStatusBarHidden: Bool { true }
}

// MARK: - Root Hub (Tab 0: Mod Manager, Tab 1: Steam Workshop, Tab 2: Steam Cloud Saves)

private enum HubTab: Int {
    case mods = 0
    case workshop = 1
    case cloudSaves = 2
}

private enum WorkshopRoute: Hashable {
    case browse
    case details(SteamWorkshopItem)
}

struct StS1ModHubRootView: View {
    let close: () -> Void
    @State private var tab: HubTab
    @State private var path: [WorkshopRoute] = []
    @ObservedObject private var modManager = StS1ModManagerModel.shared
    @ObservedObject private var steam = StS1SteamAccount.shared
    @ObservedObject private var workshop = StS1WorkshopModel.shared
    @ObservedObject private var cloudSync = StS1CloudSyncModel.shared

    init(initialTab: Int, close: @escaping () -> Void) {
        self.close = close
        switch initialTab {
        case 1: _tab = State(initialValue: .workshop)
        case 2: _tab = State(initialValue: .cloudSaves)
        default: _tab = State(initialValue: .mods)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                headerBar
                if cloudSync.hasPendingRestart || modManager.hasPendingRestart {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.clockwise.circle.fill")
                        Text(cloudSync.hasPendingRestart
                             ? L("Saves are ready to load. Fully quit and reopen the game now. Anything you play before that isn't kept.")
                             : L("Mod changes saved. They take effect after you fully quit and restart the game."))
                            .font(.footnote.weight(.medium))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.orange.opacity(0.22))
                    .foregroundStyle(.orange)
                }
                if let banner = modManager.statusBanner {
                    HStack {
                        Text(banner).font(.footnote)
                        Spacer()
                        Button(L("Got it")) { modManager.statusBanner = nil }.font(.footnote.bold())
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.18))
                }
                Group {
                    switch tab {
                    case .mods:
                        StS1ModManagerTabView(
                            openWorkshop: { tab = .workshop },
                            openWorkshopItem: { wid, title in
                                let target = workshop.cachedItem(id: wid)
                                    ?? SteamWorkshopItem(id: wid, appID: StS1Workshop.appID, title: title)
                                path.append(.details(target))
                            }
                        )
                    case .workshop:
                        StS1WorkshopTabView(openDetails: { item in
                            path.append(.details(item))
                        })
                    case .cloudSaves:
                        StS1CloudSyncTabView()
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: WorkshopRoute.self) { route in
                switch route {
                case .browse:
                    subPage(L("Browse Steam Workshop")) {
                        StS1WorkshopBrowseView()
                    }
                case .details(let item):
                    subPage(L("Mod details")) {
                        StS1WorkshopDetailsView(item: item, openDetails: { next in
                            path.append(.details(next))
                        })
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .onAppear {
            sts1_set_workshop_paused(1)
            modManager.reload()
            cloudSync.reloadLocalOnly()
        }
        .onDisappear {
            sts1_set_workshop_paused(0)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            Button(action: close) {
                Label(L("Back to game"), systemImage: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Picker(L("Tab"), selection: $tab) {
                Text(L("Mods (%@)", modManager.mods.count)).tag(HubTab.mods)
                Text(L("Workshop")).tag(HubTab.workshop)
                Text(L("Steam Cloud saves")).tag(HubTab.cloudSaves)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 440)

            Spacer()

            Button {
                modManager.reload()
                if tab == .workshop {
                    if steam.workshopReady {
                        Task { await workshop.refresh() }
                    } else if steam.signedIn {
                        Task {
                            await steam.authorizeSlayTheSpire1()
                            if steam.workshopReady {
                                await workshop.refresh()
                            }
                        }
                    }
                } else if tab == .cloudSaves {
                    if steam.workshopReady {
                        Task { await cloudSync.refresh() }
                    } else if steam.signedIn {
                        Task {
                            await steam.authorizeSlayTheSpire1()
                            if steam.workshopReady {
                                await cloudSync.refresh()
                            }
                        }
                    } else {
                        cloudSync.reloadLocalOnly()
                    }
                } else if tab == .mods {
                    workshop.resetPreviewFetchAttempts()
                    let ids = modManager.mods.compactMap(\.workshopID)
                    if !ids.isEmpty {
                        Task { await workshop.ensurePreviewURLs(for: ids) }
                    }
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(minWidth: 36, minHeight: 36)
            }
            .buttonStyle(.plain)
            .disabled(tab == .cloudSaves && cloudSync.isBusy)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func subPage<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    if !path.isEmpty { path.removeLast() }
                } label: {
                    Label(L("Back"), systemImage: "chevron.left")
                        .padding(.horizontal, 10)
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Text(title).font(.headline)
                Spacer()
            }
            .padding(.horizontal, 8)
            .background(.bar)
            content()
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: - Tab 1: Mod Manager & Auto-Compat Diagnostics

private enum ModListGroupingMode: String, CaseIterable, Identifiable {
    case categorized = "categorized"
    case unified = "unified"
    var id: String { rawValue }
}

private struct StS1ModManagerTabView: View {
    let openWorkshop: () -> Void
    let openWorkshopItem: (UInt64, String) -> Void
    @ObservedObject private var manager = StS1ModManagerModel.shared
    @ObservedObject private var steam = StS1SteamAccount.shared
    @ObservedObject private var workshop = StS1WorkshopModel.shared
    @AppStorage("sts1ModListGroupingMode") private var groupingModeRaw = ModListGroupingMode.categorized.rawValue
    @State private var search = ""
    @State private var expandedModId: String?
    @State private var showFileImporter = false
    @State private var importError: String?

    private var groupingMode: ModListGroupingMode {
        ModListGroupingMode(rawValue: groupingModeRaw) ?? .categorized
    }

    private var workshopIDsKey: String {
        manager.mods.compactMap(\.workshopID).sorted().map(String.init).joined(separator: ",")
    }

    private var filteredMods: [DiscoveredMod] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return manager.mods }
        let extractedID = StS1WorkshopModel.extractWorkshopIDQuery(search)
        return manager.mods.filter { mod in
            mod.name.lowercased().contains(q)
                || mod.id.lowercased().contains(q)
                || mod.author.lowercased().contains(q)
                || (mod.workshopID.map { String($0).contains(q) } ?? false)
                || (extractedID != nil && mod.workshopID == extractedID)
        }
    }

    private var workshopMods: [DiscoveredMod] {
        filteredMods.filter { $0.isRecognizedWorkshop }
    }

    private var nonWorkshopMods: [DiscoveredMod] {
        filteredMods.filter { !$0.isRecognizedWorkshop }
    }

    var body: some View {
        List {
            Section(L("Auto-compat and Workshop settings")) {
                Toggle(L("Auto-adapt older mods and apply iOS fixes"), isOn: Binding(
                    get: { manager.control.autoCompatEnabled },
                    set: { manager.setAutoCompat($0) }
                ))
                Toggle(L("Load Steam Workshop mods"), isOn: Binding(
                    get: { manager.control.workshopEnabled },
                    set: { manager.setWorkshopEnabled($0) }
                ))
                HStack(spacing: 8) {
                    Button {
                        showFileImporter = true
                    } label: {
                        StS1ButtonLabel(L("Import local mod"), systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    Button {
                        manager.clearCompatCache()
                    } label: {
                        StS1ButtonLabel(L("Clear compat cache"), systemImage: "wand.and.stars")
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button(action: openWorkshop) {
                        StS1ButtonLabel(L("Workshop"), systemImage: "square.stack.3d.up")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.data, .archive, .zip],
                allowsMultipleSelection: true
            ) { res in
                switch res {
                case .success(let urls):
                    for u in urls {
                        do { _ = try manager.importModFile(at: u) }
                        catch { importError = error.localizedDescription }
                    }
                case .failure(let err):
                    importError = err.localizedDescription
                }
            }
            .alert(L("Mod import failed"), isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                Button(L("OK"), role: .cancel) { importError = nil }
            } message: {
                Text(importError ?? "")
            }

            if !manager.control.quarantined.isEmpty {
                Section(L("Crash sentinel quarantine (prevents crashes on launch)")) {
                    ForEach(Array(manager.control.quarantined.keys.sorted()), id: \.self) { modId in
                        if let info = manager.control.quarantined[modId] {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Label(modId, systemImage: "exclamationmark.octagon.fill")
                                        .font(.headline)
                                        .foregroundStyle(.red)
                                    Spacer()
                                    Button(L("Release")) { manager.clearQuarantine(modId) }
                                        .buttonStyle(.bordered)
                                }
                                Text(info.reason)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }

            Section {
                TextField(L("Search by mod name, ID or Workshop ID"), text: $search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                HStack(spacing: 10) {
                    Text(L("List grouping"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker(L("List grouping"), selection: $groupingModeRaw) {
                        Text(L("By source")).tag(ModListGroupingMode.categorized.rawValue)
                        Text(L("All together")).tag(ModListGroupingMode.unified.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 220)
                }
            } header: {
                Text(L("Installed mods (%@) · game version %@", filteredMods.count, manager.report.gameVersion))
            }

            if groupingMode == .categorized {
                Section(L("Workshop mods (%@)", workshopMods.count)) {
                    if workshopMods.isEmpty {
                        Text(search.isEmpty
                             ? L("No Steam Workshop mods found yet. Subscribe to and download them in the Workshop tab.")
                             : L("No matching Workshop mods."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(workshopMods) { mod in
                            modRow(mod)
                        }
                    }
                }

                Section(L("Non-Workshop mods (%@)", nonWorkshopMods.count)) {
                    if nonWorkshopMods.isEmpty {
                        Text(search.isEmpty
                             ? L("No non-Workshop (manually imported) mods found yet.")
                             : L("No matching non-Workshop mods."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(nonWorkshopMods) { mod in
                            modRow(mod)
                        }
                    }
                }
            } else {
                Section(L("All mods (%@)", filteredMods.count)) {
                    if filteredMods.isEmpty {
                        Text(manager.mods.isEmpty
                             ? L("No mods found yet. Download them from the Steam Workshop, or put unzipped mods in Documents/mods.")
                             : L("No matching mods."))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredMods) { mod in
                            modRow(mod)
                        }
                    }
                }
            }
        }
        .task(id: "\(workshopIDsKey)-\(steam.workshopReady)") {
            let ids = manager.mods.compactMap(\.workshopID)
            if !ids.isEmpty {
                await workshop.ensurePreviewURLs(for: ids)
            }
        }
    }

    private func modRow(_ mod: DiscoveredMod) -> some View {
        let diag = manager.compatInfo(for: mod.id)
        let quarantined = manager.control.quarantined[mod.id] != nil
        let isExpanded = expandedModId == mod.id
        let remotePreview = mod.workshopID.flatMap { workshop.previewURL(for: $0) }

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                StS1ModThumbnail(mod: mod, remoteURL: remotePreview)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(mod.name).font(.body.weight(.semibold))
                        sourceBadge(
                            mod.isRecognizedWorkshop ? L("Workshop mod") : L("Non-Workshop mod"),
                            color: mod.isRecognizedWorkshop ? .blue : .gray
                        )
                        if let diag {
                            statusBadge(diag.status)
                        }
                    }
                    HStack(spacing: 8) {
                        Text(mod.id).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        if let wid = mod.workshopID {
                            Text(L("Workshop ID: %@", wid))
                                .font(.caption2.monospaced().weight(.medium))
                                .foregroundStyle(.cyan)
                        } else {
                            Text(L("Workshop ID: unknown"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 8) {
                        if !mod.version.isEmpty {
                            Text("v\(mod.version)").font(.caption2).foregroundStyle(.secondary)
                        }
                        if !mod.minGameVersion.isEmpty {
                            Text(L("Requires game %@", mod.minGameVersion)).font(.caption2).foregroundStyle(.secondary)
                        }
                        if mod.hasJar { Text("JAR").font(.caption2.bold()).foregroundStyle(.teal) }
                        if !mod.dependencies.isEmpty {
                            Text(L("Dependencies: %@", mod.dependencies.joined(separator: ", ")))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let diag, !diag.summary.isEmpty {
                        Text(diag.summary)
                            .font(.caption)
                            .foregroundStyle(diag.status == "failed" || diag.status == "quarantined" ? .red : .secondary)
                    }
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { manager.isEnabled(mod.id) },
                    set: { manager.setEnabled(mod.id, enabled: $0) }
                ))
                .labelsHidden()
                .disabled(quarantined)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                expandedModId = isExpanded ? nil : mod.id
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    if let wid = mod.workshopID {
                        HStack(spacing: 10) {
                            Button {
                                UIPasteboard.general.string = String(wid)
                                manager.statusBanner = L("Copied Workshop ID: %@", wid)
                            } label: {
                                Label(L("Copy Workshop ID (%@)", wid), systemImage: "doc.on.doc")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)

                            Button {
                                openWorkshopItem(wid, mod.name)
                            } label: {
                                Label(L("View in Workshop"), systemImage: "arrow.up.right.square")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!steam.workshopReady)
                        }
                    }
                    if !mod.author.isEmpty {
                        Text(L("Author: %@", mod.author)).font(.caption).foregroundStyle(.secondary)
                    }
                    if !mod.description.isEmpty {
                        Text(mod.description).font(.caption).foregroundStyle(.secondary).lineLimit(4)
                    }
                    if let diag {
                        ForEach(diag.actions, id: \.self) { action in
                            Label(action, systemImage: "checkmark.seal.fill")
                                .font(.caption)
                                .foregroundStyle(.teal)
                        }
                        ForEach(diag.warnings, id: \.self) { warn in
                            Label(warn, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        ForEach(diag.errors, id: \.self) { err in
                            Label(err, systemImage: "xmark.octagon.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 3)
    }

    private func sourceBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.22), in: Capsule())
            .foregroundStyle(color)
    }

    private func statusBadge(_ status: String) -> some View {
        let (label, color): (String, Color) = {
            switch status {
            case "loaded": return (L("Loaded"), .green)
            case "adapted": return (L("Auto-adapted"), .teal)
            case "warning": return (L("Compat warning"), .orange)
            case "quarantined": return (L("Quarantined after crash"), .red)
            case "failed": return (L("Failed to load"), .red)
            case "disabled": return (L("Disabled"), .gray)
            default: return (L("Checked at next launch"), .secondary)
            }
        }()
        return sourceBadge(label, color: color)
    }
}

private struct StS1ModThumbnail: View {
    let mod: DiscoveredMod
    let remoteURL: URL?

    var body: some View {
        Group {
            if let remoteURL {
                AsyncImage(url: remoteURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        localOrPlaceholder
                    case .empty:
                        localOrPlaceholder
                    @unknown default:
                        localOrPlaceholder
                    }
                }
            } else {
                localOrPlaceholder
            }
        }
        .frame(width: 54, height: 54)
        .background(Color(uiColor: .tertiarySystemFill))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.white.opacity(0.08), lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private var localOrPlaceholder: some View {
        if let path = mod.localIconPath, let uiImage = UIImage(contentsOfFile: path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                LinearGradient(
                    colors: mod.isRecognizedWorkshop
                        ? [Color.blue.opacity(0.28), Color.cyan.opacity(0.14)]
                        : [Color.purple.opacity(0.25), Color.teal.opacity(0.14)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: mod.isRecognizedWorkshop ? "square.stack.3d.up.fill" : "puzzlepiece.extension.fill")
                    .font(.title3)
                    .foregroundStyle(mod.isRecognizedWorkshop ? Color.cyan : Color.purple)
            }
        }
    }
}

// MARK: - Tab 2: Steam Workshop (Gated by AppID 646570 Ownership)

private struct StS1WorkshopTabView: View {
    let openDetails: (SteamWorkshopItem) -> Void
    @ObservedObject private var steam = StS1SteamAccount.shared
    @ObservedObject private var workshop = StS1WorkshopModel.shared
    @State private var showSignIn = false
    @State private var quickIDInput = ""
    @State private var lookingUpID = false
    @State private var quickIDError: String?

    var body: some View {
        Form {
            Section {
                if steam.signedIn {
                    if let name = SteamSignIn.accountName {
                        LabeledContent(L("Steam account"), value: name)
                    }
                    if steam.checkingLicense {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(L("Checking your Slay the Spire licence with Steam…"))
                        }
                    } else if steam.workshopReady {
                        Label(L("Slay the Spire licence verified"), systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button(L("Verify Slay the Spire licence")) {
                            Task { await steam.authorizeSlayTheSpire1() }
                        }
                    }
                    Button(L("Sign out of Steam"), role: .destructive) {
                        SteamSignInModel.shared.signOut()
                    }
                } else {
                    Button {
                        showSignIn = true
                    } label: {
                        Label(L("Sign in to Steam"), systemImage: "person.badge.key.fill")
                    }
                }
                if let err = steam.licenseError {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text(L("Licence check"))
            } footer: {
                Text(L("Only Steam accounts that own Slay the Spire (AppID 646570) can browse, subscribe to and download Workshop mods."))
            }

            if steam.workshopReady {
                Section(L("Workshop")) {
                    NavigationLink(value: WorkshopRoute.browse) {
                        Label(L("Browse and search the Workshop (by mod ID too)"), systemImage: "magnifyingglass")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            TextField(L("Enter a Workshop ID or paste a Workshop link"), text: $quickIDInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.search)
                                .onSubmit { Task { await submitQuickIDLookup() } }
                            if lookingUpID {
                                ProgressView()
                            } else {
                                Button(L("Find by ID")) {
                                    Task { await submitQuickIDLookup() }
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(quickIDInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                        if let quickIDError {
                            Text(quickIDError)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                    let pending = workshop.pending
                    if !pending.isEmpty {
                        Button {
                            workshop.downloadAll()
                        } label: {
                            Label(L("Download/update all subscriptions (%@)", pending.count), systemImage: "arrow.down.circle.fill")
                        }
                    }
                    if let url = URL(string: "https://steamcommunity.com/app/646570/workshop/") {
                        Link(destination: url) {
                            Label(L("Open Workshop in Safari"), systemImage: "safari")
                        }
                    }
                }

                Section {
                    if workshop.loading && workshop.subscribed == nil {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(L("Loading subscriptions…"))
                        }
                    } else if let subscribed = workshop.subscribed {
                        if subscribed.isEmpty {
                            Text(L("No subscribed mods yet. Tap “Browse and search the Workshop” above to add some."))
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(subscribed) { item in
                                workshopRow(item, subscribed: true)
                            }
                        }
                    }
                } header: {
                    Text(workshop.subscribed.map { L("Subscribed mods (%@)", $0.count) } ?? L("Subscribed mods"))
                }

                if !workshop.unsubscribedInstalled.isEmpty {
                    Section(L("Kept on device, not subscribed")) {
                        ForEach(workshop.unsubscribedInstalled) { item in
                            workshopRow(item, subscribed: false)
                        }
                    }
                }
            }
        }
        .task(id: "\(steam.signedIn)-\(SteamSignIn.accountName ?? "")") {
            guard steam.signedIn else { return }
            if !steam.workshopReady {
                await steam.authorizeSlayTheSpire1()
            }
            if steam.workshopReady {
                await workshop.refresh()
            }
        }
        .sheet(isPresented: $showSignIn) {
            SteamSignInView()
        }
        .alert(L("Steam Workshop"), isPresented: Binding(
            get: { workshop.error != nil },
            set: { if !$0 { workshop.error = nil } }
        )) {
            Button(L("OK"), role: .cancel) { workshop.error = nil }
        } message: {
            Text(workshop.error ?? "")
        }
    }

    private func workshopRow(_ item: SteamWorkshopItem, subscribed: Bool) -> some View {
        let onDisk = workshop.isOnDisk(item)
        let job = workshop.jobs[item.id]
        return NavigationLink(value: WorkshopRoute.details(item)) {
            StS1WorkshopItemRow(item: item)
        }
        .swipeActions(edge: .trailing) {
            if subscribed {
                Button(L("Unsubscribe and delete"), role: .destructive) {
                    Task { await workshop.unsubscribe(item, remove: true) }
                }
            } else if onDisk {
                Button(L("Delete files"), role: .destructive) {
                    Task { await workshop.remove(item) }
                }
            }
        }
        .swipeActions(edge: .leading) {
            if job == nil, item.downloadable, !onDisk || workshop.record.needsUpdate(item) {
                Button(onDisk ? L("Update") : L("Download")) { workshop.download(item) }
                    .tint(.accentColor)
            }
        }
        .contextMenu {
            if job == nil, item.downloadable {
                Button { workshop.download(item) } label: {
                    Label(onDisk ? (workshop.record.needsUpdate(item) ? L("Update") : L("Download again")) : L("Download"), systemImage: "arrow.down.circle")
                }
            }
            if job != nil {
                Button { workshop.cancel(item.id) } label: { Label(L("Stop download"), systemImage: "stop.circle") }
            }
            if subscribed {
                Button(role: .destructive) {
                    Task { await workshop.unsubscribe(item, remove: true) }
                } label: { Label(L("Unsubscribe and delete"), systemImage: "minus.circle") }
            } else {
                Button {
                    Task { await workshop.subscribe(item) }
                } label: { Label(L("Subscribe again"), systemImage: "plus.circle") }
                if onDisk {
                    Button(role: .destructive) {
                        Task { await workshop.remove(item) }
                    } label: { Label(L("Delete local files"), systemImage: "trash") }
                }
            }
        }
    }

    private func submitQuickIDLookup() async {
        guard !lookingUpID else { return }
        guard let wid = StS1WorkshopModel.extractWorkshopIDQuery(quickIDInput) else {
            quickIDError = L("Enter a 6–14 digit Workshop ID (e.g. 3737335127), or paste a Steam Workshop link containing ?id=.")
            return
        }
        lookingUpID = true
        quickIDError = nil
        defer { lookingUpID = false }
        do {
            switch try await workshop.lookupByID(wid) {
            case .found(let item):
                quickIDInput = ""
                openDetails(item)
            case .wrongApp(let appID, let title):
                quickIDError = L("Workshop ID %@ (“%@”) belongs to another game (AppID %@), not Slay the Spire.", wid, title, appID)
            case .notFound:
                quickIDError = L("No mod found with Workshop ID %@ (it may have been deleted or made private, or the ID is wrong).", wid)
            }
        } catch is CancellationError {
        } catch {
            quickIDError = (error as? LocalizedError)?.errorDescription ?? SteamSignIn.message(error)
        }
    }
}

// MARK: - Workshop Browse & Details Views (Adaptive for iPhone & iPad)

private func formatBytes(_ bytes: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
}

private func formatCompactCount(_ value: Int) -> String {
    if value < 10_000 {
        return "\(value)"
    }
    // Chinese counts in 万 (10,000); other languages use K and M.
    let (unit, suffix): (Double, String) = StS1UILanguage.isChinese
        ? (10_000, "万")
        : (value >= 1_000_000 ? (1_000_000, "M") : (1_000, "K"))
    let scaled = Double(value) / unit
    if scaled >= 100 {
        return "\(Int(scaled.rounded()))\(suffix)"
    }
    let formatted = String(format: "%.1f", scaled)
    return (formatted.hasSuffix(".0") ? String(formatted.dropLast(2)) : formatted) + suffix
}

private enum WorkshopDateFormatters {
    static let day: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    static let comment: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df
    }()
}

private func formatDateShort(_ unixSeconds: UInt32) -> String? {
    guard unixSeconds > 0 else { return nil }
    return WorkshopDateFormatters.day.string(from: Date(timeIntervalSince1970: TimeInterval(unixSeconds)))
}

private func formatCommentTime(timestamp: UInt32?, fallback: String) -> String {
    if let ts = timestamp, ts > 0 {
        return WorkshopDateFormatters.comment.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }
    return fallback
}

private struct StS1WorkshopItemRow: View {
    let item: SteamWorkshopItem
    @ObservedObject private var workshop = StS1WorkshopModel.shared

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AsyncImage(url: item.normalizedPreviewURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "square.stack.3d.up").foregroundStyle(.secondary)
            }
            .frame(width: 56, height: 56)
            .background(Color(uiColor: .tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.body).lineLimit(2)
                HStack(spacing: 8) {
                    Text(L("Workshop ID: %@", item.id))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                    if let comments = item.publicCommentCount {
                        Label(L("%@ comments", formatCompactCount(comments)), systemImage: "bubble.left")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if item.hasHighNegativeRatio {
                        Label(L("Mostly negative reviews"), systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                }
                StS1WorkshopItemStatus(item: item)
                if !item.summary.isEmpty {
                    Text(item.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct StS1WorkshopSubscribedBadge: View {
    let text: String
    var color: Color = .green

    var body: some View {
        Label(text, systemImage: "checkmark.circle.fill")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.20), in: Capsule())
            .foregroundStyle(color)
    }
}

private struct StS1WorkshopItemStatus: View {
    let item: SteamWorkshopItem
    @ObservedObject private var workshop = StS1WorkshopModel.shared

    var body: some View {
        switch workshop.jobs[item.id] {
        case .queued:
            Text(L("Queued for download…")).font(.caption).foregroundStyle(.secondary)
        case .active(let progress):
            VStack(alignment: .leading, spacing: 2) {
                ProgressView(value: progress.fraction)
                Text(progress.totalBytes > 0
                     ? "\(Int(progress.fraction * 100))% · \(formatBytes(progress.totalBytes))"
                     : L("Preparing download…"))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        case .failed(let message):
            Text(message).font(.caption).foregroundStyle(.orange)
        case nil:
            statusLine
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        if item.isCollection {
            Text(L("Collection: open it to see the mods inside")).font(.caption).foregroundStyle(.secondary)
        } else if item.banned {
            Text(L("Removed from Steam")).font(.caption).foregroundStyle(.orange)
        } else if !item.isContent {
            Text(L("Not a mod")).font(.caption).foregroundStyle(.secondary)
        } else if workshop.isSubscribed(item) && workshop.isOnDisk(item) {
            let size = workshop.record.entries[item.id]?.size ?? 0
            let needsUpd = workshop.record.needsUpdate(item)
            let suffix = size > 0 ? " · \(formatBytes(size))" : ""
            Label(
                needsUpd ? L("Subscribed · installed%@ · update available", suffix) : L("Subscribed · installed%@", suffix),
                systemImage: "checkmark.circle.fill"
            )
            .font(.caption.weight(.medium))
            .foregroundStyle(needsUpd ? .orange : .green)
        } else if workshop.isSubscribed(item) {
            let suffix = item.fileSize > 0 ? " · \(formatBytes(item.fileSize))" : ""
            Label(L("Subscribed · not downloaded%@", suffix), systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)
        } else if workshop.isOnDisk(item) {
            let size = workshop.record.entries[item.id]?.size ?? 0
            let suffix = size > 0 ? " · \(formatBytes(size))" : ""
            Text(L("Kept on device (not subscribed)%@", suffix)).font(.caption).foregroundStyle(.secondary)
        } else {
            Text(item.fileSize > 0 ? L("Not subscribed · %@", formatBytes(item.fileSize)) : L("Not subscribed"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private enum WorkshopBrowseSearchMode: String, CaseIterable, Identifiable {
    case smart = "smart"
    case exactID = "id"
    var id: String { rawValue }
}

private struct StS1WorkshopBrowseView: View {
    @ObservedObject private var workshop = StS1WorkshopModel.shared
    @AppStorage("sts1WorkshopColumns") private var columns = UIDevice.current.userInterfaceIdiom == .pad ? 3 : 2
    @State private var order: SteamWorkshopRequests.Order = .trend
    @State private var searchMode: WorkshopBrowseSearchMode = .smart
    @State private var search = ""
    @State private var submittedSearch = ""
    @State private var forceKeywordSearch = false
    @State private var idLookupBanner: String?
    @State private var canFallbackToKeyword = false
    @State private var items: [SteamWorkshopItem] = []
    @State private var total = 0
    @State private var page: UInt32 = 0
    @State private var loading = false
    @State private var failure: String?
    @State private var requestID = UUID()
    @FocusState private var searchFocused: Bool

    private var grid: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0), spacing: 10, alignment: .top), count: columns == 3 ? 3 : 2)
    }

    private var searchPlaceholder: String {
        searchMode == .exactID
            ? L("Enter a numeric Workshop ID (e.g. 3737335127) or paste a Workshop link")
            : L("Search by mod name, Workshop ID or Workshop link")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField(searchPlaceholder, text: $search)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($searchFocused)
                            .submitLabel(.search)
                            .onSubmit(submitSearch)
                        Button(searchMode == .exactID ? L("Find by ID") : L("Search"), action: submitSearch)
                            .buttonStyle(.borderedProminent)
                            .disabled(search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    HStack(spacing: 10) {
                        Text(L("Search by"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker(L("Search by"), selection: $searchMode) {
                            Text(L("Name / smart")).tag(WorkshopBrowseSearchMode.smart)
                            Text(L("Mod ID")).tag(WorkshopBrowseSearchMode.exactID)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 230)
                        Spacer()
                    }
                }
                HStack {
                    Picker(L("Sort"), selection: $order) {
                        Text(L("Trending this week")).tag(SteamWorkshopRequests.Order.trend)
                        Text(L("Most subscribed")).tag(SteamWorkshopRequests.Order.subscribed)
                        Text(L("Newest")).tag(SteamWorkshopRequests.Order.recent)
                        if order == .search {
                            Text(L("Search results")).tag(SteamWorkshopRequests.Order.search)
                        }
                    }
                    Spacer()
                    Picker(L("Columns"), selection: $columns) {
                        Text(L("2 columns")).tag(2)
                        Text(L("3 columns")).tag(3)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 160)
                }

                if let idLookupBanner {
                    HStack(spacing: 8) {
                        Label(idLookupBanner, systemImage: "number.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.cyan)
                        Spacer()
                        if canFallbackToKeyword {
                            Button(L("Search by name instead")) {
                                forceKeywordSearch = true
                                searchMode = .smart
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.cyan.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                }

                LazyVGrid(columns: grid, spacing: 10) {
                    ForEach(items) { item in
                        NavigationLink(value: WorkshopRoute.details(item)) {
                            VStack(alignment: .leading, spacing: 5) {
                                StS1WorkshopCover(item: item)
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                HStack(spacing: 6) {
                                    if let comments = item.publicCommentCount {
                                        Label(formatCompactCount(comments), systemImage: "bubble.left")
                                            .foregroundStyle(.secondary)
                                    }
                                    if item.subscriptions > 0 {
                                        Label(formatCompactCount(Int(item.subscriptions)), systemImage: "person.2")
                                            .foregroundStyle(.secondary)
                                    }
                                    if item.hasHighNegativeRatio {
                                        Label(L("Many negative reviews"), systemImage: "exclamationmark.triangle.fill")
                                            .foregroundStyle(.orange)
                                    }
                                }
                                .font(.caption2)
                                .lineLimit(1)
                                Text("ID: \(item.id)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                if workshop.isSubscribed(item) && workshop.isOnDisk(item) {
                                    Label(L("Subscribed · installed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                                } else if workshop.isSubscribed(item) {
                                    Label(L("Subscribed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                                } else if workshop.isOnDisk(item) {
                                    Label(L("Kept on device"), systemImage: "internaldrive").foregroundStyle(.secondary)
                                } else {
                                    Label(item.isCollection ? L("Collection") : L("View details"), systemImage: item.isCollection ? "square.stack" : "chevron.right")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .font(.caption)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if let failure {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(failure).font(.footnote).foregroundStyle(.orange)
                        HStack(spacing: 10) {
                            Button(L("Retry")) { Task { await load(reset: page == 0) } }
                                .buttonStyle(.bordered)
                            if canFallbackToKeyword {
                                Button(L("Search by name keywords instead")) {
                                    forceKeywordSearch = true
                                    searchMode = .smart
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                    }
                } else if items.count < total {
                    Button(L("Load more")) { Task { await load(reset: false) } }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                } else if items.isEmpty && page > 0 {
                    Text(L("No mods found.")).foregroundStyle(.secondary)
                }
                if total > 0 {
                    Text(L("Showing %@ / %@", items.count, total)).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .onChange(of: search) { text in
            if text.isEmpty && order == .search {
                order = .trend
                submittedSearch = ""
                idLookupBanner = nil
                canFallbackToKeyword = false
                forceKeywordSearch = false
            }
        }
        .task(id: "\(order.rawValue)|\(searchMode.rawValue)|\(forceKeywordSearch)|\(submittedSearch)") {
            await load(reset: true)
        }
    }

    private func submitSearch() {
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchFocused = false
        forceKeywordSearch = false
        submittedSearch = trimmed
        order = .search
    }

    private func load(reset: Bool) async {
        if order == .search && submittedSearch.isEmpty { return }
        guard reset || !loading else { return }
        let req = UUID()
        requestID = req
        if reset {
            items = []
            total = 0
            page = 0
            idLookupBanner = nil
            canFallbackToKeyword = false
        }
        loading = true
        failure = nil
        defer { if requestID == req { loading = false } }

        do {
            if order == .search && reset {
                let parsedID = StS1WorkshopModel.extractWorkshopIDQuery(submittedSearch)
                let shouldLookupByID = (searchMode == .exactID) || (!forceKeywordSearch && parsedID != nil)
                if shouldLookupByID {
                    guard let wid = parsedID else {
                        failure = L("Enter a valid numeric Workshop ID (6–14 digits, e.g. 3737335127) or a Steam Workshop link containing ?id=.")
                        canFallbackToKeyword = false
                        page = 1
                        return
                    }
                    let outcome = try await workshop.lookupByID(wid)
                    try Task.checkCancellation()
                    guard requestID == req else { return }
                    page = 1
                    switch outcome {
                    case .found(let found):
                        items = [found]
                        total = 1
                        idLookupBanner = L("Found the mod with Workshop ID %@", wid)
                        canFallbackToKeyword = (searchMode == .smart)
                    case .wrongApp(let appID, let title):
                        items = []
                        total = 0
                        failure = L("Workshop ID %@ (“%@”) belongs to another game (AppID %@), not Slay the Spire (646570).", wid, title, appID)
                        canFallbackToKeyword = false
                    case .notFound:
                        items = []
                        total = 0
                        failure = L("No mod found with Workshop ID %@ (the author may have deleted it or made it private, or the ID is wrong).", wid)
                        canFallbackToKeyword = (searchMode == .smart)
                    }
                    return
                }
            }

            let next = page + 1
            let result = try await workshop.browse(order: order, text: submittedSearch, page: next)
            try Task.checkCancellation()
            guard requestID == req else { return }
            var known = Set(items.map(\.id))
            items += result.items.filter { known.insert($0.id).inserted }
            total = result.items.isEmpty ? items.count : result.total
            page = next
        } catch is CancellationError {
        } catch {
            guard requestID == req else { return }
            failure = (error as? LocalizedError)?.errorDescription ?? SteamSignIn.message(error)
        }
    }
}

private struct StS1WorkshopCover: View {
    let item: SteamWorkshopItem

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Color(uiColor: .tertiarySystemFill))
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    AsyncImage(url: item.normalizedPreviewURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Image(systemName: "square.stack.3d.up").foregroundStyle(.secondary)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

private struct StS1WorkshopDependencyRow: View {
    let item: SteamWorkshopItem
    let isIndirect: Bool
    let onOpenDetails: ((SteamWorkshopItem) -> Void)?
    @ObservedObject private var workshop = StS1WorkshopModel.shared
    @ObservedObject private var steam = StS1SteamAccount.shared

    private var isSubscribed: Bool { workshop.isSubscribed(item) }
    private var isOnDisk: Bool { workshop.isOnDisk(item) }
    private var needsUpdate: Bool { isOnDisk && workshop.record.needsUpdate(item) }
    private var isBusy: Bool {
        if workshop.changing.contains(item.id) { return true }
        if case .queued = workshop.jobs[item.id] { return true }
        if case .active = workshop.jobs[item.id] { return true }
        return false
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if let onOpenDetails {
                Button {
                    onOpenDetails(item)
                } label: {
                    infoBlock
                }
                .buttonStyle(.plain)
            } else {
                infoBlock
            }

            Spacer(minLength: 6)
            trailingControl
        }
        .padding(.vertical, 3)
    }

    private var infoBlock: some View {
        HStack(alignment: .center, spacing: 10) {
            AsyncImage(url: item.normalizedPreviewURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "square.stack.3d.up").foregroundStyle(.secondary)
            }
            .frame(width: 46, height: 46)
            .background(Color(uiColor: .tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if isIndirect {
                        Text(L("Indirect dependency"))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.purple.opacity(0.22), in: Capsule())
                            .foregroundStyle(.purple)
                    }
                }
                HStack(spacing: 8) {
                    Text(L("Workshop ID: %@", item.id))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                    if let comments = item.publicCommentCount {
                        Label("\(formatCompactCount(comments))", systemImage: "bubble.left")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                if case .active(let progress) = workshop.jobs[item.id] {
                    ProgressView(value: progress.fraction)
                    Text(progress.totalBytes > 0
                         ? L("Downloading %@%% · %@", Int(progress.fraction * 100), formatBytes(progress.totalBytes))
                         : L("Preparing download…"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else if case .queued = workshop.jobs[item.id] {
                    Text(L("Added to download queue…"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if case .failed(let msg) = workshop.jobs[item.id] {
                    Text(msg)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                } else if item.fileSize > 0 {
                    Text(formatBytes(item.fileSize))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if onOpenDetails != nil {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var trailingControl: some View {
        if isBusy {
            ProgressView()
                .frame(minWidth: 64)
        } else if isSubscribed && isOnDisk && !needsUpdate {
            VStack(alignment: .trailing, spacing: 2) {
                StS1WorkshopSubscribedBadge(text: L("Subscribed"), color: .green)
                Text(L("Installed"))
                    .font(.caption2)
                    .foregroundStyle(.green)
            }
        } else if isSubscribed {
            VStack(alignment: .trailing, spacing: 4) {
                StS1WorkshopSubscribedBadge(text: L("Subscribed"), color: .green)
                if item.downloadable {
                    Button(needsUpdate ? L("Update") : L("Download")) {
                        workshop.download(item)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .disabled(!steam.workshopReady)
                }
            }
        } else if item.downloadable {
            Button {
                Task { await workshop.subscribe(item) }
            } label: {
                StS1ButtonLabel(L("Install dependency"), systemImage: "plus.circle.fill")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .disabled(!steam.workshopReady)
        } else if item.banned {
            Text(L("Removed"))
                .font(.caption2)
                .foregroundStyle(.orange)
        } else {
            Text(L("Not downloadable"))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

private struct StS1RequiredItemsSheet: View {
    let mainItem: SteamWorkshopItem
    let resolvedDeps: ResolvedWorkshopDependencies
    let onSubscribeWithDeps: () -> Void
    let onSubscribeOnlyMain: () -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var workshop = StS1WorkshopModel.shared
    @ObservedObject private var steam = StS1SteamAccount.shared

    private var allDepItems: [SteamWorkshopItem] {
        resolvedDeps.orderedIDs.compactMap { resolvedDeps.items[$0] }
    }

    private var missingDepItems: [SteamWorkshopItem] {
        allDepItems.filter { dep in
            dep.downloadable && (!workshop.isSubscribed(dep) || !workshop.isOnDisk(dep) || workshop.record.needsUpdate(dep))
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                List {
                    Section {
                        Text(L("“%@” needs the mods below to work. Subscribed ones show a green Subscribed badge; you can subscribe to and download the rest here.", mainItem.title))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    Section(L("Required items (%@)", resolvedDeps.orderedIDs.count)) {
                        ForEach(resolvedDeps.orderedIDs, id: \.self) { id in
                            if let dep = resolvedDeps.items[id] {
                                StS1WorkshopDependencyRow(
                                    item: dep,
                                    isIndirect: !resolvedDeps.directIDs.contains(id),
                                    onOpenDetails: nil
                                )
                            } else {
                                HStack {
                                    Text(L("Workshop item %@", id))
                                        .font(.subheadline)
                                    Spacer()
                                    if workshop.isSubscribedID(id) {
                                        StS1WorkshopSubscribedBadge(text: L("Subscribed"), color: .green)
                                    } else if let url = SteamWorkshopItem(id: id).storeURL {
                                        Link(L("View"), destination: url)
                                            .font(.caption)
                                    }
                                }
                            }
                        }
                    }
                }

                VStack(spacing: 8) {
                    Button {
                        dismiss()
                        onSubscribeWithDeps()
                    } label: {
                        StS1ButtonLabel(
                            missingDepItems.isEmpty
                                ? L("Subscribe and download “%@”", mainItem.title)
                                : L("Subscribe and install all (including %@ dependencies)", missingDepItems.count),
                            systemImage: "arrow.down.circle.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!steam.workshopReady)

                    HStack(spacing: 12) {
                        Button(L("Subscribe to this mod only")) {
                            dismiss()
                            onSubscribeOnlyMain()
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                        .disabled(!steam.workshopReady)

                        Button(L("Cancel"), role: .cancel) {
                            dismiss()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
            }
            .navigationTitle(L("Additional required items"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }
}

private struct StS1WorkshopDetailsView: View {
    let item: SteamWorkshopItem
    let openDetails: (SteamWorkshopItem) -> Void
    @ObservedObject private var workshop = StS1WorkshopModel.shared
    @ObservedObject private var steam = StS1SteamAccount.shared
    @State private var details: SteamWorkshopItem?
    @State private var detailsSettled = false
    @State private var resolvedDeps = ResolvedWorkshopDependencies()
    @State private var loading = false
    @State private var installingDeps = false
    @State private var showRequiredItemsSheet = false
    @State private var copiedID = false
    @State private var failure: String?

    @State private var comments: [SteamWorkshopComment] = []
    @State private var commentsTotal: Int?
    @State private var commentsHasMore = false
    @State private var commentsLoading = false
    @State private var commentsLoadingMore = false
    @State private var commentsError: String?
    @State private var commentsLoadedOnce = false
    @State private var commentsReloadToken = 0

    private static let commentsPageSize = 15

    private var current: SteamWorkshopItem { details ?? item }

    private var effectiveCommentCount: Int? {
        commentsTotal ?? current.publicCommentCount ?? item.publicCommentCount
    }

    private var depItems: [SteamWorkshopItem] {
        resolvedDeps.orderedIDs.compactMap { resolvedDeps.items[$0] }
    }

    private var missingDeps: [SteamWorkshopItem] {
        depItems.filter { dep in
            dep.downloadable && (!workshop.isSubscribed(dep) || !workshop.isOnDisk(dep) || workshop.record.needsUpdate(dep))
        }
    }

    private var unsubscribedDeps: [SteamWorkshopItem] {
        depItems.filter { dep in
            dep.downloadable && !workshop.isSubscribed(dep)
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    StS1WorkshopCover(item: current)
                        .frame(maxWidth: 420)
                        .frame(maxWidth: .infinity)
                    Text(current.title).font(.title3.weight(.semibold))
                    HStack(spacing: 8) {
                        Text(L("Workshop ID: %@", current.id))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        Button {
                            UIPasteboard.general.string = String(current.id)
                            copiedID = true
                        } label: {
                            Label(copiedID ? L("Copied") : L("Copy ID"), systemImage: copiedID ? "checkmark" : "doc.on.doc")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 12) {
                            Button {
                                withAnimation {
                                    proxy.scrollTo("workshop-comments-anchor", anchor: .top)
                                }
                            } label: {
                                if let count = effectiveCommentCount {
                                    Label(L("%@ comments", count), systemImage: "bubble.left.and.bubble.right")
                                        .foregroundStyle(.cyan)
                                } else {
                                    Label(L("View comments"), systemImage: "bubble.left")
                                        .foregroundStyle(.cyan)
                                }
                            }
                            .buttonStyle(.plain)
                            if current.subscriptions > 0 {
                                Label(L("%@ subscribers", formatCompactCount(Int(current.subscriptions))), systemImage: "person.2")
                                    .foregroundStyle(.secondary)
                            }
                            if current.totalVotes > 0 {
                                Label("\(formatCompactCount(Int(current.votesUp)))", systemImage: "hand.thumbsup")
                                    .foregroundStyle(.green)
                                Label("\(formatCompactCount(Int(current.votesDown)))", systemImage: "hand.thumbsdown")
                                    .foregroundStyle(current.hasHighNegativeRatio ? .orange : .secondary)
                            }
                        }
                        .font(.caption)

                    let createdText = formatDateShort(current.timeCreated)
                    let updatedText = formatDateShort(current.timeUpdated)
                    if createdText != nil || updatedText != nil {
                        HStack(spacing: 12) {
                            if let createdText {
                                Label(L("Published %@", createdText), systemImage: "calendar")
                            }
                            if let updatedText {
                                Label(L("Updated %@", updatedText), systemImage: "clock.arrow.circlepath")
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)

                if current.banned {
                    Label(
                        current.banReason.isEmpty
                            ? L("Steam has banned or removed this mod. Don't install replacement packages from unknown sources.")
                            : L("Steam has banned or removed this mod: %@", current.banReason),
                        systemImage: "exclamationmark.octagon.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                } else if current.hasHighNegativeRatio {
                    Label(
                        L("This mod has a high share of negative votes (%@ down / %@ up). Read the comments below before subscribing, and watch out for reuploads or malicious mods.", current.votesDown, current.votesUp),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
                }

                if current.downloadable {
                    if workshop.changing.contains(current.id) {
                        ProgressView()
                    } else if !workshop.isSubscribed(current) {
                        Button {
                            if !current.isCollection && !missingDeps.isEmpty {
                                showRequiredItemsSheet = true
                            } else {
                                Task { await workshop.subscribe(current) }
                            }
                        } label: {
                            StS1ButtonLabel(
                                (!current.isCollection && !missingDeps.isEmpty)
                                    ? L("Subscribe and download (including %@ dependencies)", missingDeps.count)
                                    : L("Subscribe and download"),
                                systemImage: "plus.circle.fill"
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!steam.workshopReady)

                        if !current.isCollection && !resolvedDeps.orderedIDs.isEmpty {
                            if missingDeps.isEmpty {
                                Label(L("All %@ dependencies are subscribed and installed", resolvedDeps.orderedIDs.count), systemImage: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            } else {
                                Label(L("Needs %@ dependencies (%@ not installed yet; subscribing walks you through installing them)", resolvedDeps.orderedIDs.count, missingDeps.count), systemImage: "puzzlepiece.extension.fill")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                    } else {
                        StS1WorkshopItemStatus(item: current)
                        HStack(spacing: 12) {
                            if workshop.jobs[current.id] == nil && (!workshop.isOnDisk(current) || workshop.record.needsUpdate(current)) {
                                Button(workshop.isOnDisk(current) ? L("Update") : L("Download")) {
                                    workshop.download(current)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            Button(L("Unsubscribe and delete"), role: .destructive) {
                                Task { await workshop.unsubscribe(current, remove: true) }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                let desc = current.description.flatMap { $0.isEmpty ? nil : $0 }
                    ?? (current.summary.isEmpty ? item.summary : current.summary)
                if !desc.isEmpty {
                    Text(desc).font(.callout).textSelection(.enabled)
                }
                if loading { ProgressView(L("Loading details and dependencies…")) }
                if let failure { Text(failure).font(.footnote).foregroundStyle(.orange) }
            }

            if !resolvedDeps.orderedIDs.isEmpty {
                Section {
                    if !missingDeps.isEmpty {
                        Button {
                            Task {
                                installingDeps = true
                                defer { installingDeps = false }
                                await workshop.subscribeAndDownloadAll(missingDeps)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if installingDeps {
                                    ProgressView()
                                } else {
                                    Image(systemName: "arrow.down.circle.fill")
                                }
                                Text(batchDependencyButtonTitle)
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!steam.workshopReady || installingDeps)
                    }

                    ForEach(resolvedDeps.orderedIDs, id: \.self) { id in
                        if let dep = resolvedDeps.items[id] {
                            StS1WorkshopDependencyRow(
                                item: dep,
                                isIndirect: !current.isCollection && !resolvedDeps.directIDs.contains(id),
                                onOpenDetails: openDetails
                            )
                        } else {
                            HStack {
                                if let url = SteamWorkshopItem(id: id).storeURL {
                                    Link(destination: url) {
                                        Label(L("Workshop item %@", id), systemImage: "arrow.up.right.square")
                                    }
                                } else {
                                    Text(L("Workshop item %@", id))
                                }
                                Spacer()
                                if workshop.isSubscribedID(id) {
                                    StS1WorkshopSubscribedBadge(text: L("Subscribed"), color: .green)
                                }
                            }
                        }
                    }
                } header: {
                    Text(dependencySectionHeader)
                }
            }

            Section {
                HStack(spacing: 8) {
                    Text(L("Public Workshop comments, loaded directly: useful for spotting reuploads, malicious mods and version problems"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        commentsReloadToken += 1
                    } label: {
                        Label(L("Refresh"), systemImage: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .disabled(commentsLoading || commentsLoadingMore)
                }
                .id("workshop-comments-anchor")

                if (commentsLoading || !detailsSettled) && comments.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(L("Loading Workshop comments…"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } else if let commentsError, comments.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(commentsError, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        HStack(spacing: 10) {
                            Button(L("Retry loading comments")) {
                                commentsReloadToken += 1
                            }
                            .buttonStyle(.bordered)
                            if let cURL = current.commentsURL {
                                Link(destination: cURL) {
                                    Label(L("View comments in Safari"), systemImage: "safari")
                                        .font(.caption)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } else if comments.isEmpty && commentsLoadedOnce {
                    if let count = effectiveCommentCount, count > 0 {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("Steam shows %@ comments, but they couldn't be loaded (you may need to sign in on the web to see them).", count))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let cURL = current.commentsURL {
                                Link(destination: cURL) {
                                    Label(L("Open comments in Safari"), systemImage: "safari")
                                        .font(.caption)
                                }
                            }
                        }
                    } else {
                        Text(L("No public comments yet."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(comments) { comment in
                        commentRow(comment)
                    }

                    if commentsHasMore {
                        Button {
                            Task { await loadComments(reset: false) }
                        } label: {
                            HStack(spacing: 8) {
                                if commentsLoadingMore {
                                    ProgressView()
                                } else {
                                    Image(systemName: "text.bubble")
                                }
                                Text(L("Load more comments (showing %@ / %@)", comments.count, effectiveCommentCount ?? comments.count))
                                    .font(.subheadline)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(commentsLoadingMore)
                    }

                    if let commentsError {
                        HStack(spacing: 8) {
                            Text(commentsError)
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Spacer()
                            Button(L("Retry")) {
                                Task { await loadComments(reset: false) }
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                        }
                    }
                }
            } header: {
                Text(commentsSectionHeader)
            }

                if let url = current.storeURL {
                    Section(L("Links")) {
                        Link(destination: url) {
                            Label(L("View the Workshop page in Safari"), systemImage: "safari")
                        }
                        if let cURL = current.commentsURL {
                            Link(destination: cURL) {
                                Label(L("View all comments in Safari"), systemImage: "bubble.left.and.bubble.right")
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showRequiredItemsSheet) {
            StS1RequiredItemsSheet(
                mainItem: current,
                resolvedDeps: resolvedDeps,
                onSubscribeWithDeps: {
                    let batch = missingDeps + [current]
                    Task { await workshop.subscribeAndDownloadAll(batch) }
                },
                onSubscribeOnlyMain: {
                    Task { await workshop.subscribe(current) }
                }
            )
        }
        .task(id: item.id) {
            copiedID = false
            details = nil
            detailsSettled = false
            resolvedDeps = ResolvedWorkshopDependencies()
            comments = []
            commentsTotal = nil
            commentsHasMore = false
            commentsError = nil
            commentsLoadedOnce = false
            await loadDetails()
        }
        .task(id: "\(item.id)|\(detailsSettled)|\(commentsReloadToken)") {
            guard detailsSettled else { return }
            await loadComments(reset: true)
        }
    }

    private func commentRow(_ comment: SteamWorkshopComment) -> some View {
        let isAuthor = comment.hasAuthorBadge || (current.creator != 0 && comment.authorSteamID == current.creator)
        let timeLabel = formatCommentTime(timestamp: comment.timestamp, fallback: comment.timeText)

        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(comment.author)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isAuthor ? .green : .primary)
                    .lineLimit(1)
                if isAuthor {
                    Text(L("Author"))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.green.opacity(0.22), in: Capsule())
                        .foregroundStyle(.green)
                }
                Spacer(minLength: 6)
                if !timeLabel.isEmpty {
                    Text(timeLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Text(comment.body)
                .font(.callout)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private var commentsSectionHeader: String {
        if let count = effectiveCommentCount {
            return L("Workshop comments (%@)", count)
        }
        return L("Workshop comments")
    }

    private var dependencySectionHeader: String {
        let total = resolvedDeps.orderedIDs.count
        if current.isCollection {
            return L("Collection contents (%@)", total)
        }
        if missingDeps.isEmpty {
            return L("Dependencies (%@ · all subscribed and installed)", total)
        }
        return L("Dependencies (%@ · %@ to install)", total, missingDeps.count)
    }

    private var batchDependencyButtonTitle: String {
        if current.isCollection {
            return L("Subscribe and install the collection's missing items (%@)", missingDeps.count)
        }
        if unsubscribedDeps.isEmpty {
            return L("Download all subscribed dependencies (%@)", missingDeps.count)
        }
        return L("Subscribe and install all missing dependencies (%@)", missingDeps.count)
    }

    private func loadDetails() async {
        loading = true
        failure = nil
        defer {
            loading = false
            if !detailsSettled { detailsSettled = true }
        }
        await workshop.ensureSubscribedLoaded()
        do {
            let fetched = try await workshop.details(ids: [item.id], full: true)
            if let first = fetched.first {
                details = first
                detailsSettled = true
                resolvedDeps = try await workshop.resolveDependencies(for: first)
            } else {
                detailsSettled = true
            }
        } catch is CancellationError {
        } catch {
            detailsSettled = true
            failure = (error as? LocalizedError)?.errorDescription ?? SteamSignIn.message(error)
        }
    }

    private func loadComments(reset: Bool) async {
        if reset {
            guard !commentsLoading else { return }
            commentsLoading = true
        } else {
            guard !commentsLoading && !commentsLoadingMore && commentsHasMore else { return }
            commentsLoadingMore = true
        }
        commentsError = nil
        defer {
            if reset {
                commentsLoading = false
                commentsLoadedOnce = true
            } else {
                commentsLoadingMore = false
            }
        }

        let targetItem = current
        let start = reset ? 0 : comments.count
        do {
            let page = try await workshop.fetchComments(for: targetItem, start: start, count: Self.commentsPageSize)
            try Task.checkCancellation()
            guard targetItem.id == item.id else { return }
            commentsTotal = page.totalCount
            if reset {
                comments = page.comments
            } else {
                var seen = Set(comments.map(\.id))
                comments.append(contentsOf: page.comments.filter { seen.insert($0.id).inserted })
            }
            commentsHasMore = page.hasMore && comments.count < page.totalCount
        } catch is CancellationError {
        } catch {
            guard targetItem.id == item.id else { return }
            commentsError = (error as? LocalizedError)?.errorDescription ?? SteamSignIn.message(error)
        }
    }
}

// MARK: - Tab 3: Steam Cloud Save Sync (AppID 646570)

private func formatCloudTimestamp(_ unixSeconds: UInt64) -> String {
    guard unixSeconds > 0 else { return "—" }
    return WorkshopDateFormatters.comment.string(from: Date(timeIntervalSince1970: TimeInterval(unixSeconds)))
}

private struct StS1CloudSyncTabView: View {
    @ObservedObject private var steam = StS1SteamAccount.shared
    @ObservedObject private var cloud = StS1CloudSyncModel.shared
    @State private var showSignIn = false
    @State private var scope: CloudSyncScope = .all
    @State private var confirmPull = false
    @State private var confirmPush = false
    @State private var backupToRestore: SaveBackupSnapshot?
    @State private var showHistory = false

    private var scopedEntries: [CloudFileEntry] {
        cloud.entries.filter { $0.matches(scope: scope) }
    }

    private var coreFiles: [CloudFileEntry] {
        scopedEntries.filter { !$0.isHistoryRun }
    }

    private var historyFiles: [CloudFileEntry] {
        scopedEntries.filter { $0.isHistoryRun }
    }

    var body: some View {
        List {
            accountSection

            if steam.workshopReady {
                syncControlsSection
                if !coreFiles.isEmpty || !historyFiles.isEmpty {
                    saveCategorySection(
                        title: L("Game saves and settings (preferences / saves)"),
                        core: coreFiles,
                        history: historyFiles,
                        expandHistory: $showHistory
                    )
                }
                if !cloud.loading && scopedEntries.isEmpty {
                    Section(L("Save comparison")) {
                        Text(L("No local or Steam Cloud saves found in this scope. Start a save in the game, or tap refresh at the top right."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !cloud.backups.isEmpty {
                backupsSection
            }
        }
        .task(id: "\(steam.signedIn)-\(SteamSignIn.accountName ?? "")") {
            cloud.reloadLocalOnly()
            guard steam.signedIn else { return }
            if !steam.workshopReady {
                await steam.authorizeSlayTheSpire1()
            }
            if steam.workshopReady {
                await cloud.refresh()
            }
        }
        .sheet(isPresented: $showSignIn) {
            SteamSignInView()
        }
        .alert(L("Pull saves from Steam Cloud?"), isPresented: $confirmPull) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Back up and pull"), role: .destructive) {
                cloud.pullFromCloud(scope: scope)
            }
        } message: {
            Text(L("Files in “%@” that differ will be replaced with your Steam Cloud saves the next time you open the game. The saves on this device are backed up first.", scope.title))
        }
        .alert(L("Upload local saves to Steam Cloud?"), isPresented: $confirmPush) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Upload")) {
                cloud.pushToCloud(scope: scope)
            }
        } message: {
            Text(L("Files in “%@” that differ will replace the ones in Steam Cloud, and Steam then copies them to your PC. The cloud's current saves are backed up to this device first.", scope.title))
        }
        .alert(L("Restore local save backup?"), isPresented: Binding(
            get: { backupToRestore != nil },
            set: { if !$0 { backupToRestore = nil } }
        )) {
            Button(L("Cancel"), role: .cancel) { backupToRestore = nil }
            Button(L("Restore"), role: .destructive) {
                if let snap = backupToRestore {
                    backupToRestore = nil
                    cloud.restoreBackup(snap)
                }
            }
        } message: {
            if let snap = backupToRestore {
                Text(L("The backup from %@ (%@ files) will replace the saves on this device the next time you open the game. The current saves are backed up first.", WorkshopDateFormatters.comment.string(from: snap.createdAt), snap.fileCount))
            }
        }
        .alert(L("Steam Cloud saves"), isPresented: Binding(
            get: { cloud.error != nil },
            set: { if !$0 { cloud.error = nil } }
        )) {
            Button(L("OK"), role: .cancel) { cloud.error = nil }
        } message: {
            Text(cloud.error ?? "")
        }
    }

    private var accountSection: some View {
        Section {
            if steam.signedIn {
                HStack {
                    Label(SteamSignIn.accountName ?? L("Steam account"), systemImage: "icloud.fill")
                        .font(.body.weight(.semibold))
                    Spacer()
                    if cloud.changeNumber > 0 {
                        Text(L("Change #%@", cloud.changeNumber))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                if steam.checkingLicense {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(L("Verifying Slay the Spire licence…"))
                    }
                } else if steam.workshopReady {
                    Label(L("Connected to Steam Cloud (AppID 646570)"), systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    if let quota = cloud.quota, quota.maxNumBytes > 0 {
                        let ratio = min(Double(quota.existingBytes) / Double(max(quota.maxNumBytes, 1)), 1.0)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(L("Cloud quota: %@ / %@", formatBytes(quota.existingBytes), formatBytes(quota.maxNumBytes)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(L("%@ / %@ files", quota.existingFiles, quota.maxNumFiles))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: ratio)
                                .tint(.cyan)
                        }
                    }
                } else {
                    Button(L("Verify Slay the Spire licence")) {
                        Task {
                            await steam.authorizeSlayTheSpire1()
                            if steam.workshopReady {
                                await cloud.refresh()
                            }
                        }
                    }
                }
                Button(L("Sign out of Steam"), role: .destructive) {
                    SteamSignInModel.shared.signOut()
                }
            } else {
                Button {
                    showSignIn = true
                } label: {
                    Label(L("Sign in to Steam to sync cloud saves"), systemImage: "person.badge.key.fill")
                }
            }

            if let err = steam.licenseError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text(L("Steam Cloud connection"))
        } footer: {
            Text(L("Shares Steam Cloud saves (AppID 646570) with Steam on PC and Steam Deck. Unmodded and modded (modded/) saves sync separately, and a PC only uploads modded/ when launched with mods. Game settings (graphics, sound, controls and gameplay options) and mods' private folder mod_data/ stay on each device and aren't synced."))
        }
    }

    private var syncControlsSection: some View {
        let syncedCount = scopedEntries.filter { $0.status == .synced }.count
        let downCount = scopedEntries.filter { $0.status == .cloudOnly || $0.status == .cloudNewer }.count
        let upCount = scopedEntries.filter { $0.status == .localOnly || $0.status == .localNewer }.count
        let conflictCount = scopedEntries.filter { $0.status == .conflict }.count

        return Section {
            HStack(spacing: 10) {
                Text(L("Sync scope"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker(L("Sync scope"), selection: $scope) {
                    ForEach(CloudSyncScope.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 280)
                .disabled(cloud.isBusy)
            }

            if cloud.loading && cloud.entries.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(L("Fetching the Steam Cloud file list and checking local SHA-1s…"))
                        .font(.callout)
                }
            } else {
                HStack(spacing: 12) {
                    statChip(L("Synced %@", syncedCount), color: .green)
                    if downCount > 0 { statChip(L("To download %@", downCount), color: .cyan) }
                    if upCount > 0 { statChip(L("To upload %@", upCount), color: .orange) }
                    if conflictCount > 0 { statChip(L("Changed on both %@", conflictCount), color: .yellow) }
                    Spacer()
                    if let refreshed = cloud.lastRefreshedAt {
                        Text(L("Compared at %@", WorkshopDateFormatters.comment.string(from: refreshed)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if cloud.syncing {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(cloud.progressLabel.isEmpty ? L("Syncing…") : cloud.progressLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Cancel"), role: .destructive) {
                            cloud.cancelActiveOperation()
                        }
                        .font(.caption.bold())
                    }
                    ProgressView(value: cloud.progressFraction)
                        .tint(.green)
                }
            }

            if let msg = cloud.lastSyncMessage {
                Label(msg, systemImage: "info.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.cyan)
            }

            HStack(spacing: 10) {
                Button {
                    cloud.syncSmart(scope: scope)
                } label: {
                    StS1ButtonLabel(L("Smart two-way sync"), systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
                .disabled(cloud.isBusy)

                Button {
                    confirmPull = true
                } label: {
                    StS1ButtonLabel(L("Pull from cloud"), systemImage: "icloud.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .disabled(cloud.isBusy)

                Button {
                    confirmPush = true
                } label: {
                    StS1ButtonLabel(L("Upload to cloud"), systemImage: "icloud.and.arrow.up")
                }
                .buttonStyle(.bordered)
                .disabled(cloud.isBusy)
            }

        } header: {
            Text(L("Sync actions"))
        } footer: {
            Text(L("“Smart two-way sync” copies whatever changed on one side since the last sync. If both sides have new progress, it changes nothing and asks you to pull or upload. Go back to the game's main menu before syncing, so the game has saved."))
        }
    }

    private func saveCategorySection(
        title: String,
        core: [CloudFileEntry],
        history: [CloudFileEntry],
        expandHistory: Binding<Bool>
    ) -> some View {
        Section(L("%@ (%@ items)", title, core.count + history.count)) {
            ForEach(core) { entry in
                cloudFileRow(entry)
            }

            if !history.isEmpty {
                let localHist = history.filter { $0.local != nil }.count
                let cloudHist = history.filter { $0.cloud != nil }.count
                let pendingHist = history.filter { $0.status != .synced }.count

                DisclosureGroup(isExpanded: expandHistory) {
                    ForEach(history) { entry in
                        cloudFileRow(entry)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Run history (%@ runs)", history.count))
                                .font(.subheadline.weight(.medium))
                            Text(L("%@ local · %@ in cloud", localHist, cloudHist) + (pendingHist > 0 ? L(" · %@ to sync", pendingHist) : L(" · all synced")))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        statusBadge(
                            pendingHist == 0 ? L("Synced") : L("To sync %@", pendingHist),
                            color: pendingHist == 0 ? .green : .cyan
                        )
                    }
                }
            }
        }
    }

    private func cloudFileRow(_ entry: CloudFileEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(entry.displayTitle)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                statusBadge(entry.status.label, color: entry.status.color)
            }
            Text(entry.relativePath)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                if let local = entry.local {
                    Label(L("Local: %@ · %@", formatCloudTimestamp(local.modifiedAt), formatBytes(local.size)), systemImage: "iphone")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Label(L("Local: none"), systemImage: "iphone")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                if let remote = entry.cloud {
                    let hostNote = remote.machineName.isEmpty ? "" : " · \(remote.machineName)"
                    Label(L("Cloud: %@ · %@%@", formatCloudTimestamp(remote.timestamp), formatBytes(UInt64(remote.rawFileSize)), hostNote), systemImage: "icloud")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Label(L("Cloud: none"), systemImage: "icloud")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var backupsSection: some View {
        Section {
            ForEach(cloud.backups) { snap in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(WorkshopDateFormatters.comment.string(from: snap.createdAt))
                            .font(.subheadline.weight(.medium))
                        Text((snap.isCloudCopy ? L("From Steam Cloud") : L("From this device")) + " · "
                             + L("%@ save files · %@", snap.fileCount, formatBytes(snap.totalBytes)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L("Restore this backup")) {
                        backupToRestore = snap
                    }
                    .buttonStyle(.bordered)
                    .disabled(cloud.isBusy)
                }
            }
        } header: {
            Text(L("Automatic local backups (%@)", cloud.backups.count))
        } footer: {
            Text(L("Saves are backed up before a sync or restore replaces them: up to 8 copies from this device and 8 from Steam Cloud. To put a cloud copy back in Steam Cloud, restore it, reopen the game, then choose “Upload to cloud”."))
        }
    }

    private func statChip(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.20), in: Capsule())
            .foregroundStyle(color)
    }

    private func statusBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.22), in: Capsule())
            .foregroundStyle(color)
    }
}
