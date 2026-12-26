import Foundation
import CommonCrypto
import Security
import SwiftUI
import zlib

// MARK: - Protobuf Helpers (Proto2 Explicit Presence)

private extension ProtobufEncoder {
    mutating func writeBoolAlways(fieldNumber: UInt32, value: Bool) {
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(value ? 1 : 0)
    }

    mutating func writeUInt32Always(fieldNumber: UInt32, value: UInt32) {
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(UInt64(value))
    }

    mutating func writeUInt64Always(fieldNumber: UInt32, value: UInt64) {
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(value)
    }
}

// MARK: - Steam Cloud Protobuf Messages (Valve steammessages_cloud.proto)

private struct SteamCloudHTTPHeader: Equatable, Sendable {
    var name: String = ""
    var value: String = ""

    static func deserialize(from data: Data) throws -> Self {
        var decoder = ProtobufDecoder(data)
        var msg = Self()
        while let tag = try decoder.readTag() {
            switch tag.fieldNumber {
            case 1: msg.name = try decoder.readString()
            case 2: msg.value = try decoder.readString()
            default: try decoder.skip(wireType: tag.wireType)
            }
        }
        return msg
    }
}

private struct CCloud_GetAppFileChangelist_Request {
    var appID: UInt32
    var syncedChangeNumber: UInt64 = 0

    func serialize() -> Data {
        var enc = ProtobufEncoder()
        enc.writeUInt32(fieldNumber: 1, value: appID)
        enc.writeUInt64Always(fieldNumber: 2, value: syncedChangeNumber)
        return enc.data
    }
}

private struct CCloud_AppFileInfo: Sendable {
    var fileName: String = ""
    var shaFile: Data = Data()
    var timeStamp: UInt64 = 0
    var rawFileSize: UInt32 = 0
    /// ECloudStoragePersistState: 0 = Persisted, 1 = Forgotten, 2 = Deleted
    var persistState: Int32 = 0
    var platformsToSync: UInt32 = 0xFFFFFFFF
    var pathPrefixIndex: UInt32? = nil
    var machineNameIndex: UInt32? = nil
    var reuploadRequested: Bool = false

    static func deserialize(from data: Data) throws -> Self {
        var decoder = ProtobufDecoder(data)
        var msg = Self()
        while let tag = try decoder.readTag() {
            switch tag.fieldNumber {
            case 1: msg.fileName = try decoder.readString()
            case 2: msg.shaFile = try decoder.readBytes()
            case 3: msg.timeStamp = try decoder.readVarint()
            case 4: msg.rawFileSize = UInt32(truncatingIfNeeded: try decoder.readVarint())
            case 5: msg.persistState = Int32(truncatingIfNeeded: try decoder.readVarint())
            case 6: msg.platformsToSync = UInt32(truncatingIfNeeded: try decoder.readVarint())
            case 7: msg.pathPrefixIndex = UInt32(truncatingIfNeeded: try decoder.readVarint())
            case 8: msg.machineNameIndex = UInt32(truncatingIfNeeded: try decoder.readVarint())
            case 9: msg.reuploadRequested = (try decoder.readVarint()) != 0
            default: try decoder.skip(wireType: tag.wireType)
            }
        }
        return msg
    }
}

private struct CCloud_GetAppFileChangelist_Response: Sendable {
    var currentChangeNumber: UInt64 = 0
    var files: [CCloud_AppFileInfo] = []
    var isOnlyDelta: Bool = false
    var pathPrefixes: [String] = []
    var machineNames: [String] = []
    var appBuildIDHWM: UInt64 = 0

    static func deserialize(from data: Data) throws -> Self {
        var decoder = ProtobufDecoder(data)
        var msg = Self()
        while let tag = try decoder.readTag() {
            switch tag.fieldNumber {
            case 1: msg.currentChangeNumber = try decoder.readVarint()
            case 2: msg.files.append(try CCloud_AppFileInfo.deserialize(from: try decoder.readBytes()))
            case 3: msg.isOnlyDelta = (try decoder.readVarint()) != 0
            case 4: msg.pathPrefixes.append(try decoder.readString())
            case 5: msg.machineNames.append(try decoder.readString())
            case 6: msg.appBuildIDHWM = try decoder.readVarint()
            default: try decoder.skip(wireType: tag.wireType)
            }
        }
        return msg
    }
}

private struct CCloud_ClientGetAppQuotaUsage_Request {
    var appID: UInt32

    func serialize() -> Data {
        var enc = ProtobufEncoder()
        enc.writeUInt32(fieldNumber: 1, value: appID)
        return enc.data
    }
}

struct CloudQuotaInfo: Equatable, Sendable {
    var existingFiles: UInt32 = 0
    var existingBytes: UInt64 = 0
    var maxNumFiles: UInt32 = 0
    var maxNumBytes: UInt64 = 0

    static func deserialize(from data: Data) throws -> Self {
        var decoder = ProtobufDecoder(data)
        var msg = Self()
        while let tag = try decoder.readTag() {
            switch tag.fieldNumber {
            case 1: msg.existingFiles = UInt32(truncatingIfNeeded: try decoder.readVarint())
            case 2: msg.existingBytes = try decoder.readVarint()
            case 3: msg.maxNumFiles = UInt32(truncatingIfNeeded: try decoder.readVarint())
            case 4: msg.maxNumBytes = try decoder.readVarint()
            default: try decoder.skip(wireType: tag.wireType)
            }
        }
        return msg
    }
}

private struct CCloud_GetClientEncryptionKey_Response: Sendable {
    var key: Data = Data()
    var crc: Int32 = 0

    static func deserialize(from data: Data) throws -> Self {
        var decoder = ProtobufDecoder(data)
        var msg = Self()
        while let tag = try decoder.readTag() {
            switch tag.fieldNumber {
            case 1: msg.key = try decoder.readBytes()
            case 2: msg.crc = Int32(truncatingIfNeeded: try decoder.readVarint())
            default: try decoder.skip(wireType: tag.wireType)
            }
        }
        return msg
    }
}

private struct CCloud_ClientFileDownload_Request {
    var appID: UInt32
    var filename: String
    var realm: UInt32 = 1 // k_ESteamRealmGlobal
    var forceProxy: Bool = false

    func serialize() -> Data {
        var enc = ProtobufEncoder()
        enc.writeUInt32(fieldNumber: 1, value: appID)
        enc.writeString(fieldNumber: 2, value: filename)
        if realm != 0 {
            enc.writeUInt32(fieldNumber: 3, value: realm)
        }
        enc.writeBool(fieldNumber: 4, value: forceProxy)
        return enc.data
    }
}

private struct CCloud_ClientFileDownload_Response: Sendable {
    var appID: UInt32 = 0
    var fileSize: UInt32 = 0
    var rawFileSize: UInt32 = 0
    var shaFile: Data = Data()
    var timeStamp: UInt64 = 0
    var isExplicitDelete: Bool = false
    var urlHost: String = ""
    var urlPath: String = ""
    var useHTTPS: Bool = true
    var requestHeaders: [SteamCloudHTTPHeader] = []
    var encrypted: Bool = false

    static func deserialize(from data: Data) throws -> Self {
        var decoder = ProtobufDecoder(data)
        var msg = Self()
        while let tag = try decoder.readTag() {
            switch tag.fieldNumber {
            case 1: msg.appID = UInt32(truncatingIfNeeded: try decoder.readVarint())
            case 2: msg.fileSize = UInt32(truncatingIfNeeded: try decoder.readVarint())
            case 3: msg.rawFileSize = UInt32(truncatingIfNeeded: try decoder.readVarint())
            case 4: msg.shaFile = try decoder.readBytes()
            case 5: msg.timeStamp = try decoder.readVarint()
            case 6: msg.isExplicitDelete = (try decoder.readVarint()) != 0
            case 7: msg.urlHost = try decoder.readString()
            case 8: msg.urlPath = try decoder.readString()
            case 9: msg.useHTTPS = (try decoder.readVarint()) != 0
            case 10: msg.requestHeaders.append(try SteamCloudHTTPHeader.deserialize(from: try decoder.readBytes()))
            case 11: msg.encrypted = (try decoder.readVarint()) != 0
            default: try decoder.skip(wireType: tag.wireType)
            }
        }
        return msg
    }
}

private struct CCloud_BeginAppUploadBatch_Request {
    var appID: UInt32
    var machineName: String
    var filesToUpload: [String]
    var filesToDelete: [String] = []
    var clientID: UInt64 = 0
    var appBuildID: UInt64 = 0

    func serialize() -> Data {
        var enc = ProtobufEncoder()
        enc.writeUInt32(fieldNumber: 1, value: appID)
        enc.writeString(fieldNumber: 2, value: machineName)
        for path in filesToUpload {
            enc.writeString(fieldNumber: 3, value: path)
        }
        for path in filesToDelete {
            enc.writeString(fieldNumber: 4, value: path)
        }
        enc.writeUInt64(fieldNumber: 5, value: clientID)
        enc.writeUInt64(fieldNumber: 6, value: appBuildID)
        return enc.data
    }
}

private struct CCloud_BeginAppUploadBatch_Response: Sendable {
    var batchID: UInt64 = 0
    var appChangeNumber: UInt64 = 0

    static func deserialize(from data: Data) throws -> Self {
        var decoder = ProtobufDecoder(data)
        var msg = Self()
        while let tag = try decoder.readTag() {
            switch tag.fieldNumber {
            case 1: msg.batchID = try decoder.readVarint()
            case 4: msg.appChangeNumber = try decoder.readVarint()
            default: try decoder.skip(wireType: tag.wireType)
            }
        }
        return msg
    }
}

