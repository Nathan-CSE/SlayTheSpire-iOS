import Foundation
import Security
import SwiftUI
import UIKit

// MARK: - Bridge Logging & Config Compatibility

enum SteamLog {
    static let tracing = ProcessInfo.processInfo.environment["STS1_STEAM_TRACE"] == "1"

    static func trace(_ message: @autoclosure () -> String) {
        guard tracing else { return }
        emit("[steam-trace] " + message())
    }

    static func event(_ message: String) {
        emit(message)
    }

    private static func emit(_ line: String) {
        line.withCString { ptr in
            sts1_bridge_log(ptr)
        }
    }
}

enum MadeiraConfig {
    private static let prefix = "sts1ios.steam.cfg."

    static func get(_ key: String) -> String? {
        UserDefaults.standard.string(forKey: prefix + key)
    }

    static func set(_ key: String, _ value: String?) {
        if let value {
            UserDefaults.standard.set(value, forKey: prefix + key)
        } else {
            UserDefaults.standard.removeObject(forKey: prefix + key)
        }
    }
}

enum SteamInstallFiles {
    nonisolated static func safeRelativePath(_ name: String, folded: inout [String: String]) -> String? {
        let parts = name.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        guard !parts.isEmpty, parts.count <= 64, name.utf8.count < 1024,
              !parts.contains(where: {
                  $0 == "." || $0 == ".." || $0.contains(":")
                      || $0.unicodeScalars.contains(where: { $0.value < 0x20 })
              }) else { return nil }
        var built: [String] = []
        for (index, part) in parts.enumerated() {
            if index == parts.count - 1 { built.append(part); break }
            let key = (built + [part]).joined(separator: "/").lowercased()
            if let existing = folded[key] {
                built = existing.split(separator: "/").map(String.init)
            } else {
                built.append(part)
                folded[key] = built.joined(separator: "/")
            }
        }
        return built.joined(separator: "/")
    }

    nonisolated static func safeFolderName(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/").last.map(String.init) ?? ""
        guard !cleaned.isEmpty, cleaned != ".", cleaned != "..", !cleaned.contains(":"),
              !cleaned.unicodeScalars.contains(where: { $0.value < 0x20 }) else { return "app" }
        return cleaned
    }
}

// MARK: - Token Storage (Keychain + LiveContainer Fallback)

final class SteamTokenStore {
    private let serviceName = "sts1ios.steam.tokens"

    struct StoredTokens: Codable {
        var accountName: String
        var refreshToken: String
        var accessToken: String
        var steamID: UInt64
        var verifiedAppID: UInt32?
        var savedAt: Date
    }

    private var fallbackURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent(".sts1_steam_session.dat")
    }

    func saveTokens(
        accountName: String,
        refreshToken: String,
        accessToken: String,
        steamID: UInt64,
        verifiedAppID: UInt32? = nil
    ) {
        let existing = loadTokens()
        let resolvedSteamID = steamID != 0
            ? steamID
            : (existing?.accountName.caseInsensitiveCompare(accountName) == .orderedSame ? (existing?.steamID ?? 0) : 0)
        let resolvedAppID = verifiedAppID
            ?? (existing?.accountName.caseInsensitiveCompare(accountName) == .orderedSame ? existing?.verifiedAppID : nil)
        let tokens = StoredTokens(
            accountName: accountName,
            refreshToken: refreshToken,
            accessToken: accessToken,
            steamID: resolvedSteamID,
            verifiedAppID: resolvedAppID,
            savedAt: Date()
        )
        guard let data = try? JSONEncoder().encode(tokens) else { return }

        writeKeychainData(data)
        writeContainerTokenFile(data)
    }

    func updateVerifiedAccount(accountName: String, steamID: UInt64, appID: UInt32) {
        guard var tokens = loadTokens(),
              tokens.accountName.caseInsensitiveCompare(accountName) == .orderedSame else { return }
        guard tokens.steamID != steamID || tokens.verifiedAppID != appID else { return }
        tokens.steamID = steamID
        tokens.verifiedAppID = appID
        guard let data = try? JSONEncoder().encode(tokens) else { return }
        writeKeychainData(data)
        writeContainerTokenFile(data)
    }

    func loadTokens() -> StoredTokens? {
        let keychainTokens = loadKeychainTokens()
        let fileTokens = loadContainerFileTokens()

        if let kc = keychainTokens {
            // Keep container backup populated across LiveContainer re-signs/TeamID switches
            // as long as the backup matches the current session or is missing.
            if fileTokens == nil || fileTokens?.refreshToken != kc.refreshToken || fileTokens?.verifiedAppID != kc.verifiedAppID {
                if let data = try? JSONEncoder().encode(kc) {
                    writeContainerTokenFile(data)
                }
            }
            return kc
        }

        if let ft = fileTokens {
            // Recover Keychain automatically after a cert/TeamID change when Documents/ persisted.
            if let data = try? JSONEncoder().encode(ft) {
                writeKeychainData(data)
            }
            return ft
        }
        return nil
    }

    func clearTokens() {
        deleteKeychainItem()
        try? FileManager.default.removeItem(at: fallbackURL)
    }

    var hasTokens: Bool { loadTokens() != nil }

    private func loadKeychainTokens() -> StoredTokens? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: "steam_tokens",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data,
           let tokens = try? JSONDecoder().decode(StoredTokens.self, from: data) {
            return tokens
        }
        return nil
    }

    private func loadContainerFileTokens() -> StoredTokens? {
        guard let data = try? Data(contentsOf: fallbackURL),
              let tokens = try? JSONDecoder().decode(StoredTokens.self, from: data) else {
            return nil
        }
        return tokens
    }

    private func writeKeychainData(_ data: Data) {
        deleteKeychainItem()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: "steam_tokens",
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecSuccess {
            SteamLog.trace("Tokens saved to Keychain")
        } else {
            SteamLog.event("[steam-signin] keychain returned \(status); relying on container token file")
        }
    }

    private func writeContainerTokenFile(_ data: Data) {
        do {
            try data.write(to: fallbackURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fallbackURL.path)
        } catch {
            SteamLog.event("[steam-signin] fallback token write failed")
        }
    }

    private func deleteKeychainItem() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: "steam_tokens",
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Steam Sign-In Model & View

