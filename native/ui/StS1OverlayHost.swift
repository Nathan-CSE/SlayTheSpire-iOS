import SwiftUI
import UIKit

// MARK: - Shared Touch & Performance Configuration (Documents/sts1_touch_config.json)

enum StS1RetapAction: String, Codable, CaseIterable, Identifiable {
    case putDown = "putDown"
    case play = "play"
    case none = "none"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .putDown: return L("Put the card down")
        case .play: return L("Play it")
        case .none: return L("Nothing")
        }
    }
}

enum StS1ResolutionMode: String, Codable, CaseIterable, Identifiable {
    case native = "native"
    case balanced = "balanced"
    case performance = "performance"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .native: return L("Native (sharpest)")
        case .balanced: return L("Balanced (2x)")
        case .performance: return L("Battery saver (1.5x)")
        }
    }
}

/// What brings up the floating settings button.
enum StS1GearMode: String, CaseIterable, Identifiable {
    case everyTap, threeFingerTap, always

    var id: String { rawValue }
    var title: String {
        switch self {
        case .everyTap: return L("After every tap")
        case .threeFingerTap: return L("After a three-finger tap")
        case .always: return L("Always")
        }
    }
}

struct StS1TouchConfigJSON: Codable, Equatable {
    var touchLiftEnabled: Bool = true
    var retapAction: String = StS1RetapAction.putDown.rawValue
    var liftHeightPercent: Int = 50
    var twoFingerInspect: Bool = true
    var hideEnemyPanelWhileTargeting: Bool = true

    var targetFpsMode: Int = 0 // 0=60, 1=30, 2=120
    var autoThermalGuard: Bool = true
    var renderResolutionMode: String = StS1ResolutionMode.native.rawValue

    var autoHideGear: Bool = true
    var showHotkeyBar: Bool = true
    var gearNormX: Double = 0.945
    var gearNormY: Double = 0.13
    var hotkeyNormX: Double = 0.16
    var hotkeyNormY: Double = 0.90
    var hudScale: Double = 1.0
    var hudOpacity: Double = 0.88

    // Optional so config files saved before this setting existed still decode: the synthesized
    // Decodable rejects a missing non-optional key, and loadConfig would then reset every setting.
    // nil means the default (100). Read by native/sts1_host.m at launch.
    var safeAreaPercent: Int?
    // The game's own dot where you tap. nil means shown, as in the original game.
    var showTapDot: Bool?
    var effectiveSafeAreaPercent: Int { min(max(safeAreaPercent ?? 100, 0), 100) }
    // Same idea for the edge opposite the Island, whose rounded corners clip corner UI. nil means 40.
    var cornerInsetPercent: Int?
    // With autoHideGear on: true means only a three-finger tap shows the gear. nil means every tap does.
    var gearNeedsThreeFingers: Bool?
    var gearMode: StS1GearMode {
        get { !autoHideGear ? .always : gearNeedsThreeFingers == true ? .threeFingerTap : .everyTap }
        set {
            autoHideGear = newValue != .always
            gearNeedsThreeFingers = newValue == .threeFingerTap
        }
    }
    var effectiveCornerInsetPercent: Int { min(max(cornerInsetPercent ?? 40, 0), 100) }
    // App UI language: "system", "en", "zh-Hans", ... nil means "system". Read by native/sts1_l10n.m.
    var uiLanguage: String?
    // How to open the game's inspect view: "doubleTap" or "hold". nil means "doubleTap".
    var inspectGesture: String?
}

// MARK: - C Exports from native/sts1_host.m

@_cdecl("sts1_swift_attach_scene")
public func sts1_swift_attach_scene(_ windowScenePtr: UnsafeMutableRawPointer?) {
    guard let windowScenePtr else { return }
    let scene = Unmanaged<UIWindowScene>.fromOpaque(windowScenePtr).takeUnretainedValue()
    DispatchQueue.main.async {
        StS1OverlayHost.shared.attach(to: scene)
    }
}