private struct CCloud_ClientBeginFileUpload_Request {
    var appID: UInt32
    var fileSize: UInt32
    var rawFileSize: UInt32
    var fileSha: Data
    var timeStamp: UInt64
    var filename: String
    var platformsToSync: UInt32 = 0xFFFFFFFF
    var cellID: UInt32 = 0
    var canEncrypt: Bool = false
    var isSharedFile: Bool = false
    var uploadBatchID: UInt64

    func serialize() -> Data {
        var enc = ProtobufEncoder()
        enc.writeUInt32(fieldNumber: 1, value: appID)
        enc.writeUInt32Always(fieldNumber: 2, value: fileSize)
        enc.writeUInt32Always(fieldNumber: 3, value: rawFileSize)
        enc.writeBytes(fieldNumber: 4, value: fileSha)
        enc.writeUInt64(fieldNumber: 5, value: timeStamp)
        enc.writeString(fieldNumber: 6, value: filename)
        enc.writeUInt32(fieldNumber: 7, value: platformsToSync)
        enc.writeUInt32(fieldNumber: 9, value: cellID)
        enc.writeBoolAlways(fieldNumber: 10, value: canEncrypt)
        enc.writeBool(fieldNumber: 11, value: isSharedFile)
        enc.writeUInt64(fieldNumber: 13, value: uploadBatchID)
        return enc.data
    }
}

private struct ClientCloudFileUploadBlockDetails: Sendable {
    var urlHost: String = ""
    var urlPath: String = ""
    var useHTTPS: Bool = true
    /// EHTTPMethod: 1=GET, 2=HEAD, 3=POST, 4=PUT, 5=DELETE, 6=OPTIONS, 7=PATCH
    var httpMethod: Int32 = 4
    var requestHeaders: [SteamCloudHTTPHeader] = []
    var blockOffset: UInt64 = 0
    var blockLength: UInt32 = 0
    var explicitBodyData: Data = Data()
    var mayParallelize: Bool = false

    var httpMethodString: String {
        switch httpMethod {
        case 1: return "GET"
        case 2: return "HEAD"
        case 3: return "POST"
        case 4: return "PUT"
        case 5: return "DELETE"
        case 6: return "OPTIONS"
        case 7: return "PATCH"
        default: return "PUT"
        }
    }

    static func deserialize(from data: Data) throws -> Self {
        var decoder = ProtobufDecoder(data)
        var msg = Self()
        while let tag = try decoder.readTag() {
            switch tag.fieldNumber {
            case 1: msg.urlHost = try decoder.readString()
            case 2: msg.urlPath = try decoder.readString()
            case 3: msg.useHTTPS = (try decoder.readVarint()) != 0
            case 4: msg.httpMethod = Int32(truncatingIfNeeded: try decoder.readVarint())
            case 5: msg.requestHeaders.append(try SteamCloudHTTPHeader.deserialize(from: try decoder.readBytes()))
            case 6: msg.blockOffset = try decoder.readVarint()
            case 7: msg.blockLength = UInt32(truncatingIfNeeded: try decoder.readVarint())
            case 8: msg.explicitBodyData = try decoder.readBytes()
            case 9: msg.mayParallelize = (try decoder.readVarint()) != 0
            default: try decoder.skip(wireType: tag.wireType)
            }
        }
        return msg
    }
}

private struct CCloud_ClientBeginFileUpload_Response: Sendable {
    var encryptFile: Bool = false
    var blockRequests: [ClientCloudFileUploadBlockDetails] = []

    static func deserialize(from data: Data) throws -> Self {
        var decoder = ProtobufDecoder(data)
        var msg = Self()
        while let tag = try decoder.readTag() {
            switch tag.fieldNumber {
            case 1: msg.encryptFile = (try decoder.readVarint()) != 0
            case 2: msg.blockRequests.append(try ClientCloudFileUploadBlockDetails.deserialize(from: try decoder.readBytes()))
            default: try decoder.skip(wireType: tag.wireType)
            }
        }
        return msg
    }
}

private struct CCloud_ClientCommitFileUpload_Request {
    var transferSucceeded: Bool
    var appID: UInt32
    var fileSha: Data
    var filename: String

    func serialize() -> Data {
        var enc = ProtobufEncoder()
        enc.writeBoolAlways(fieldNumber: 1, value: transferSucceeded)
        enc.writeUInt32(fieldNumber: 2, value: appID)
        enc.writeBytes(fieldNumber: 3, value: fileSha)
        enc.writeString(fieldNumber: 4, value: filename)
        return enc.data
    }
}

private struct CCloud_ClientCommitFileUpload_Response: Sendable {
    var fileCommitted: Bool = false

    static func deserialize(from data: Data) throws -> Self {
        var decoder = ProtobufDecoder(data)
        var msg = Self()
        while let tag = try decoder.readTag() {
            switch tag.fieldNumber {
            case 1: msg.fileCommitted = (try decoder.readVarint()) != 0
            default: try decoder.skip(wireType: tag.wireType)
            }
        }
        return msg
    }
}

private struct CCloud_CompleteAppUploadBatch_Request {
    var appID: UInt32
    var batchID: UInt64
    var batchEResult: UInt32

    func serialize() -> Data {
        var enc = ProtobufEncoder()
        enc.writeUInt32(fieldNumber: 1, value: appID)
        enc.writeUInt64(fieldNumber: 2, value: batchID)
        enc.writeUInt32Always(fieldNumber: 3, value: batchEResult)
        return enc.data
    }
}

// MARK: - Crypto, Integrity & Decompression

private enum SteamCloudCrypto {
    static let maxSaveFileBytes = 32 * 1024 * 1024 // 32 MiB sanity cap for a single StS1 save file

    nonisolated static func sha1(_ data: Data) -> Data {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        if data.isEmpty {
            var dummy: UInt8 = 0
            _ = CC_SHA1(&dummy, 0, &digest)
            return Data(digest)
        }
        data.withUnsafeBytes { raw in
            _ = CC_SHA1(raw.baseAddress, CC_LONG(raw.count), &digest)
        }
        return Data(digest)
    }

    nonisolated static func sha1Hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    /// Valve Steam symmetric encryption:
    /// [16-byte IV encrypted with AES-256-ECB (no padding)] + [plaintext encrypted with AES-256-CBC (PKCS7 padding)].
    nonisolated static func encryptSymmetric(plaintext: Data, key: Data) throws -> Data {
        guard key.count == 32 else {
            throw StS1Workshop.Failure(L("The Steam Cloud encryption key has an unexpected length (%@ bytes).", key.count))
        }

        var iv = Data(count: 16)
        let rndStatus = iv.withUnsafeMutableBytes { buf in
            SecRandomCopyBytes(kSecRandomDefault, 16, buf.baseAddress!)
        }
        guard rndStatus == errSecSuccess else {
            throw StS1Workshop.Failure(L("Couldn't generate a secure random IV (status %@).", rndStatus))
        }

        var encryptedIV = Data(count: 16)
        var ivOutLen = 0
        let ivStatus = key.withUnsafeBytes { keyPtr in
            iv.withUnsafeBytes { inPtr in
                encryptedIV.withUnsafeMutableBytes { outPtr in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode),
                        keyPtr.baseAddress!, key.count,
                        nil,
                        inPtr.baseAddress!, 16,
                        outPtr.baseAddress!, 16,
                        &ivOutLen
                    )
                }
            }
        }
        guard ivStatus == kCCSuccess, ivOutLen == 16 else {
            throw StS1Workshop.Failure(L("Encrypting the cloud save IV failed (status %@).", ivStatus))
        }

        let bodyCap = plaintext.count + kCCBlockSizeAES128
        var encryptedBody = Data(count: bodyCap)
        var bodyOutLen = 0
        var emptyByte: UInt8 = 0
        let bodyStatus: CCCryptorStatus = key.withUnsafeBytes { keyPtr in
            iv.withUnsafeBytes { ivPtr in
                encryptedBody.withUnsafeMutableBytes { outPtr in
                    if plaintext.isEmpty {
                        return CCCrypt(
                            CCOperation(kCCEncrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyPtr.baseAddress!, key.count,
                            ivPtr.baseAddress!,
                            &emptyByte, 0,
                            outPtr.baseAddress!, bodyCap,
                            &bodyOutLen
                        )
                    }
                    return plaintext.withUnsafeBytes { plainPtr in
                        CCCrypt(
                            CCOperation(kCCEncrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyPtr.baseAddress!, key.count,
                            ivPtr.baseAddress!,
                            plainPtr.baseAddress!, plaintext.count,
                            outPtr.baseAddress!, bodyCap,
                            &bodyOutLen
                        )
                    }
                }
            }
        }
        guard bodyStatus == kCCSuccess else {
            throw StS1Workshop.Failure(L("Encrypting the cloud save failed (status %@).", bodyStatus))
        }
        encryptedBody.count = bodyOutLen

        var out = Data(capacity: 16 + bodyOutLen)
        out.append(encryptedIV)
        out.append(encryptedBody)
        return out
    }

    nonisolated static func decodeDownloadedFile(
        wireData: Data,
        encrypted: Bool,
        expectedRawSize: UInt32,
        expectedSha: Data,
        encryptionKey: Data?
    ) throws -> Data {
        let payload: Data
        if encrypted {
            guard let key = encryptionKey, key.count == 32 else {
                throw StS1Workshop.Failure(L("The cloud file is encrypted, but no valid Steam client encryption key was received."))
            }
            payload = try ContentDecryptor.decryptChunk(encryptedData: wireData, depotKey: key)
        } else {
            payload = wireData
        }

        let rawSize = Int(expectedRawSize)
        guard rawSize <= maxSaveFileBytes else {
            throw StS1Workshop.Failure(L("The cloud save has an unexpected size (%@ bytes), so it wasn't written.", rawSize))
        }

        func matches(_ candidate: Data) -> Bool {
            if rawSize > 0 && candidate.count != rawSize { return false }
            if expectedSha.count == Int(CC_SHA1_DIGEST_LENGTH) && sha1(candidate) != expectedSha { return false }
            return true
        }

        // 0. Empty file
        if rawSize == 0 && matches(Data()) {
            return Data()
        }

        // 1. Uncompressed raw bytes
        if matches(payload) {
            return payload
        }

        // 2. Single-entry PKZip (Steam Cloud's primary compression format)
        if payload.count >= 30 && payload.prefix(4).elementsEqual([0x50, 0x4B, 0x03, 0x04]) {
            let cap = rawSize > 0 ? rawSize : min(max(payload.count * 10, 64 * 1024), maxSaveFileBytes)
            var out = Data(count: cap)
            var produced = 0
            let rc = payload.withUnsafeBytes { inPtr in
                out.withUnsafeMutableBytes { outPtr in
                    chunk_zip_decode(
                        inPtr.bindMemory(to: UInt8.self).baseAddress, payload.count,
                        outPtr.bindMemory(to: UInt8.self).baseAddress, cap,
                        &produced
                    )
                }
            }
            if rc == 0 {
                out.count = produced
                if matches(out) { return out }
            }
            if let fallbackZip = try? DepotDownloader.unzipSingleFile(payload), matches(fallbackZip) {
                return fallbackZip
            }
        }

        // 3. GZip / Zlib container (windowBits = MAX_WBITS + 32 auto-detects both)
        if let inflated = zlibInflate(payload, windowBits: 15 + 32, expectedSize: rawSize), matches(inflated) {
            return inflated
        }

        // 4. Raw deflate stream
        if let rawDeflated = zlibInflate(payload, windowBits: -15, expectedSize: rawSize), matches(rawDeflated) {
            return rawDeflated
        }

        // 5. Steam VZip / VZstd / LZMA container fallback
        if let decompressed = try? ContentDecryptor.decompressChunk(compressedData: payload, expectedSize: rawSize),
           matches(decompressed) {
            return decompressed
        }

        let tag = ContentDecryptor.formatTag(payload)
        throw StS1Workshop.Failure(L("Decoding or the SHA-1 check of the cloud save failed (received %@ B, expected %@ B, header %@). Writing was stopped to protect your local saves.", payload.count, rawSize, tag))
    }

    private nonisolated static func zlibInflate(_ data: Data, windowBits: Int32, expectedSize: Int) -> Data? {
        guard !data.isEmpty else { return Data() }
        var strm = z_stream()
        var output = Data()
        if expectedSize > 0 && expectedSize <= maxSaveFileBytes {
            output.reserveCapacity(expectedSize)
        }
        var chunk = [UInt8](repeating: 0, count: 32 * 1024)
        var ok = false
        data.withUnsafeBytes { src in
            guard let base = src.bindMemory(to: UInt8.self).baseAddress else { return }
            strm.next_in = UnsafeMutablePointer(mutating: base)
            strm.avail_in = uInt(data.count)
            guard inflateInit2_(&strm, windowBits, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return }
            defer { inflateEnd(&strm) }
            while true {
                let prevOut = strm.total_out
                let status: Int32 = chunk.withUnsafeMutableBufferPointer { dst in
                    strm.next_out = dst.baseAddress
                    strm.avail_out = uInt(dst.count)
                    return inflate(&strm, Z_NO_FLUSH)
                }
                let produced = Int(strm.total_out - prevOut)
                if produced > 0 {
                    if output.count + produced > maxSaveFileBytes { return }
                    output.append(contentsOf: chunk[0..<produced])
                }
                if status == Z_STREAM_END {
                    ok = true
                    return
                }
                if status != Z_OK && status != Z_BUF_ERROR {
                    return
                }
                if status == Z_BUF_ERROR && produced == 0 {
                    return
                }
            }
        }
        return ok ? output : nil
    }
}