enum SteamSignIn {
    static let didChange = Notification.Name("StS1SteamSignInDidChange")

    static var isEnabled: Bool { true }
    static var isSignedIn: Bool { credentialsForDock() != nil }
    static var accountName: String? { credentialsForDock()?.accountName }

    static func credentialsForDock() -> (accountName: String, refreshToken: String)? {
        guard let tokens = SteamTokenStore().loadTokens() else { return nil }
        return usable(accountName: tokens.accountName, refreshToken: tokens.refreshToken, now: Date())
    }

    static func verifiedLicense(for accountName: String, appID: UInt32) -> UInt64? {
        guard let tokens = SteamTokenStore().loadTokens(),
              usable(accountName: tokens.accountName, refreshToken: tokens.refreshToken, now: Date()) != nil,
              tokens.accountName.caseInsensitiveCompare(accountName) == .orderedSame,
              tokens.verifiedAppID == appID,
              tokens.steamID != 0 else {
            return nil
        }
        return tokens.steamID
    }

    static func recordVerifiedLicense(accountName: String, steamID: UInt64, appID: UInt32) {
        SteamTokenStore().updateVerifiedAccount(accountName: accountName, steamID: steamID, appID: appID)
    }

    static func isSessionInvalidated(_ error: Error) -> Bool {
        switch error {
        case SteamError.accountDisabled, SteamError.invalidCredentials:
            return true
        case SteamError.logonDenied(let code):
            return SteamError.signInExpiredCodes.contains(code)
        default:
            return credentialsForDock() == nil
        }
    }

    static func signOut() {
        SteamTokenStore().clearTokens()
        SteamLog.event("[steam-signin] signed out")
        notifyChange()
    }

    static func store(accountName: String, refreshToken: String, accessToken: String) -> Bool {
        let store = SteamTokenStore()
        store.saveTokens(accountName: accountName, refreshToken: refreshToken, accessToken: accessToken, steamID: 0)
        let saved = store.loadTokens()?.refreshToken == refreshToken
        notifyChange()
        return saved
    }

    static func usable(accountName: String, refreshToken: String, now: Date) -> (accountName: String, refreshToken: String)? {
        let name = accountName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !refreshToken.isEmpty else { return nil }
        if let exp = expiry(of: refreshToken), exp <= now { return nil }
        return (name, refreshToken)
    }

    static func expiry(of token: String) -> Date? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[1].utf8.count <= 8192 else { return nil }
        var encoded = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        encoded += String(repeating: "=", count: (4 - encoded.count % 4) % 4)
        guard let data = Data(base64Encoded: encoded),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exp = json["exp"] as? NSNumber else { return nil }
        return Date(timeIntervalSince1970: exp.doubleValue)
    }

    private static func notifyChange() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: didChange, object: nil) }
    }

    static func message(_ error: Error) -> String {
        if let steam = error as? SteamError, let text = steam.errorDescription { return text }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost: return L("No internet connection. Check your network and try again.")
            case .timedOut: return L("Connecting to Steam timed out. Try again later.")
            default: return L("Network error (%@). Try again.", url.code.rawValue)
            }
        }
        return error.localizedDescription
    }

    static func reason(_ error: Error) -> String {
        switch error {
        case SteamError.invalidCredentials: return "credentials"
        case SteamError.rateLimited: return "rate-limited"
        case SteamError.accountDisabled: return "disabled"
        case SteamError.authSessionExpired: return "expired"
        case SteamError.qrCodeExpired: return "qr-expired"
        case SteamError.rsaKeyFetchFailed: return "rsa"
        case SteamError.protobufError: return "protobuf"
        case SteamError.authenticationFailed: return "refused"
        case let url as URLError: return "url-\(url.code.rawValue)"
        default: return String(describing: type(of: error))
        }
    }
}