@_cdecl("sts1_swift_notify_screen_tap")
public func sts1_swift_notify_screen_tap(_ fingersDown: Int32) {
    DispatchQueue.main.async {
        let host = StS1OverlayHost.shared
        if host.config.gearMode != .threeFingerTap || fingersDown >= 3 {
            host.revealGearTemporarily()
        }
    }
}

@_cdecl("sts1_swift_notify_controller_state")
public func sts1_swift_notify_controller_state(_ connected: Int32) {
    DispatchQueue.main.async {
        StS1OverlayHost.shared.controllerConnected = (connected != 0)
    }
}

@_cdecl("sts1_swift_set_loading_progress")
public func sts1_swift_set_loading_progress(_ percent: Int32, _ messagePtr: UnsafePointer<CChar>?) {
    let msg = messagePtr.map { String(cString: $0) } ?? ""
    DispatchQueue.main.async {
        StS1OverlayHost.shared.updateLoading(percent: Int(percent), message: msg)
    }
}

@_cdecl("sts1_swift_show_fatal_error")
public func sts1_swift_show_fatal_error(_ titlePtr: UnsafePointer<CChar>?, _ msgPtr: UnsafePointer<CChar>?) {
    let title = titlePtr.map { String(cString: $0) } ?? L("Something went wrong")
    let msg = msgPtr.map { String(cString: $0) } ?? ""
    DispatchQueue.main.async {
        StS1OverlayHost.shared.showFatalError(title: title, message: msg)
    }
}

// MARK: - Passthrough Overlay Window

private final class StS1PassthroughWindow: UIWindow {
    var shouldBlockAllTouches: () -> Bool = { false }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let root = rootViewController?.view else { return nil }
        if shouldBlockAllTouches() {
            return super.hitTest(point, with: event)
        }
        // Decide by the frames the HUD controls register, never by which view UIKit reports.
        // Since iOS 18, UIHostingController can return its own root view for taps on real SwiftUI buttons,
        // so treating "hit == root" as empty space made every in-game button dead.
        let p = convert(point, to: root)
        guard StS1OverlayHost.shared.containsInteractiveHUDPoint(p) else { return nil }
        return super.hitTest(point, with: event) ?? root
    }
}

@MainActor
final class StS1OverlayHost: ObservableObject {
    static let shared = StS1OverlayHost()

    @Published var config: StS1TouchConfigJSON = StS1OverlayHost.loadConfig()
    @Published var gearVisible: Bool = true
    @Published var showQuickMenu: Bool = false
    @Published var showDiagnostics: Bool = false
    @Published var workshopModalActive: Bool = false
    @Published var isEditingLayout: Bool = false
    @Published var controllerConnected: Bool = false

    @Published var loadingActive: Bool = true
    @Published var loadingPercent: Int = 5
    @Published var loadingMessage: String = L("Preparing the game...")

    @Published var fatalTitle: String?
    @Published var fatalMessage: String?

    @Published var liveFps: Int = 0
    @Published var liveFrameMs: Int = 0
    @Published var liveFootprintMb: Int = 0
    @Published var livePhysicalMb: Int = 0
    @Published var liveThermal: Int = 0

    private var overlayWindow: StS1PassthroughWindow?
    private var autoHideWorkItem: DispatchWorkItem?
    private var statsTimer: Timer?
    private var hudRects: [String: CGRect] = [:]

    var rootPresenterController: UIViewController? {
        var top = overlayWindow?.rootViewController
        while let p = top?.presentedViewController {
            top = p
        }
        return top
    }