// MARK: - StS1 Save Path Mapping (%GameInstall%preferences/, saves/, runs/), Local Scanner & Backup Manager

enum CloudSyncScope: String, CaseIterable, Identifiable, Sendable {
    case all = "all"
    case preferences = "preferences"
    case saves = "saves"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return L("All saves")
        case .preferences: return L("Progress and unlocks (preferences)")
        case .saves: return L("Runs in progress (saves/runs)")
        }
    }
}

extension CloudFileDiffStatus {
    var label: String {
        switch self {
        case .synced: return L("Synced")
        case .cloudNewer: return L("Cloud is newer")
        case .localNewer: return L("Local is newer")
        case .cloudOnly: return L("Cloud only")
        case .localOnly: return L("Local only")
        case .conflict: return L("Changed on both")
        case .endedHere: return L("Finished on this device")
        case .endedElsewhere: return L("Finished on another device")
        }
    }

    var color: Color {
        switch self {
        case .synced: return .green
        case .cloudNewer: return .cyan
        case .localNewer: return .orange
        case .cloudOnly: return .blue
        case .localOnly: return .purple
        case .conflict: return .yellow
        case .endedHere, .endedElsewhere: return .gray
        }
    }
}

struct LocalSaveFile: Equatable, Sendable {
    var relativePath: String
    var size: UInt64
    var modifiedAt: UInt64
    var sha1: Data
}

struct CloudRemoteFile: Equatable, Sendable {
    /// Exact filename expected by Steam Cloud RPCs (e.g. "%GameInstall%preferences/STSPlayer").
    var cloudFilename: String
    /// Relative path under Documents/ (e.g. "preferences/STSPlayer" or "saves/IRONCLAD.autosave").
    var relativePath: String
    var rawFileSize: UInt32
    var timestamp: UInt64
    var sha1: Data
    var machineName: String
    /// True if Steam marked this file as Deleted (persist_state == 2).
    var isDeleted: Bool
}

struct CloudFileEntry: Identifiable, Equatable, Sendable {
    var id: String { relativePath.lowercased() }
    var relativePath: String
    var cloudFilename: String
    var isModded: Bool
    var isHistoryRun: Bool
    var profileSlot: Int?
    var displayTitle: String
    var local: LocalSaveFile?
    var cloud: CloudRemoteFile?
    var status: CloudFileDiffStatus

    func matches(scope: CloudSyncScope) -> Bool {
        switch scope {
        case .all: return true
        case .preferences: return relativePath.lowercased().hasPrefix("preferences/") || relativePath.lowercased().hasPrefix("betapreferences/")
        case .saves: return relativePath.lowercased().hasPrefix("saves/") || relativePath.lowercased().hasPrefix("betasaves/") || relativePath.lowercased().hasPrefix("runs/")
        }
    }
}

struct SaveBackupSnapshot: Identifiable, Equatable, Sendable {
    var id: String { folderName }
    var folderName: String
    var createdAt: Date
    var fileCount: Int
    var totalBytes: UInt64

    /// A copy of what Steam Cloud held before an upload, not of this device.
    var isCloudCopy: Bool { SaveSyncRules.isCloudCopy(folderName) }
}

private enum StS1SaveFileHelper {
    /// Sync state and downloaded saves waiting for the next launch, outside the shared Documents folder.
    nonisolated static var syncStore: SaveSyncStore {
        SaveSyncStore(
            directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("sts1-cloud-sync", isDirectory: true),
            sha1: SteamCloudCrypto.sha1
        )
    }

    nonisolated static func applyPendingSaves() -> PendingSavesOutcome {
        syncStore.applyPending(
            localFiles: { scanLocalSaves().mapValues { (path: $0.relativePath, sha1: $0.sha1) } },
            resolve: { try localURL(for: $0) },
            backUp: { _ = try createBackupSnapshot(protecting: $0) }
        )
    }