@MainActor
final class SteamSignInModel: ObservableObject {
    static let shared = SteamSignInModel()

    enum SignInMethod: String { case password, qr }

    @Published private(set) var accountName: String?
    @Published private(set) var qrImage: UIImage?
    @Published private(set) var qrLink: URL?
    @Published private(set) var guardPrompt: SteamGuardPrompt?
    @Published private(set) var signInBusy = false
    @Published var signInError: String?

    private let credentials = SteamCredentialAuth()
    private let qr = SteamQRAuth()
    private var signInTask: Task<Void, Never>?

    var signedIn: Bool { accountName != nil }

    init() { refresh() }

    func refresh() { accountName = SteamSignIn.accountName }

    func beginQR() {
        cancelSignIn()
        signInBusy = true; signInError = nil
        qr.onNewChallenge = { [weak self] image, url in
            self?.qrImage = image; self?.qrLink = URL(string: url)
        }
        signInTask = Task { @MainActor in
            do {
                let image = try await qr.beginQRAuth()
                qrImage = image
                if case .showingQR(_, let url) = qr.authState { qrLink = URL(string: url) }
                signInBusy = false
                let tokens = try await qr.pollForConfirmation()
                finishSignIn(account: tokens.accountName, refresh: tokens.refreshToken, access: tokens.accessToken, method: "qr")
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { failSignIn(error, method: "qr") }
            }
        }
    }

    func signIn(account: String, password: String) {
        cancelSignIn()
        let name = account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !password.isEmpty else { return }
        signInBusy = true; signInError = nil
        signInTask = Task { @MainActor in
            do {
                let prompt = try await credentials.begin(username: name, password: password)
                guardPrompt = prompt
                signInBusy = prompt == nil
                let tokens = try await credentials.pollForTokens()
                finishSignIn(account: tokens.accountName, refresh: tokens.refreshToken, access: tokens.accessToken, method: "password")
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { failSignIn(error, method: "password") }
            }
        }
    }

    func submitGuardCode(_ code: String) {
        guard let type = guardPrompt?.codeType, !code.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        signInBusy = true; signInError = nil
        Task { @MainActor in
            do { try await credentials.submitSteamGuardCode(code, type: type) }
            catch { signInError = SteamSignIn.message(error); signInBusy = false }
        }
    }

    func cancelSignIn() {
        signInTask?.cancel(); signInTask = nil
        qr.cancel(); qr.onNewChallenge = nil
        qrImage = nil; qrLink = nil; guardPrompt = nil; signInBusy = false
    }

    func signOut() {
        cancelSignIn()
        SteamSignIn.signOut()
        refresh()
    }

    private func failSignIn(_ error: Error, method: String) {
        signInError = SteamSignIn.message(error)
        signInBusy = false; guardPrompt = nil; qrImage = nil; qrLink = nil
        SteamLog.event("[steam-signin] sign-in failed method=\(method) reason=\(SteamSignIn.reason(error))")
    }

    private func finishSignIn(account: String, refresh: String, access: String, method: String) {
        signInTask = nil; qr.onNewChallenge = nil
        qrImage = nil; qrLink = nil; guardPrompt = nil; signInBusy = false
        guard SteamSignIn.store(accountName: account, refreshToken: refresh, accessToken: access) else {
            signInError = L("Steam accepted the sign-in, but the sign-in token couldn't be saved on this device.")
            return
        }
        signInError = nil
        self.refresh()
        SteamLog.event("[steam-signin] signed in method=\(method)")
    }
}