    private static var configURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("sts1_touch_config.json")
    }

    private init() {
        applyConfigToNative()
    }

    func registerHUDRect(_ id: String, rect: CGRect) {
        if rect.width <= 0 || rect.height <= 0 {
            hudRects.removeValue(forKey: id)
        } else {
            hudRects[id] = rect
        }
    }

    func containsInteractiveHUDPoint(_ pt: CGPoint) -> Bool {
        if showQuickMenu || showDiagnostics || workshopModalActive || isEditingLayout || loadingActive || fatalTitle != nil {
            return true
        }
        for (key, r) in hudRects {
            if key == "gear" && !gearVisible && config.autoHideGear { continue }
            if key == "hotkeys" && !config.showHotkeyBar { continue }
            if r.insetBy(dx: -8, dy: -8).contains(pt) { return true }
        }
        return false
    }

    func attach(to scene: UIWindowScene) {
        if overlayWindow != nil { return }
        let win = StS1PassthroughWindow(windowScene: scene)
        win.backgroundColor = .clear
        win.isOpaque = false
        win.windowLevel = .normal + 15
        win.shouldBlockAllTouches = { [weak self] in
            guard let self else { return false }
            return self.loadingActive || self.fatalTitle != nil || self.showQuickMenu || self.showDiagnostics || self.workshopModalActive || self.isEditingLayout
        }
        let vc = StS1OverlayHostingController(rootView: StS1OverlayRootView())
        vc.view.backgroundColor = .clear
        vc.view.isOpaque = false
        win.rootViewController = vc
        win.isHidden = false
        overlayWindow = win
        vc.setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        vc.setNeedsUpdateOfHomeIndicatorAutoHidden()
        scheduleAutoHideIfNeeded()
        startTelemetryTimer()
    }

    func updateLoading(percent: Int, message: String) {
        loadingPercent = max(loadingPercent, min(percent, 100))
        if !message.isEmpty { loadingMessage = message }
        if percent >= 100 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                withAnimation(.easeOut(duration: 0.25)) {
                    self.loadingActive = false
                }
                // Longer than usual, so the button is easy to find whatever brings it up later.
                self.scheduleAutoHideIfNeeded(after: 10)
            }
        }
    }

    func showFatalError(title: String, message: String) {
        loadingActive = false
        if fatalTitle != nil && title == L("The game exited unexpectedly") {
            return
        }
        fatalTitle = title
        fatalMessage = message
    }

    func revealGearTemporarily() {
        if !gearVisible {
            withAnimation(.easeOut(duration: 0.18)) { gearVisible = true }
        }
        scheduleAutoHideIfNeeded()
    }

    func scheduleAutoHideIfNeeded(after delay: TimeInterval = 3) {
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
        guard config.autoHideGear, !isEditingLayout, !showQuickMenu, !showDiagnostics, !loadingActive else {
            if !gearVisible { gearVisible = true }
            return
        }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.config.autoHideGear && !self.isEditingLayout && !self.showQuickMenu && !self.loadingActive {
                withAnimation(.easeIn(duration: 0.25)) {
                    self.gearVisible = false
                }
            }
        }
        autoHideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func saveConfig() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(config) {
            try? data.write(to: Self.configURL, options: .atomic)
        }
        applyConfigToNative()
        sts1_notify_touch_config_changed()
    }

    func resetDefaults() {
        config = StS1TouchConfigJSON()
        saveConfig()
        revealGearTemporarily()
    }

    private func applyConfigToNative() {
        sts1_set_fps_cap_mode(Int32(config.targetFpsMode))
        sts1_set_thermal_guard(config.autoThermalGuard ? 1 : 0)
        config.renderResolutionMode.withCString { sts1_set_resolution_mode($0) }
    }

    private static func loadConfig() -> StS1TouchConfigJSON {
        if let data = try? Data(contentsOf: configURL),
           let cfg = try? JSONDecoder().decode(StS1TouchConfigJSON.self, from: data) {
            return cfg
        }
        let def = StS1TouchConfigJSON()
        if let data = try? JSONEncoder().encode(def) {
            try? data.write(to: configURL, options: .atomic)
        }
        return def
    }

    private func startTelemetryTimer() {
        statsTimer?.invalidate()
        statsTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollNativeStats()
            }
        }
    }

    private func pollNativeStats() {
        var buf = [CChar](repeating: 0, count: 512)
        sts1_get_runtime_snapshot(&buf, Int32(buf.count))
        let str = String(cString: buf)
        guard let data = str.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        liveFps = (obj["fps"] as? Int) ?? 0
        liveFrameMs = (obj["frameMs"] as? Int) ?? 0
        liveFootprintMb = (obj["footprintMb"] as? Int) ?? 0
        livePhysicalMb = (obj["physicalMb"] as? Int) ?? 0
        liveThermal = (obj["thermal"] as? Int) ?? 0
        controllerConnected = ((obj["controller"] as? Int) ?? 0) != 0
    }
}