    /// iOS StS1 local root: Documents/ containing preferences/, saves/, runs/.
    nonisolated static var saveRootDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Pre-sync automatic backup snapshots directory: Documents/.sts1_cloud_backups/
    nonisolated static var backupsRootDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(".sts1_cloud_backups", isDirectory: true)
    }

    static let maxKeptBackups = 8

    private static let excludedFileNames: Set<String> = [
        "info.displayconfig",
        "info.displayconfig.bak",
        ".ds_store",
        "thumbs.db",
    ]

    private static let excludedExtensions: Set<String> = [
        "backup", "pre-repair", "corrupt", "tmp", "bak", "log", "part", "lock",
    ]

    private nonisolated static func makeBackupFolderFormatter() -> DateFormatter {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyyMMdd_HHmmss"
        return df
    }

    nonisolated static func combineCloudPath(prefix: String?, fileName: String) -> String {
        let cleanFile = fileName.replacingOccurrences(of: "\\", with: "/")
        guard let rawPrefix = prefix, !rawPrefix.isEmpty else {
            return cleanFile
        }
        let cleanPrefix = rawPrefix.replacingOccurrences(of: "\\", with: "/")
        if cleanPrefix.hasSuffix("/") {
            return cleanPrefix + cleanFile.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        if cleanFile.hasPrefix("/") {
            return cleanPrefix + cleanFile
        }
        if cleanPrefix.hasSuffix("%") {
            return cleanPrefix + cleanFile
        }
        return cleanPrefix + "/" + cleanFile
    }

    /// Maps a Steam Cloud path ("%GameInstall%preferences/..." / "saves/..." / "runs/...")
    /// into a safe relative path under Documents/.
    nonisolated static func normalizeCloudPathToLocalRelative(_ cloudPath: String) -> String? {
        var path = cloudPath.replacingOccurrences(of: "\\", with: "/").trimmingCharacters(in: .whitespacesAndNewlines)
        while path.hasPrefix("/") {
            path.removeFirst()
        }
        guard !path.isEmpty else { return nil }

        for rootPrefix in ["%GameInstall%", "%gameinstall%", "%SteamCloudRoot%/", "%steamcloudroot%/", "%root%/", "remote/"] {
            if path.lowercased().hasPrefix(rootPrefix.lowercased()) {
                path = String(path.dropFirst(rootPrefix.count))
                while path.hasPrefix("/") {
                    path.removeFirst()
                }
            }
        }

        if path.hasPrefix("%") || path.contains("%") {
            return nil
        }

        guard let validated = validateSyncableRelativePath(path, allowExtraCloudSaves: true) else {
            return nil
        }
        return canonicalizeLocalRelativePath(validated)
    }

    /// Preserves canonical top-level StS1 directory casing (preferences/, saves/, runs/).
    nonisolated static func canonicalizeLocalRelativePath(_ relativePath: String) -> String {
        var parts = relativePath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2 else { return relativePath }
        switch parts[0].lowercased() {
        case "preferences": parts[0] = "preferences"
        case "saves": parts[0] = "saves"
        case "runs": parts[0] = "runs"
        case "betapreferences": parts[0] = "betaPreferences"
        case "betasaves": parts[0] = "betaSaves"
        default: break
        }
        return parts.joined(separator: "/")
    }

    /// Validates a relative save path under Documents/.
    /// Strictly restricts to StS1 preferences/, saves/, runs/ (blocks info.displayconfig, ModTheSpire/, mods/).
    nonisolated static func validateSyncableRelativePath(_ raw: String, allowExtraCloudSaves: Bool) -> String? {
        _ = allowExtraCloudSaves
        let normalized = raw.replacingOccurrences(of: "\\", with: "/")
        let parts = normalized.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2, parts.count <= 6, normalized.utf8.count < 512 else { return nil }

        for part in parts {
            if part == "." || part == ".." || part.hasPrefix(".") || part.contains(":") {
                return nil
            }
            if part.unicodeScalars.contains(where: { $0.value < 0x20 }) {
                return nil
            }
        }

        let lowerParts = parts.map { $0.lowercased() }
        let rootDir = lowerParts[0]
        guard ["preferences", "saves", "runs", "betapreferences", "betasaves"].contains(rootDir) else {
            return nil
        }

        let fileName = lowerParts.last ?? ""
        if excludedFileNames.contains(fileName) { return nil }
        // Each device keeps its own settings: text size and touch controls differ between phone and PC.
        if SaveSyncRules.isSettings(normalized) { return nil }
        let dotParts = fileName.split(separator: ".").map(String.init)
        if let ext = dotParts.last, excludedExtensions.contains(ext) {
            return nil
        }
        if fileName.contains(".backup") || fileName.contains(".pre-repair") || fileName.contains(".corrupt") {
            return nil
        }

        return canonicalizeLocalRelativePath(parts.joined(separator: "/"))
    }

    nonisolated static func classify(_ relativePath: String) -> (isModded: Bool, isHistoryRun: Bool, profileSlot: Int?, title: String) {
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        let dir = parts.first?.lowercased() ?? ""
        let file = parts.last ?? relativePath
        let lowFile = file.lowercased()

        if dir == "runs" {
            return (false, true, nil, L("Run history %@", file))
        }
        if dir == "saves" || dir == "betasaves" {
            let role = file.replacingOccurrences(of: ".autosave", with: "")
            return (false, false, nil, L("Run in progress (%@)", role))
        }
        switch lowFile {
        case "stsplayer": return (false, false, nil, L("Player profile (STSPlayer)"))
        case "stsgameplayoptions": return (false, false, nil, L("Gameplay options (GameplayOptions)"))
        case "stssaveslots": return (false, false, nil, L("Save slot list (SaveSlots)"))
        case "stsachievements": return (false, false, nil, L("Steam achievements"))
        case "ststips": return (false, false, nil, L("Tutorials and tips"))
        case "stsdaily": return (false, false, nil, L("Daily challenge data"))
        case "stsbeta": return (false, false, nil, L("Beta flag"))
        default:
            if lowFile.hasPrefix("stsdata") {
                return (false, false, nil, L("Character unlocks and stats (%@)", file))
            }
            return (false, false, nil, L("Preferences %@", file))
        }
    }

    nonisolated static func scanLocalSaves() -> [String: LocalSaveFile] {
        let fm = FileManager.default
        let root = saveRootDir
        guard fm.fileExists(atPath: root.path) else { return [:] }

        var result: [String: LocalSaveFile] = [:]
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [:] }

        let rootPath = root.standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : (rootPath + "/")

        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  values.isSymbolicLink != true else { continue }

            let fullPath = fileURL.standardizedFileURL.path
            guard fullPath.hasPrefix(prefix) else { continue }
            let rawRel = String(fullPath.dropFirst(prefix.count))
            guard let validRel = validateSyncableRelativePath(rawRel, allowExtraCloudSaves: false) else { continue }

            let size = UInt64(max(values.fileSize ?? 0, 0))
            // Skip corrupt 0-byte or absurdly huge files.
            guard size > 0 && size <= UInt64(SteamCloudCrypto.maxSaveFileBytes) else { continue }
            guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else { continue }

            let mtime = UInt64(max((values.contentModificationDate ?? Date()).timeIntervalSince1970, 0))
            let sha = SteamCloudCrypto.sha1(data)
            result[validRel.lowercased()] = LocalSaveFile(
                relativePath: validRel,
                size: UInt64(data.count),
                modifiedAt: mtime,
                sha1: sha
            )
        }
        return result
    }

    nonisolated static func localURL(for relativePath: String) throws -> URL {
        guard let safeRel = validateSyncableRelativePath(relativePath, allowExtraCloudSaves: true) else {
            throw StS1Workshop.Failure(L("Invalid local save path: %@", relativePath))
        }
        let root = saveRootDir.standardizedFileURL
        var target = root
        for part in safeRel.split(separator: "/").map(String.init) {
            target.appendPathComponent(part, isDirectory: false)
        }
        let resolved = target.standardizedFileURL
        guard resolved.path.hasPrefix(root.path + "/") else {
            throw StS1Workshop.Failure(L("Save path is outside the allowed folder: %@", relativePath))
        }
        return resolved
    }

    nonisolated static func createBackupSnapshot(protecting: String? = nil) throws -> SaveBackupSnapshot? {
        var files: [(path: String, data: Data, modifiedAt: UInt64)] = []
        for file in scanLocalSaves().values {
            files.append((file.relativePath, try Data(contentsOf: localURL(for: file.relativePath)), file.modifiedAt))
        }
        guard !files.isEmpty else { return nil }
        return try writeSnapshot(files, isCloudCopy: false, protecting: protecting)
    }

    /// Written to a hidden folder and renamed at the end, so an unfinished backup is never listed.
    nonisolated static func writeSnapshot(_ files: [(path: String, data: Data, modifiedAt: UInt64)],
                                          isCloudCopy: Bool, protecting: String? = nil) throws -> SaveBackupSnapshot {
        let fm = FileManager.default
        let root = backupsRootDir
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        let now = Date()
        let baseName = makeBackupFolderFormatter().string(from: now) + (isCloudCopy ? "_cloud" : "")
        var folderName = baseName
        var suffix = 1
        while fm.fileExists(atPath: root.appendingPathComponent(folderName).path) {
            folderName = "\(baseName)_\(suffix)"
            suffix += 1
        }
        let unfinished = root.appendingPathComponent(".unfinished", isDirectory: true)
        try? fm.removeItem(at: unfinished)
        defer { try? fm.removeItem(at: unfinished) }

        var copiedBytes: UInt64 = 0
        for file in files {
            guard let safePath = validateSyncableRelativePath(file.path, allowExtraCloudSaves: true) else { continue }
            let dst = unfinished.appendingPathComponent(safePath)
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try file.data.write(to: dst)
            if file.modifiedAt > 0 {
                let date = Date(timeIntervalSince1970: TimeInterval(file.modifiedAt))
                try? fm.setAttributes([.modificationDate: date], ofItemAtPath: dst.path)
            }
            copiedBytes += UInt64(file.data.count)
        }
        try fm.moveItem(at: unfinished, to: root.appendingPathComponent(folderName, isDirectory: true))

        let names = listBackups().map(\.folderName)
        for old in SaveSyncRules.backupsToPrune(names, keep: maxKeptBackups, protecting: protecting) {
            try? fm.removeItem(at: root.appendingPathComponent(old, isDirectory: true))
        }
        return SaveBackupSnapshot(
            folderName: folderName,
            createdAt: now,
            fileCount: files.count,
            totalBytes: copiedBytes
        )
    }

    nonisolated static func listBackups() -> [SaveBackupSnapshot] {
        let fm = FileManager.default
        let root = backupsRootDir
        guard let dirs = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .creationDateKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var snapshots: [SaveBackupSnapshot] = []
        for dir in dirs {
            guard (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            var count = 0
            var bytes: UInt64 = 0
            if let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) {
                for case let f as URL in enumerator {
                    guard let vals = try? f.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                          vals.isRegularFile == true else { continue }
                    count += 1
                    bytes += UInt64(max(vals.fileSize ?? 0, 0))
                }
            }
            guard count > 0 else { continue }
            let name = dir.lastPathComponent
            let parsedDate = makeBackupFolderFormatter().date(from: String(name.prefix(15)))
                ?? (try? dir.resourceValues(forKeys: [.creationDateKey]).creationDate)
                ?? Date()
            snapshots.append(SaveBackupSnapshot(
                folderName: name,
                createdAt: parsedDate,
                fileCount: count,
                totalBytes: bytes
            ))
        }
        return snapshots.sorted { $0.createdAt > $1.createdAt }
    }

    /// Prepares a backup to be put in place at the next launch.
    nonisolated static func stageRestore(_ snapshot: SaveBackupSnapshot) throws -> Int {
        let fm = FileManager.default
        let snapshotDir = backupsRootDir.appendingPathComponent(snapshot.folderName, isDirectory: true)
        guard fm.fileExists(atPath: snapshotDir.path) else {
            throw StS1Workshop.Failure(L("Backup folder not found: %@", snapshot.folderName))
        }

        let rootPath = snapshotDir.standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : (rootPath + "/")
        guard let enumerator = fm.enumerator(
            at: snapshotDir,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw StS1Workshop.Failure(L("Couldn't read the backup file list."))
        }

        var plan = PendingSaves(files: [])
        var contents: [Data] = []
        for case let src as URL in enumerator {
            guard let vals = try? src.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]),
                  vals.isRegularFile == true else { continue }
            let full = src.standardizedFileURL.path
            guard full.hasPrefix(prefix) else { continue }
            let rel = String(full.dropFirst(prefix.count))
            guard let validRel = validateSyncableRelativePath(rel, allowExtraCloudSaves: true) else { continue }
            let data = try Data(contentsOf: src)
            let mtime = UInt64(max((vals.contentModificationDate ?? Date()).timeIntervalSince1970, 0))
            plan.files.append(.init(path: validRel, sha1: SteamCloudCrypto.sha1(data), modifiedAt: mtime))
            contents.append(data)
        }
        guard !plan.files.isEmpty else {
            throw StS1Workshop.Failure(L("Couldn't read the backup file list."))
        }
        plan.replacesProgress = true
        // Copies of the cloud leave out run history, so keep what's here.
        plan.replacesRunHistory = !snapshot.isCloudCopy
        plan.forgetsSyncHistory = true
        plan.restoredBackup = snapshot.folderName
        try syncStore.stage(plan, contents: contents)
        return plan.files.count
    }
}