struct SteamSignInView: View {
    @ObservedObject private var steam = SteamSignInModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var method: SteamSignInModel.SignInMethod = UIDevice.current.userInterfaceIdiom == .pad ? .qr : .password
    @State private var account = ""
    @State private var password = ""
    @State private var code = ""
    @FocusState private var focus: Field?
    private enum Field { case account, password, code }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(L("Sign in to Steam"), systemImage: "person.crop.circle.fill").font(.title3.bold())
                        Text(L("Used only to verify your Slay the Spire licence and to subscribe to and download Workshop mods."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }.padding(.vertical, 2)
                }
                if let name = steam.accountName {
                    Section {
                        LabeledContent(L("Account"), value: name)
                        Button(L("Sign out"), role: .destructive) { steam.signOut() }
                    }
                } else if let prompt = steam.guardPrompt {
                    guardSection(prompt)
                } else {
                    Section {
                        Picker(L("Sign-in method"), selection: $method) {
                            Text(L("Username & password")).tag(SteamSignInModel.SignInMethod.password)
                            Text(L("QR code / Steam app")).tag(SteamSignInModel.SignInMethod.qr)
                        }.pickerStyle(.segmented)
                    }
                    if method == .password { passwordSection } else { qrSection }
                }
                if let error = steam.signInError {
                    Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                }
                Section {
                    Text(L("Your password is encrypted and sent only to Steam's own sign-in service, and is never stored. The sign-in token is kept only in this app's private storage; sign out to delete it."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(L("Steam sign-in"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(steam.signedIn ? L("Done") : L("Cancel")) { steam.cancelSignIn(); dismiss() }
                }
            }
            .onAppear {
                steam.refresh(); steam.signInError = nil
                guard !steam.signedIn else { return }
                if method == .qr { steam.beginQR() } else { focus = .account }
            }
            .onChange(of: method) { value in
                steam.signInError = nil
                guard !steam.signedIn else { return }
                if value == .qr { steam.beginQR() } else { steam.cancelSignIn(); focus = .account }
            }
            .onChange(of: steam.accountName) { name in
                if name != nil { dismiss() }
            }
            .onChange(of: steam.guardPrompt) { prompt in
                if prompt?.codeType != nil { focus = .code }
            }
            .onDisappear { if !steam.signedIn { steam.cancelSignIn() } }
        }
    }

    private var passwordSection: some View {
        Section {
            TextField(L("Steam account name (not email)"), text: $account)
                .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($focus, equals: .account).submitLabel(.next).onSubmit { focus = .password }
            SecureField(L("Password"), text: $password)
                .textContentType(.password).focused($focus, equals: .password)
                .submitLabel(.go).onSubmit(submit)
            Button(action: submit) {
                HStack {
                    Text(L("Sign in")).fontWeight(.semibold)
                    if steam.signInBusy { Spacer(); ProgressView() }
                }
            }.disabled(account.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty || steam.signInBusy)
        } footer: {
            Text(L("Use your Steam sign-in name (not your profile name or email)."))
        }
    }

    private func submit() {
        guard !account.isEmpty, !password.isEmpty, !steam.signInBusy else { return }
        steam.signIn(account: account, password: password)
        password = ""
    }

    private func guardSection(_ prompt: SteamGuardPrompt) -> some View {
        Section(L("Steam Guard")) {
            if let type = prompt.codeType {
                Text(type == .device
                     ? L("Enter the Steam Guard code shown in the Steam app.")
                     : (prompt.hint.isEmpty ? L("Enter the code Steam emailed you.") : L("Enter the code Steam emailed you (%@).", prompt.hint)))
                TextField(L("Code"), text: $code)
                    .textContentType(.oneTimeCode).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .font(.title3.monospaced()).focused($focus, equals: .code)
                    .submitLabel(.go).onSubmit { steam.submitGuardCode(code) }
                Button {
                    steam.submitGuardCode(code)
                } label: {
                    HStack { Text(L("Continue")).fontWeight(.semibold); if steam.signInBusy { Spacer(); ProgressView() } }
                }.disabled(code.trimmingCharacters(in: .whitespaces).count < 5 || steam.signInBusy)
            }
            if prompt.canApprove {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(L("Or tap “Approve sign-in” in the Steam app")).foregroundStyle(.secondary)
                }
            }
            Button(L("Start over"), role: .cancel) { code = ""; steam.cancelSignIn() }
        }
    }

    private var qrSection: some View {
        Section {
            if let image = steam.qrImage {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                    .frame(maxWidth: 220).padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                    .frame(maxWidth: .infinity)
                Text(L("Scan with the Steam app on another device, or tap below to confirm in the Steam app on this phone."))
                    .font(.footnote)
                if let link = steam.qrLink {
                    Button { UIApplication.shared.open(link) } label: {
                        Label(L("Open in the Steam app"), systemImage: "arrow.up.forward.app")
                    }
                }
                HStack(spacing: 12) { ProgressView(); Text(L("Waiting for the Steam app to confirm…")).foregroundStyle(.secondary) }
            } else if steam.signInBusy {
                HStack(spacing: 12) { ProgressView(); Text(L("Getting the sign-in QR code…")).foregroundStyle(.secondary) }
            } else {
                Button(L("Refresh QR code")) { steam.beginQR() }
            }
        }
    }
}