// MARK: - Overlay Hosting Controller

/// The overlay window sits above the game window, so it must also ask iOS to require a second swipe
/// before leaving the app. Auto-hiding the home indicator can cancel that, so it stays visible (dimmed).
private final class StS1OverlayHostingController: UIHostingController<StS1OverlayRootView> {
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var prefersHomeIndicatorAutoHidden: Bool { false }
}

// MARK: - SwiftUI Overlay Root

private struct HUDFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

/// The gear and shortcut bar are sized for an iPhone. iPads are held further away and have room to spare.
private enum HUDSize {
    static let isPad = UIDevice.current.userInterfaceIdiom == .pad
    static let scale: CGFloat = isPad ? 1.5 : 1
    static let chipFont: Font = isPad ? .body : .caption2
    static let chipIconFont: Font = isPad ? .body : .caption
}

private struct StS1OverlayRootView: View {
    @ObservedObject private var hud = StS1OverlayHost.shared
    @State private var gearDragOffset: CGSize = .zero
    @State private var hotkeyDragOffset: CGSize = .zero
    @State private var rightClickArmed: Bool = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.clear
                    .allowsHitTesting(false)

                if !hud.loadingActive && hud.fatalTitle == nil {
                    floatingGearButton(in: geo.size)
                    if hud.config.showHotkeyBar {
                        hotkeyBar(in: geo.size)
                    }
                    if hud.isEditingLayout {
                        layoutEditorBanner
                    }
                }

                if hud.showQuickMenu {
                    Color.black.opacity(0.45)
                        .ignoresSafeArea()
                        .onTapGesture {
                            hud.showQuickMenu = false
                            hud.scheduleAutoHideIfNeeded()
                        }
                    StS1QuickSettingsView()
                        .frame(maxWidth: 460, maxHeight: min(geo.size.height - 32, 620))
                        .transition(.scale(scale: 0.94).combined(with: .opacity))
                }

                if hud.loadingActive {
                    loadingSplashView
                }