/// Called before the game starts: no Java code is running yet, so nothing can overwrite the saves.
@_cdecl("sts1_swift_prepare_saves")
public func sts1_swift_prepare_saves() {
    // Also moves a login token left by an older version out of Documents before any mod can read it.
    _ = SteamTokenStore().loadTokens()

    let message: String
    switch StS1SaveFileHelper.applyPendingSaves() {
    case .nothing:
        return
    case .applied(let count):
        SteamLog.event("[sts1-cloud] applied pending saves count=\(count)")
        message = L("Your saves were updated when the app started (%@ files). The previous ones are in the backups below.", count)
    case .localChanged:
        SteamLog.event("[sts1-cloud] pending saves dropped: local saves changed")
        message = L("The last sync wasn't applied, because you kept playing after it. Sync again to choose which saves to keep.")
    case .failed(let reason):
        SteamLog.event("[sts1-cloud] pending saves failed: \(reason)")
        message = L("The downloaded saves couldn't be applied, so your saves on this device weren't changed. Try again.")
    }
    UserDefaults.standard.set(message, forKey: StS1CloudSyncModel.launchMessageKey)
}

// MARK: - Steam Cloud Sync Model

@MainActor
final class StS1CloudSyncModel: ObservableObject {
    static let shared = StS1CloudSyncModel()

    @Published private(set) var entries: [CloudFileEntry] = []
    @Published private(set) var quota: CloudQuotaInfo?
    @Published private(set) var changeNumber: UInt64 = 0
    @Published private(set) var backups: [SaveBackupSnapshot] = []
    @Published private(set) var loading: Bool = false
    @Published private(set) var syncing: Bool = false
    @Published private(set) var progressFraction: Double = 0
    @Published private(set) var progressLabel: String = ""
    @Published private(set) var lastRefreshedAt: Date?
    @Published private(set) var lastSyncMessage: String?
    @Published var hasPendingRestart: Bool = false
    @Published var error: String?

    var isBusy: Bool { loading || syncing }

    var hasLocalVanillaSaves: Bool {
        entries.contains { !$0.isModded && $0.local != nil }
    }

    var hasLocalModdedSaves: Bool {
        entries.contains { $0.isModded && $0.local != nil }
    }

    var hasCloudVanillaSaves: Bool {
        entries.contains { !$0.isModded && $0.cloud != nil }
    }

    var hasCloudModdedSaves: Bool {
        entries.contains { $0.isModded && $0.cloud != nil }
    }

    private var deletedCloudFiles: [String: CloudRemoteFile] = [:]
    private var cachedEncryptionKey: Data?
    private var cloudPathPrefixHint: String = "%GameInstall%"
    /// Newest game build that has saved to this cloud. Steam's own client sends its build with every upload.
    private var cloudAppBuildID: UInt64 = 0
    private var activeTask: Task<Void, Never>?

    private var steam: StS1SteamAccount { StS1SteamAccount.shared }

    nonisolated static let launchMessageKey = "sts1ios.cloud.launchMessage"
    private static let clientIDDefaultsKey = "sts1ios.cloud.clientID"

    private static let transferSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 120
        return URLSession(configuration: cfg)
    }()

    private init() {
        backups = StS1SaveFileHelper.listBackups()
        hasPendingRestart = StS1SaveFileHelper.syncStore.hasPending
    }

    private func stableClientID() -> UInt64 {
        if let existing = UserDefaults.standard.object(forKey: Self.clientIDDefaultsKey) as? UInt64, existing != 0 {
            return existing
        }
        var value: UInt64 = 0
        repeat {
            value = UInt64.random(in: 1...UInt64.max)
        } while value == 0
        UserDefaults.standard.set(value, forKey: Self.clientIDDefaultsKey)
        return value
    }

    func clearState() {
        activeTask?.cancel()
        activeTask = nil
        entries = []
        quota = nil
        changeNumber = 0
        deletedCloudFiles = [:]
        cachedEncryptionKey = nil
        cloudPathPrefixHint = "%GameInstall%"
        cloudAppBuildID = 0
        loading = false
        syncing = false
        progressFraction = 0
        progressLabel = ""
        lastRefreshedAt = nil
        lastSyncMessage = nil
        error = nil
    }

    func cancelActiveOperation() {
        activeTask?.cancel()
    }

    func reloadLocalOnly() {
        backups = StS1SaveFileHelper.listBackups()
        if let message = UserDefaults.standard.string(forKey: Self.launchMessageKey) {
            UserDefaults.standard.removeObject(forKey: Self.launchMessageKey)
            lastSyncMessage = message
        }
    }

    // MARK: - Refresh Remote Changelist & Local Diff

    func refresh() async {
        guard !syncing, !loading else { return }
        guard steam.workshopReady else {
            backups = StS1SaveFileHelper.listBackups()
            return
        }
        loading = true
        error = nil
        defer { loading = false }

        // 1. Scan local saves & backups off-main
        let localTask = Task.detached(priority: .userInitiated) {
            (StS1SaveFileHelper.scanLocalSaves(), StS1SaveFileHelper.listBackups())
        }

        do {
            // 2. Fetch full Steam Cloud file changelist (synced_change_number = 0)
            let req = CCloud_GetAppFileChangelist_Request(appID: StS1Workshop.appID, syncedChangeNumber: 0)
            let (eresult, body) = try await steam.workshopCall(.cloudGetAppFileChangelist, timeout: 25) { _ in
                req.serialize()
            }
            try Self.check(eresult, context: L("Fetching the cloud save list"))
            let changelist = try CCloud_GetAppFileChangelist_Response.deserialize(from: body)
            guard !changelist.isOnlyDelta else {
                throw StS1Workshop.Failure(L("Steam sent an incomplete list of cloud saves. Try again later."))
            }

            // 3. Fetch quota usage (best-effort; do not fail refresh if unavailable)
            let quotaReq = CCloud_ClientGetAppQuotaUsage_Request(appID: StS1Workshop.appID)
            if let (qRes, qBody) = try? await steam.workshopCall(.cloudClientGetAppQuotaUsage, timeout: 15, body: { _ in
                quotaReq.serialize()
            }), qRes == 1,
               let parsedQuota = try? CloudQuotaInfo.deserialize(from: qBody) {
                quota = parsedQuota
            }

            let (localMap, snapshotList) = await localTask.value
            try Task.checkCancellation()

            changeNumber = changelist.currentChangeNumber
            backups = snapshotList
            rebuildEntries(changelist: changelist, localMap: localMap)
            lastRefreshedAt = Date()
            SteamLog.event("[sts1-cloud] refreshed change=\(changeNumber) entries=\(entries.count) local=\(localMap.count)")
        } catch is CancellationError {
            localTask.cancel()
        } catch {
            let (localMap, snapshotList) = await localTask.value
            backups = snapshotList
            if entries.isEmpty && !localMap.isEmpty {
                rebuildEntries(changelist: CCloud_GetAppFileChangelist_Response(), localMap: localMap, remembers: false)
            }
            report(error, context: L("Refreshing cloud save status"))
        }
    }

    private func rebuildEntries(changelist: CCloud_GetAppFileChangelist_Response, localMap: [String: LocalSaveFile], remembers: Bool = true) {
        var activeCloud: [String: CloudRemoteFile] = [:]
        var deletedCloud: [String: CloudRemoteFile] = [:]
        var detectedPrefix = ""

        for info in changelist.files {
            let prefix: String?
            if let idx = info.pathPrefixIndex, Int(idx) < changelist.pathPrefixes.count {
                prefix = changelist.pathPrefixes[Int(idx)]
            } else {
                prefix = nil
            }
            let machine: String
            if let mIdx = info.machineNameIndex, Int(mIdx) < changelist.machineNames.count {
                machine = changelist.machineNames[Int(mIdx)]
            } else {
                machine = ""
            }

            let fullCloudPath = StS1SaveFileHelper.combineCloudPath(prefix: prefix, fileName: info.fileName)
            guard let localRel = StS1SaveFileHelper.normalizeCloudPathToLocalRelative(fullCloudPath) else {
                continue
            }

            // Detect whether existing cloud files use a root prefix such as "%GameInstall%".
            if detectedPrefix.isEmpty {
                let lowerFull = fullCloudPath.lowercased()
                for rootPrefix in ["%gameinstall%", "%steamcloudroot%/", "%root%/", "remote/"] {
                    if lowerFull.hasPrefix(rootPrefix) {
                        detectedPrefix = String(fullCloudPath.prefix(rootPrefix.count))
                        break
                    }
                }
            }

            let remote = CloudRemoteFile(
                cloudFilename: fullCloudPath,
                relativePath: localRel,
                rawFileSize: info.rawFileSize,
                timestamp: info.timeStamp,
                sha1: info.shaFile,
                machineName: machine,
                isDeleted: info.persistState != 0
            )
            let key = localRel.lowercased()
            if info.persistState == 0 {
                // Keep latest persisted entry if duplicates ever appear.
                if let prev = activeCloud[key], prev.timestamp > remote.timestamp {
                    continue
                }
                activeCloud[key] = remote
            } else if info.persistState == 2 {
                if let prev = deletedCloud[key], prev.timestamp > remote.timestamp {
                    continue
                }
                deletedCloud[key] = remote
            }
        }

        if detectedPrefix.isEmpty {
            for deleted in deletedCloud.values {
                let lowerFull = deleted.cloudFilename.lowercased()
                if let rootPrefix = ["%gameinstall%", "%steamcloudroot%/", "%root%/", "remote/"].first(where: { lowerFull.hasPrefix($0) }) {
                    detectedPrefix = String(deleted.cloudFilename.prefix(rootPrefix.count))
                    break
                }
            }
        }
        if detectedPrefix.isEmpty {
            detectedPrefix = "%GameInstall%"
        }

        cloudPathPrefixHint = detectedPrefix
        cloudAppBuildID = changelist.appBuildIDHWM
        deletedCloudFiles = deletedCloud

        let account = steam.workshopAccountID
        let oldBase = StS1SaveFileHelper.syncStore.loadBase(account: account)
        var base = oldBase
        let allKeys = Set(localMap.keys).union(activeCloud.keys)
        var built: [CloudFileEntry] = []
        built.reserveCapacity(allKeys.count)

        for key in allKeys {
            let local = localMap[key]
            let cloud = activeCloud[key]
            let relPath = local?.relativePath ?? cloud?.relativePath ?? key
            let cloudName = cloud?.cloudFilename ?? (cloudPathPrefixHint + relPath)
            let info = StS1SaveFileHelper.classify(relPath)

            guard let status = SaveSyncRules.status(
                path: relPath,
                local: local?.sha1,
                localModified: local?.modifiedAt ?? 0,
                cloud: cloud?.sha1,
                cloudDeletedAt: deletedCloud[key]?.timestamp,
                base: base[key]
            ) else { continue }
            if status == .synced { base[key] = local?.sha1 }

            built.append(CloudFileEntry(
                relativePath: relPath,
                cloudFilename: cloudName,
                isModded: info.isModded,
                isHistoryRun: info.isHistoryRun,
                profileSlot: info.profileSlot,
                displayTitle: info.title,
                local: local,
                cloud: cloud,
                status: status
            ))
        }

        if remembers {
            for key in base.keys where !allKeys.contains(key) { base[key] = nil }
            if base != oldBase { try? StS1SaveFileHelper.syncStore.saveBase(base, account: account) }
        }

        entries = built.sorted { lhs, rhs in
            if lhs.isModded != rhs.isModded { return !lhs.isModded && rhs.isModded }
            if lhs.isHistoryRun != rhs.isHistoryRun { return !lhs.isHistoryRun && rhs.isHistoryRun }
            let ls = lhs.profileSlot ?? 0
            let rs = rhs.profileSlot ?? 0
            if ls != rs { return ls < rs }
            return lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
        }
    }

    // MARK: - Sync Actions

    /// Smart two-way sync: transfers what changed on one side since the last sync.
    /// If progress changed on both sides it transfers nothing and asks for a pull or an upload.
    func syncSmart(scope: CloudSyncScope) {
        startOperation { [weak self] in
            guard let self else { return }
            try await self.refreshForOperation(strict: true)
            let scoped = self.entries.filter { $0.matches(scope: scope) }
            let plan = SaveSyncRules.smartPlan(scoped.map { (path: $0.relativePath, status: $0.status) })

            if plan.needsChoice {
                self.lastSyncMessage = L("This device and Steam Cloud have different progress, so nothing was changed. Choose “Pull from cloud” to keep the cloud's saves, or “Upload to cloud” to keep the ones on this device.")
                SteamLog.event("[sts1-cloud] smart sync needs a choice scope=\(scope.rawValue)")
                return
            }
            let downloads = Set(plan.download), uploads = Set(plan.upload)
            let toDownload = scoped.filter { downloads.contains($0.relativePath) }
            let toUpload = scoped.filter { uploads.contains($0.relativePath) }
            if toDownload.isEmpty && toUpload.isEmpty {
                self.lastSyncMessage = L("“%@” is fully in sync; nothing to transfer.", scope.title)
                return
            }

            let compared = Dictionary(uniqueKeysWithValues: self.entries.compactMap { entry in
                entry.local.map { (entry.relativePath.lowercased(), $0.sha1) }
            })
            let total = toDownload.count + toUpload.count
            let files = try await self.downloadEntries(toDownload, totalWork: total, completedOffset: 0)
            var uploaded = 0
            if !toUpload.isEmpty {
                uploaded = try await self.uploadEntries(toUpload, totalWork: total, completedOffset: files.count)
            }
            if !files.isEmpty {
                try self.stage(files, deletes: [], expectedLocal: compared)
            }

            try? await self.refreshForOperation(strict: false)
            guard !files.isEmpty || uploaded > 0 else {
                self.lastSyncMessage = L("“%@” is fully in sync; nothing to transfer.", scope.title)
                return
            }
            var parts: [String] = []
            if !files.isEmpty { parts.append(L("downloaded %@", files.count)) }
            if uploaded > 0 { parts.append(L("uploaded %@", uploaded)) }
            var message = L("Smart sync finished: %@.", parts.joined(separator: L(", ")))
            if !files.isEmpty { message += " " + L("Fully quit and reopen the game now to load the downloaded saves.") }
            self.lastSyncMessage = message
            SteamLog.event("[sts1-cloud] smart sync done scope=\(scope.rawValue) down=\(files.count) up=\(uploaded)")
        }
    }

    /// Downloads every cloud file in scope that differs. They replace the local ones at the next launch.
    func pullFromCloud(scope: CloudSyncScope) {
        startOperation { [weak self] in
            guard let self else { return }
            try await self.refreshForOperation(strict: true)
            let scoped = self.entries.filter { $0.matches(scope: scope) }
            let toDownload = scoped.filter { $0.cloud != nil && $0.status != .synced }
            // Includes a run finished on another device but continued here: the cloud's version was chosen.
            let endedRuns = scoped.filter {
                $0.status == .endedElsewhere || ($0.status == .conflict && $0.cloud == nil)
            }.map(\.relativePath)

            if toDownload.isEmpty && endedRuns.isEmpty {
                self.lastSyncMessage = L("“%@” already matches the cloud; nothing to pull.", scope.title)
                return
            }

            let files = try await self.downloadEntries(toDownload, totalWork: max(toDownload.count, 1), completedOffset: 0)
            guard !files.isEmpty || !endedRuns.isEmpty else {
                self.lastSyncMessage = L("“%@” already matches the cloud; nothing to pull.", scope.title)
                return
            }
            try self.stage(files, deletes: endedRuns, expectedLocal: nil)

            var parts: [String] = [L("Pulled %@ files from Steam Cloud", files.count)]
            if !endedRuns.isEmpty { parts.append(L("cleared %@ runs that already ended in the cloud", endedRuns.count)) }
            self.lastSyncMessage = parts.joined(separator: L(", ")) + ". "
                + L("Fully quit and reopen the game now to load the downloaded saves.")
            SteamLog.event("[sts1-cloud] pull staged scope=\(scope.rawValue) down=\(files.count) endedRuns=\(endedRuns.count)")
        }
    }

    /// Uploads all local save files in scope that differ from Steam Cloud (skips identical SHA-1 files).
    func pushToCloud(scope: CloudSyncScope) {
        startOperation { [weak self] in
            guard let self else { return }
            try await self.refreshForOperation(strict: true)
            let scoped = self.entries.filter { $0.matches(scope: scope) }
            let toUpload = scoped.filter { $0.local != nil && $0.status != .synced && $0.status != .endedElsewhere }
            let skipped = scoped.filter { $0.local != nil && $0.status == .synced }.count

            if toUpload.isEmpty {
                self.lastSyncMessage = L("All local saves in “%@” already match the cloud (%@ need no upload).", scope.title, skipped)
                return
            }

            let uploaded = try await self.uploadEntries(toUpload, totalWork: toUpload.count, completedOffset: 0)
            try? await self.refreshForOperation(strict: false)
            if skipped > 0 {
                self.lastSyncMessage = L("Uploaded %@ local saves to Steam Cloud (skipped %@ identical files).", uploaded, skipped)
            } else {
                self.lastSyncMessage = L("Uploaded %@ local saves to Steam Cloud.", uploaded)
            }
            SteamLog.event("[sts1-cloud] push done scope=\(scope.rawValue) up=\(uploaded) skipped=\(skipped)")
        }
    }

    /// Restores a backup at the next launch.
    func restoreBackup(_ snapshot: SaveBackupSnapshot) {
        startOperation { [weak self] in
            guard let self else { return }
            self.progressFraction = 0.4
            let count: Int = try await Task.detached(priority: .userInitiated) {
                try StS1SaveFileHelper.stageRestore(snapshot)
            }.value
            self.hasPendingRestart = true
            self.lastSyncMessage = L("The backup is ready (%@ files). Fully quit and reopen the game now to restore it.", count)
            SteamLog.event("[sts1-cloud] restore staged \(snapshot.folderName) count=\(count)")
        }
    }

    private func stage(_ files: [DownloadedSave], deletes: [String], expectedLocal: [String: Data]?) throws {
        var plan = PendingSaves(files: files.map {
            .init(path: $0.path, sha1: SteamCloudCrypto.sha1($0.data), modifiedAt: $0.modifiedAt)
        })
        plan.deletes = deletes
        plan.expectedLocal = expectedLocal
        plan.account = steam.workshopAccountID
        try StS1SaveFileHelper.syncStore.stage(plan, contents: files.map(\.data))
        hasPendingRestart = true
    }

    // MARK: - Internal Transfer Engine

    private func startOperation(_ body: @escaping @MainActor () async throws -> Void) {
        guard !isBusy else { return }
        guard !StS1SaveFileHelper.syncStore.hasPending else {
            error = L("Downloaded saves are waiting. Fully quit and reopen the game first, so they can be put in place.")
            return
        }
        activeTask?.cancel()
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            self.syncing = true
            self.error = nil
            self.progressFraction = 0
            self.progressLabel = L("Preparing sync…")
            defer {
                self.syncing = false
                self.progressLabel = ""
                self.progressFraction = 0
                self.activeTask = nil
            }
            do {
                try await body()
            } catch is CancellationError {
                self.lastSyncMessage = L("Sync cancelled.")
            } catch {
                self.report(error, context: L("Cloud save sync"))
            }
        }
    }

    private func refreshForOperation(strict: Bool) async throws {
        guard steam.workshopReady else {
            if strict {
                throw StS1Workshop.Failure(L("Sign in and verify a Steam account that owns Slay the Spire first."))
            }
            return
        }
        progressLabel = L("Comparing saves with Steam Cloud…")
        let localTask = Task.detached(priority: .userInitiated) {
            (StS1SaveFileHelper.scanLocalSaves(), StS1SaveFileHelper.listBackups())
        }
        let req = CCloud_GetAppFileChangelist_Request(appID: StS1Workshop.appID, syncedChangeNumber: 0)
        do {
            let (eresult, body) = try await steam.workshopCall(.cloudGetAppFileChangelist, timeout: 25) { _ in
                req.serialize()
            }
            try Self.check(eresult, context: L("Fetching the cloud save list"))
            let changelist = try CCloud_GetAppFileChangelist_Response.deserialize(from: body)
            guard !changelist.isOnlyDelta else {
                throw StS1Workshop.Failure(L("Steam sent an incomplete list of cloud saves. Try again later."))
            }
            let (localMap, snapshotList) = await localTask.value
            changeNumber = changelist.currentChangeNumber
            backups = snapshotList
            rebuildEntries(changelist: changelist, localMap: localMap)
            lastRefreshedAt = Date()
        } catch {
            if strict { throw error }
        }
        let quotaReq = CCloud_ClientGetAppQuotaUsage_Request(appID: StS1Workshop.appID)
        if let (qRes, qBody) = try? await steam.workshopCall(.cloudClientGetAppQuotaUsage, timeout: 15, body: { _ in
            quotaReq.serialize()
        }), qRes == 1,
           let parsedQuota = try? CloudQuotaInfo.deserialize(from: qBody) {
            quota = parsedQuota
        }
    }

    /// Keeps a copy of the cloud's progress before an upload replaces any of it.
    /// Run history is only ever added to, so it isn't copied.
    private func backUpCloud(before items: [CloudFileEntry]) async throws {
        guard items.contains(where: { $0.cloud != nil }) else { return }
        let inCloud = entries.filter { $0.cloud != nil && !$0.isHistoryRun }
        guard !inCloud.isEmpty else { return }
        progressLabel = L("Backing up the cloud's saves first…")

        var files: [(path: String, data: Data, modifiedAt: UInt64)] = []
        for entry in inCloud {
            try Task.checkCancellation()
            guard let remote = entry.cloud else { continue }
            if entry.status == .synced,
               let data = try? Data(contentsOf: StS1SaveFileHelper.localURL(for: entry.relativePath)),
               SteamCloudCrypto.sha1(data) == remote.sha1 {
                files.append((entry.relativePath, data, remote.timestamp))
            } else if let saved = try await download(entry) {
                files.append((saved.path, saved.data, saved.modifiedAt))
            }
        }
        guard !files.isEmpty else { return }
        let copy = files
        _ = try await Task.detached(priority: .userInitiated) {
            try StS1SaveFileHelper.writeSnapshot(copy, isCloudCopy: true)
        }.value
        backups = StS1SaveFileHelper.listBackups()
    }

    private func fetchClientEncryptionKey() async throws -> Data {
        if let cached = cachedEncryptionKey, cached.count == 32 {
            return cached
        }
        let (eresult, body) = try await steam.workshopCall(.cloudGetClientEncryptionKey, timeout: 20) { _ in
            Data()
        }
        try Self.check(eresult, context: L("Fetching the Steam Cloud encryption key"))
        let resp = try CCloud_GetClientEncryptionKey_Response.deserialize(from: body)
        guard resp.key.count == 32 else {
            throw StS1Workshop.Failure(L("Steam returned an invalid cloud save encryption key (%@ bytes).", resp.key.count))
        }
        cachedEncryptionKey = resp.key
        return resp.key
    }

    private struct DownloadedSave: Sendable {
        var path: String
        var data: Data
        var modifiedAt: UInt64
    }

    private func downloadEntries(_ items: [CloudFileEntry], totalWork: Int, completedOffset: Int) async throws -> [DownloadedSave] {
        var files: [DownloadedSave] = []
        for (idx, entry) in items.enumerated() {
            try Task.checkCancellation()
            progressLabel = L("Downloading (%@/%@): %@", idx + 1, items.count, entry.displayTitle)
            progressFraction = Double(completedOffset + idx) / Double(max(totalWork, 1))
            if let file = try await download(entry) { files.append(file) }
        }
        return files
    }

    /// The checked contents of one cloud file, or nil if Steam says it was deleted.
    private func download(_ entry: CloudFileEntry) async throws -> DownloadedSave? {
        guard let remote = entry.cloud else { return nil }
        let req = CCloud_ClientFileDownload_Request(
            appID: StS1Workshop.appID,
            filename: remote.cloudFilename,
            realm: 1,
            forceProxy: false
        )
        let (eresult, body) = try await steam.workshopCall(.cloudClientFileDownload, timeout: 25) { _ in
            req.serialize()
        }
        try Self.check(eresult, context: L("Requesting download of %@", entry.relativePath))
        let resp = try CCloud_ClientFileDownload_Response.deserialize(from: body)
        if resp.isExplicitDelete {
            return nil
        }
        guard !resp.urlHost.isEmpty else {
            throw StS1Workshop.Failure(L("Steam didn't return a download address for %@.", entry.relativePath))
        }

        let scheme = resp.useHTTPS ? "https" : "http"
        let path = resp.urlPath.hasPrefix("/") ? resp.urlPath : ("/" + resp.urlPath)
        guard let url = URL(string: "\(scheme)://\(resp.urlHost)\(path)") else {
            throw StS1Workshop.Failure(L("Couldn't parse the cloud download address for %@.", entry.relativePath))
        }

        var httpReq = URLRequest(url: url)
        httpReq.httpMethod = "GET"
        for header in resp.requestHeaders {
            if header.name.caseInsensitiveCompare("host") == .orderedSame { continue }
            httpReq.setValue(header.value, forHTTPHeaderField: header.name)
        }

        let (wireData, httpResp) = try await Self.transferSession.data(for: httpReq)
        let status = (httpResp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw StS1Workshop.Failure(L("Downloading %@ failed (HTTP %@).", entry.relativePath, status))
        }

        let encKey: Data? = resp.encrypted ? try await fetchClientEncryptionKey() : nil
        let expectedRawSize = resp.rawFileSize > 0 ? resp.rawFileSize : remote.rawFileSize
        let expectedSha = resp.shaFile.count == 20 ? resp.shaFile : remote.sha1
        let targetTimestamp = resp.timeStamp > 0 ? resp.timeStamp : remote.timestamp

        let relPath = entry.relativePath
        let isEncrypted = resp.encrypted
        let decoded = try await Task.detached(priority: .userInitiated) {
            try SteamCloudCrypto.decodeDownloadedFile(
                wireData: wireData,
                encrypted: isEncrypted,
                expectedRawSize: expectedRawSize,
                expectedSha: expectedSha,
                encryptionKey: encKey
            )
        }.value
        return DownloadedSave(path: relPath, data: decoded, modifiedAt: targetTimestamp)
    }

    private func uploadEntries(_ items: [CloudFileEntry], totalWork: Int, completedOffset: Int) async throws -> Int {
        guard !items.isEmpty else { return 0 }

        // Read all candidate local payloads first so we fail fast before opening a Steam batch.
        progressLabel = L("Checking local saves to upload…")
        struct PreparedUpload: Sendable {
            var entry: CloudFileEntry
            var rawData: Data
            var sha1: Data
            var timestamp: UInt64
        }

        let orderedItems = items.sorted { lhs, rhs in
            if lhs.isHistoryRun != rhs.isHistoryRun { return !lhs.isHistoryRun && rhs.isHistoryRun }
            return lhs.relativePath < rhs.relativePath
        }

        let prepared: [PreparedUpload] = try await Task.detached(priority: .userInitiated) {
            var out: [PreparedUpload] = []
            for entry in orderedItems {
                let url = try StS1SaveFileHelper.localURL(for: entry.relativePath)
                let data = try Data(contentsOf: url)
                guard !data.isEmpty, data.count <= SteamCloudCrypto.maxSaveFileBytes else { continue }
                guard SteamCloudCrypto.sha1(data) == entry.local?.sha1 else {
                    throw StS1Workshop.Failure(L("The game saved during the sync. Go to the game's main menu, then try again."))
                }
                let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                let mtime = UInt64(max((attrs?.contentModificationDate ?? Date()).timeIntervalSince1970, 1))
                out.append(PreparedUpload(
                    entry: entry,
                    rawData: data,
                    sha1: SteamCloudCrypto.sha1(data),
                    timestamp: mtime
                ))
            }
            return out
        }.value

        guard !prepared.isEmpty else { return 0 }

        try await backUpCloud(before: items)

        // Step 1: BeginAppUploadBatch
        let beginBatchReq = CCloud_BeginAppUploadBatch_Request(
            appID: StS1Workshop.appID,
            machineName: SteamDevice.name,
            filesToUpload: prepared.map { $0.entry.cloudFilename },
            filesToDelete: [],
            clientID: stableClientID(),
            appBuildID: cloudAppBuildID
        )
        let (batchRes, batchBody) = try await steam.workshopCall(.cloudBeginAppUploadBatch, timeout: 25) { _ in
            beginBatchReq.serialize()
        }
        try Self.check(batchRes, context: L("Starting a Steam Cloud upload batch"))
        let batchInfo = try CCloud_BeginAppUploadBatch_Response.deserialize(from: batchBody)
        let batchID = batchInfo.batchID
        guard batchID != 0 else {
            throw StS1Workshop.Failure(L("Steam didn't return a valid upload batch ID. Try again later."))
        }

        var uploadedCount = 0
        do {
            for (idx, item) in prepared.enumerated() {
                try Task.checkCancellation()
                progressLabel = L("Uploading (%@/%@): %@", idx + 1, prepared.count, item.entry.displayTitle)
                progressFraction = Double(completedOffset + idx) / Double(max(totalWork, 1))

                let beginFileReq = CCloud_ClientBeginFileUpload_Request(
                    appID: StS1Workshop.appID,
                    fileSize: UInt32(item.rawData.count),
                    rawFileSize: UInt32(item.rawData.count),
                    fileSha: item.sha1,
                    timeStamp: item.timestamp,
                    filename: item.entry.cloudFilename,
                    platformsToSync: 0xFFFFFFFF,
                    cellID: steam.cellID,
                    canEncrypt: false,
                    isSharedFile: false,
                    uploadBatchID: batchID
                )
                let (beginFileRes, beginFileBody) = try await steam.workshopCall(.cloudClientBeginFileUpload, timeout: 25) { _ in
                    beginFileReq.serialize()
                }
                try Self.check(beginFileRes, context: L("Starting upload of %@", item.entry.relativePath))
                let beginFileResp = try CCloud_ClientBeginFileUpload_Response.deserialize(from: beginFileBody)

                let uploadPayload: Data
                if beginFileResp.encryptFile {
                    let key = try await fetchClientEncryptionKey()
                    uploadPayload = try SteamCloudCrypto.encryptSymmetric(plaintext: item.rawData, key: key)
                } else {
                    uploadPayload = item.rawData
                }

                // No blocks: Steam already holds a file with this content, often the game's own spare copy.
                // Nothing is waiting to be committed then, and Steam answers a commit with an error.
                if beginFileResp.blockRequests.isEmpty {
                    SteamLog.event("[sts1-cloud] \(item.entry.relativePath) already stored; nothing to send")
                    uploadedCount += 1
                    continue
                }

                // Upload each storage block returned by Steam.
                do {
                    for block in beginFileResp.blockRequests {
                        try Task.checkCancellation()
                        try await uploadBlock(block, payload: uploadPayload, relativePath: item.entry.relativePath)
                    }
                } catch {
                    // Inform Steam that this file transfer did not succeed before aborting the batch.
                    let abortReq = CCloud_ClientCommitFileUpload_Request(
                        transferSucceeded: false,
                        appID: StS1Workshop.appID,
                        fileSha: item.sha1,
                        filename: item.entry.cloudFilename
                    )
                    _ = try? await steam.workshopCall(.cloudClientCommitFileUpload, timeout: 15) { _ in
                        abortReq.serialize()
                    }
                    throw error
                }

                let commitReq = CCloud_ClientCommitFileUpload_Request(
                    transferSucceeded: true,
                    appID: StS1Workshop.appID,
                    fileSha: item.sha1,
                    filename: item.entry.cloudFilename
                )
                let (commitRes, commitBody) = try await steam.workshopCall(.cloudClientCommitFileUpload, timeout: 25) { _ in
                    commitReq.serialize()
                }
                try Self.check(commitRes, context: L("Committing %@", item.entry.relativePath))
                let commitResp = try CCloud_ClientCommitFileUpload_Response.deserialize(from: commitBody)
                guard commitResp.fileCommitted else {
                    throw StS1Workshop.Failure(L("Steam didn't confirm committing %@. Try again later.", item.entry.relativePath))
                }

                uploadedCount += 1
                progressFraction = Double(completedOffset + uploadedCount) / Double(max(totalWork, 1))
            }

            // Step 4: CompleteAppUploadBatchBlocking (EResult.OK = 1)
            progressLabel = L("Finishing the Steam Cloud batch…")
            try await completeUploadBatch(batchID: batchID, eresult: 1)
        } catch {
            // Always close the batch on error/cancel so Steam never leaves the account locked.
            try? await completeUploadBatch(batchID: batchID, eresult: 2)
            guard uploadedCount > 0, !(error is CancellationError) else { throw error }
            throw StS1Workshop.Failure(((error as? LocalizedError)?.errorDescription ?? SteamSignIn.message(error)) + "\n\n"
                + L("Some saves were already uploaded. Upload again before you play on another device."))
        }

        // Compare with Steam's own list before calling it done.
        try await refreshForOperation(strict: true)
        let stored = Dictionary(entries.map { ($0.relativePath.lowercased(), $0.cloud?.sha1) }, uniquingKeysWith: { $1 })
        if let missing = prepared.first(where: { stored[$0.entry.relativePath.lowercased()] != $0.sha1 }) {
            throw StS1Workshop.Failure(L("Steam didn't keep the new version of %@. Upload again before you play on another device.", missing.entry.relativePath))
        }
        return uploadedCount
    }

    private func uploadBlock(_ block: ClientCloudFileUploadBlockDetails, payload: Data, relativePath: String) async throws {
        guard !block.urlHost.isEmpty else {
            throw StS1Workshop.Failure(L("Steam didn't return an upload host for %@.", relativePath))
        }
        let scheme = block.useHTTPS ? "https" : "http"
        let path = block.urlPath.hasPrefix("/") ? block.urlPath : ("/" + block.urlPath)
        guard let url = URL(string: "\(scheme)://\(block.urlHost)\(path)") else {
            throw StS1Workshop.Failure(L("Couldn't parse the upload URL for %@.", relativePath))
        }

        let bodyData: Data
        if !block.explicitBodyData.isEmpty {
            bodyData = block.explicitBodyData
        } else if block.blockLength > 0 {
            let start = Int(block.blockOffset)
            let end = start + Int(block.blockLength)
            guard start >= 0 && end <= payload.count else {
                throw StS1Workshop.Failure(L("Upload chunk out of range (%@: %@..<%@ / %@).", relativePath, start, end, payload.count))
            }
            bodyData = payload.subdata(in: start..<end)
        } else {
            bodyData = Data()
        }

        var request = URLRequest(url: url)
        request.httpMethod = block.httpMethodString
        for header in block.requestHeaders {
            let lower = header.name.lowercased()
            if lower == "host" || lower == "content-length" { continue }
            request.setValue(header.value, forHTTPHeaderField: header.name)
        }

        let response: URLResponse
        if bodyData.isEmpty {
            response = try await Self.transferSession.data(for: request).1
        } else {
            response = try await Self.transferSession.upload(for: request, from: bodyData).1
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw StS1Workshop.Failure(L("Uploading %@ to cloud storage failed (HTTP %@).", relativePath, status))
        }
    }

    private func completeUploadBatch(batchID: UInt64, eresult: UInt32) async throws {
        let completeReq = CCloud_CompleteAppUploadBatch_Request(
            appID: StS1Workshop.appID,
            batchID: batchID,
            batchEResult: eresult
        )
        let (res, _) = try await steam.workshopCall(.cloudCompleteAppUploadBatch, timeout: 25) { _ in
            completeReq.serialize()
        }
        if eresult == 1 {
            try Self.check(res, context: L("Finishing the Steam Cloud upload batch"))
        }
    }

    private static func check(_ eresult: Int32, context: String) throws {
        // 0 means the reply had no result code. Steam always sends 1 for success.
        guard eresult == 1 else {
            let detail: String
            switch eresult {
            case 2: detail = L("Steam Cloud is temporarily unavailable. Try again later.")
            case 8: detail = L("Invalid request (try refreshing the cloud save list).")
            case 9: detail = L("The save file wasn't found in the cloud.")
            case 15: detail = L("This account can't access this app's Steam Cloud saves.")
            case 16: detail = L("Steam Cloud timed out. Try again later.")
            case 25: detail = L("Steam Cloud quota or batch limit reached. Try again later.")
            case 84: detail = L("Too many operations. Wait a moment and try again.")
            default: detail = L("Steam returned error code %@.", eresult)
            }
            throw StS1Workshop.Failure(L("%@ failed: %@", context, detail))
        }
    }

    private func report(_ error: Error, context: String) {
        self.error = (error as? LocalizedError)?.errorDescription ?? SteamSignIn.message(error)
        let reason = (error as? StS1Workshop.Failure)?.errorDescription ?? SteamSignIn.reason(error)
        SteamLog.event("[sts1-cloud] \(context) failed: \(reason)")
    }
}