                if let fatalTitle = hud.fatalTitle {
                    fatalAlertOverlay(title: fatalTitle, message: hud.fatalMessage ?? "")
                }
            }
            .coordinateSpace(name: "hudRoot")
            .onPreferenceChange(HUDFrameKey.self) { rects in
                for (k, r) in rects {
                    hud.registerHUDRect(k, rect: r)
                }
            }
            .sheet(isPresented: $hud.showDiagnostics, onDismiss: {
                sts1_set_workshop_paused(0)
                hud.scheduleAutoHideIfNeeded()
            }) {
                StS1DiagnosticsView()
            }
        }
        .ignoresSafeArea()
    }

    private func floatingGearButton(in size: CGSize) -> some View {
        let baseX = min(max(hud.config.gearNormX * size.width, 32 * HUDSize.scale), max(32 * HUDSize.scale, size.width - 32 * HUDSize.scale))
        let baseY = min(max(hud.config.gearNormY * size.height, 32 * HUDSize.scale), max(32 * HUDSize.scale, size.height - 32 * HUDSize.scale))
        let isShown = hud.gearVisible || !hud.config.autoHideGear || hud.isEditingLayout || hud.showQuickMenu

        return Button {
            if !hud.isEditingLayout {
                hud.showQuickMenu.toggle()
                hud.revealGearTemporarily()
            }
        } label: {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 44 * HUDSize.scale, height: 44 * HUDSize.scale)
                Circle()
                    .stroke(hud.isEditingLayout ? Color.yellow : Color.white.opacity(0.28), lineWidth: hud.isEditingLayout ? 2.5 : 1)
                    .frame(width: 44 * HUDSize.scale, height: 44 * HUDSize.scale)
                Image(systemName: hud.isEditingLayout ? "arrow.up.and.down.and.arrow.left.and.right" : "gearshape.fill")
                    .font(.system(size: 19 * HUDSize.scale, weight: .semibold))
                    .foregroundStyle(hud.isEditingLayout ? .yellow : .white)
            }
            .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
        }
        .opacity(isShown ? hud.config.hudOpacity : 0.0)
        .allowsHitTesting(isShown)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: HUDFrameKey.self, value: ["gear": proxy.frame(in: .named("hudRoot"))])
            }
        )
        .position(x: baseX + gearDragOffset.width, y: baseY + gearDragOffset.height)
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { val in
                    hud.revealGearTemporarily()
                    gearDragOffset = val.translation
                }
                .onEnded { val in
                    let nx = min(max((baseX + val.translation.width) / max(size.width, 1), 0.05), 0.95)
                    let ny = min(max((baseY + val.translation.height) / max(size.height, 1), 0.06), 0.94)
                    hud.config.gearNormX = nx
                    hud.config.gearNormY = ny
                    gearDragOffset = .zero
                    hud.saveConfig()
                    hud.scheduleAutoHideIfNeeded()
                }
        )
    }

    private func hotkeyBar(in size: CGSize) -> some View {
        let baseX = min(max(hud.config.hotkeyNormX * size.width, 110 * HUDSize.scale), max(110 * HUDSize.scale, size.width - 110 * HUDSize.scale))
        let baseY = min(max(hud.config.hotkeyNormY * size.height, 36 * HUDSize.scale), max(36 * HUDSize.scale, size.height - 28 * HUDSize.scale))

        return HStack(spacing: 6 * HUDSize.scale) {
            hotkeyChip("F1", key: 244)
            hotkeyChip("Tab", key: 61)
            hotkeyChip("Esc", key: 131)
            Button {
                sts1_inject_right_click(1)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    sts1_inject_right_click(0)
                }
                rightClickArmed.toggle()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { rightClickArmed = false }
            } label: {
                Text(L("RMB"))
                    .font(HUDSize.chipFont.weight(.semibold))
                    .padding(.horizontal, 8 * HUDSize.scale)
                    .padding(.vertical, 5 * HUDSize.scale)
                    .background(rightClickArmed ? Color.orange.opacity(0.6) : Color.white.opacity(0.14), in: Capsule())
                    .foregroundStyle(.white)
            }
            Button {
                sts1_show_native_keyboard("")
            } label: {
                Image(systemName: "keyboard")
                    .font(HUDSize.chipIconFont.weight(.semibold))
                    .padding(.horizontal, 8 * HUDSize.scale)
                    .padding(.vertical, 5 * HUDSize.scale)
                    .background(Color.white.opacity(0.14), in: Capsule())
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 8 * HUDSize.scale)
        .padding(.vertical, 5 * HUDSize.scale)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .stroke(hud.isEditingLayout ? Color.yellow : Color.white.opacity(0.20), lineWidth: hud.isEditingLayout ? 2 : 1)
        )
        .opacity(hud.config.hudOpacity)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: HUDFrameKey.self, value: ["hotkeys": proxy.frame(in: .named("hudRoot"))])
            }
        )
        .position(x: baseX + hotkeyDragOffset.width, y: baseY + hotkeyDragOffset.height)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { val in
                    hotkeyDragOffset = val.translation
                }
                .onEnded { val in
                    let nx = min(max((baseX + val.translation.width) / max(size.width, 1), 0.12), 0.88)
                    let ny = min(max((baseY + val.translation.height) / max(size.height, 1), 0.08), 0.94)
                    hud.config.hotkeyNormX = nx
                    hud.config.hotkeyNormY = ny
                    hotkeyDragOffset = .zero
                    hud.saveConfig()
                }
        )
    }

    private func hotkeyChip(_ title: String, key: Int32) -> some View {
        Button {
            guard !hud.isEditingLayout else { return }
            sts1_inject_key_event(key, 1, 0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                sts1_inject_key_event(key, 0, 0)
            }
        } label: {
            Text(title)
                .font(HUDSize.chipFont.weight(.semibold))
                .padding(.horizontal, 8 * HUDSize.scale)
                .padding(.vertical, 5 * HUDSize.scale)
                .background(Color.white.opacity(0.14), in: Capsule())
                .foregroundStyle(.white)
        }
    }

    private var layoutEditorBanner: some View {
        VStack {
            HStack(spacing: 12) {
                Text(L("Drag the ⚙ button and the shortcut bar to move them"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                Button(L("Reset to defaults")) {
                    hud.resetDefaults()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button(L("Done")) {
                    hud.isEditingLayout = false
                    hud.scheduleAutoHideIfNeeded()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.ultraThickMaterial, in: Capsule())
            .padding(.top, 14)
            Spacer()
        }
    }

    private var loadingSplashView: some View {
        ZStack {
            Color(red: 0.06, green: 0.05, blue: 0.08).ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                Image(systemName: "flame.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(.orange)
                Text(L("Slay the Spire · iOS Workshop edition"))
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                ProgressView(value: Double(hud.loadingPercent), total: 100.0)
                    .progressViewStyle(.linear)
                    .tint(.orange)
                    .frame(maxWidth: 320)
                Text("\(hud.loadingMessage) (\(hud.loadingPercent)%)")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.78))
                    .multilineTextAlignment(.center)
                Spacer()
                HStack(spacing: 12) {
                    Button(L("Mods / troubleshooting")) {
                        StS1WorkshopPresenter.present(initialTab: 0)
                    }
                    .buttonStyle(.bordered)
                    Button(L("Steam Workshop")) {
                        StS1WorkshopPresenter.present(initialTab: 1)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.bottom, 22)
            }
            .padding()
        }
    }

    private func fatalAlertOverlay(title: String, message: String) -> some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Label(title, systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(.red)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                HStack {
                    Button(L("Open mod manager")) {
                        hud.fatalTitle = nil
                        StS1WorkshopPresenter.present(initialTab: 0)
                    }
                    .buttonStyle(.borderedProminent)
                    Button(L("View log")) {
                        sts1_set_workshop_paused(1)
                        hud.showDiagnostics = true
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(22)
            .frame(maxWidth: 440)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
    }
}

// MARK: - Quick Settings Panel

/// Icon and text for a button. Use instead of Label for buttons in a Form or List: there, Label tints its icon with
/// the accent colour, which makes it invisible on a filled (.borderedProminent) button, and pads it into a column.
struct StS1ButtonLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(title)
        }
    }
}

/// Icon above text, so all three fit on one line at equal widths. Not a Label: inside a Form, Label puts the icon
/// in its own wide column and tints it, which hid the Mods icon against its blue button.
private struct StS1ShortcutButton: View {
    let title: String
    let icon: String
    let tab: Int

    var body: some View {
        Button {
            StS1OverlayHost.shared.showQuickMenu = false
            StS1WorkshopPresenter.present(initialTab: tab)
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3)
                    .frame(height: 24)
                Text(title)
                    .font(.subheadline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}

private struct StS1QuickSettingsView: View {
    @ObservedObject private var hud = StS1OverlayHost.shared

    private var thermalLabel: String {
        switch hud.liveThermal {
        case 0: return L("Normal")
        case 1: return L("Warm")
        case 2: return L("Hot (frame rate lowered)")
        default: return L("Too hot (throttled)")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        StS1ShortcutButton(title: L("Mods"), icon: "shippingbox.fill", tab: 0)
                        StS1ShortcutButton(title: L("Workshop"), icon: "sparkles", tab: 1)
                        StS1ShortcutButton(title: L("Cloud saves"), icon: "icloud.fill", tab: 2)
                    }
                } header: {
                    Text(L("Mods and saves"))
                }

                Section {
                    Picker(L("Language"), selection: Binding(
                        get: { hud.config.uiLanguage ?? StS1UILanguage.system },
                        set: {
                            StS1UILanguage.apply($0)
                            hud.config.uiLanguage = $0
                            hud.saveConfig()
                        }
                    )) {
                        ForEach([StS1UILanguage.system] + StS1UILanguage.available, id: \.self) { code in
                            Text(StS1UILanguage.displayName(code)).tag(code)
                        }
                    }
                } footer: {
                    Text(L("Changes the app's own menus right away. The loading screen switches at the next launch. The game's own text has its own language setting in the game's Settings."))
                }

                Section {
                    Toggle(L("Tap to lift cards (same gesture as Android)"), isOn: Binding(
                        get: { hud.config.touchLiftEnabled },
                        set: { hud.config.touchLiftEnabled = $0; hud.saveConfig() }
                    ))
                    Picker(L("Tapping a lifted card"), selection: Binding(
                        get: { hud.config.retapAction },
                        set: { hud.config.retapAction = $0; hud.saveConfig() }
                    )) {
                        ForEach(StS1RetapAction.allCases) { act in
                            Text(act.title).tag(act.rawValue)
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("Lift height"))
                        Picker(L("Lift height"), selection: Binding(
                            get: { hud.config.liftHeightPercent },
                            set: { hud.config.liftHeightPercent = $0; hud.saveConfig() }
                        )) {
                            ForEach([0, 25, 50, 75, 100], id: \.self) { pct in
                                Text("\(pct)%").tag(pct)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    Picker(L("Inspect a card or relic"), selection: Binding(
                        get: { hud.config.inspectGesture ?? "doubleTap" },
                        set: { hud.config.inspectGesture = $0; hud.saveConfig() }
                    )) {
                        Text(L("Double tap")).tag("doubleTap")
                        Text(L("Touch and hold")).tag("hold")
                    }
                    Toggle(L("Two-finger tap to right-click"), isOn: Binding(
                        get: { hud.config.twoFingerInspect },
                        set: { hud.config.twoFingerInspect = $0; hud.saveConfig() }
                    ))
                    Toggle(L("Hide enemy info pop-ups while aiming a card"), isOn: Binding(
                        get: { hud.config.hideEnemyPanelWhileTargeting },
                        set: { hud.config.hideEnemyPanelWhileTargeting = $0; hud.saveConfig() }
                    ))
                    Toggle(L("Show a dot where you tap"), isOn: Binding(
                        get: { hud.config.showTapDot ?? true },
                        set: { hud.config.showTapDot = $0; hud.saveConfig() }
                    ))
                } header: {
                    Text(L("Touch and card play"))
                } footer: {
                    Text(L("With “Tap to lift cards” on, tap a card to lift and preview it, then drag it up to play. No long press needed.") + "\n\n" + L("Inspecting works in card rewards and the shop. While inspecting, tap the card to switch its upgrade preview on or off, and tap outside it to close.") + "\n\n" + L("A right-click cancels aiming a card or potion, and some mods use it."))
                }

                Section(L("Performance and display")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("Frame rate cap"))
                        Picker(L("Frame rate cap"), selection: Binding(
                            get: { hud.config.targetFpsMode },
                            set: { hud.config.targetFpsMode = $0; hud.saveConfig() }
                        )) {
                            Text("30 Hz").tag(1)
                            Text("60 Hz").tag(0)
                            Text("120 Hz").tag(2)
                        }
                        .pickerStyle(.segmented)
                    }

                    Toggle(L("Thermal guard (caps frame rate when hot or low on battery)"), isOn: Binding(
                        get: { hud.config.autoThermalGuard },
                        set: { hud.config.autoThermalGuard = $0; hud.saveConfig() }
                    ))

                    Picker(L("Render resolution (applies instantly)"), selection: Binding(
                        get: { hud.config.renderResolutionMode },
                        set: { hud.config.renderResolutionMode = $0; hud.saveConfig() }
                    )) {
                        ForEach(StS1ResolutionMode.allCases) { m in
                            Text(m.title).tag(m.rawValue)
                        }
                    }

                    // iPads have no Dynamic Island and only slightly rounded corners: the game uses the whole screen.
                    if UIDevice.current.userInterfaceIdiom != .pad {
                        StS1InsetSlider(
                            title: L("Keep clear of Dynamic Island"),
                            value: hud.config.effectiveSafeAreaPercent,
                            set: { hud.config.safeAreaPercent = $0 },
                            commit: { hud.saveConfig() }
                        )
                        StS1InsetSlider(
                            title: L("Keep clear of rounded corners (other side)"),
                            value: hud.config.effectiveCornerInsetPercent,
                            set: { hud.config.cornerInsetPercent = $0 },
                            commit: { hud.saveConfig() }
                        )
                        Text(L("Screen edge settings take effect the next time the app starts."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Label("\(hud.liveFps) FPS (\(hud.liveFrameMs)ms)", systemImage: "speedometer")
                        Spacer()
                        Text("\(hud.liveFootprintMb)/\(hud.livePhysicalMb) MB · \(thermalLabel)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if hud.controllerConnected {
                        Label(L("Game controller connected (GCController)"), systemImage: "gamecontroller.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }

                Section {
                    Picker(L("Show the settings button"), selection: Binding(
                        get: { hud.config.gearMode },
                        set: { hud.config.gearMode = $0; hud.saveConfig(); hud.scheduleAutoHideIfNeeded() }
                    )) {
                        ForEach(StS1GearMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    Toggle(L("Show mod shortcut bar (F1 / Tab / Esc / keyboard)"), isOn: Binding(
                        get: { hud.config.showHotkeyBar },
                        set: { hud.config.showHotkeyBar = $0; hud.saveConfig() }
                    ))
                    HStack {
                        Button(L("Move buttons")) {
                            hud.showQuickMenu = false
                            hud.isEditingLayout = true
                        }
                        Spacer()
                        Button(L("Reset to defaults"), role: .destructive) {
                            hud.resetDefaults()
                        }
                    }
                    Button {
                        hud.showQuickMenu = false
                        sts1_set_workshop_paused(1)
                        hud.showDiagnostics = true
                    } label: {
                        Label(L("View log and compat report"), systemImage: "doc.text.magnifyingglass")
                    }
                } header: {
                    Text(L("Floating buttons and debugging"))
                } footer: {
                    Text(L("The settings button hides again after 3 seconds. It always shows for 10 seconds when the game starts."))
                }
            }
            .navigationTitle(L("Quick settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Close")) {
                        hud.showQuickMenu = false
                        hud.scheduleAutoHideIfNeeded()
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.45), radius: 18, y: 6)
    }
}

// MARK: - Diagnostics & Log Viewer

struct StS1DiagnosticsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedFile = 0
    @State private var logText = ""

    private var docs: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private func loadSelected() {
        let name: String
        switch selectedFile {
        case 1: name = "mods_compat_report.json"
        case 2: name = "sts1-crash.log"
        default: name = "sts1-ios.log"
        }
        let url = docs.appendingPathComponent(name)
        if let txt = try? String(contentsOf: url, encoding: .utf8) {
            logText = String(txt.suffix(24000))
        } else {
            logText = L("(%@ is empty)", name)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker(L("File"), selection: $selectedFile) {
                    Text(L("Log")).tag(0)
                    Text(L("AutoCompat report")).tag(1)
                    Text(L("Crash log")).tag(2)
                }
                .pickerStyle(.segmented)
                .padding()

                ScrollView {
                    Text(logText)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            }
            .navigationTitle(L("Diagnostics and logs"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(L("Copy all")) {
                        UIPasteboard.general.string = logText
                    }
                }
            }
            .onAppear(perform: loadSelected)
            .onChange(of: selectedFile) { _ in loadSelected() }
        }
    }
}

// MARK: - Screen Edge Slider

/// 0-100% slider that updates the config live and saves once the drag ends.
private struct StS1InsetSlider: View {
    let title: String
    let value: Int
    let set: (Int) -> Void
    let commit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value)%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(get: { Double(value) }, set: { set(Int($0.rounded())) }),
                in: 0...100,
                step: 5,
                onEditingChanged: { editing in if !editing { commit() } }
            )
        }
    }
}
