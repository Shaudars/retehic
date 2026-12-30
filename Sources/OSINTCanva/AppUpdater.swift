import Foundation
import SwiftUI
import AppKit
import CryptoKit
import UserNotifications

// MARK: - Update Manifest & Release Models

struct AppUpdateAsset: Codable, Equatable, Sendable {
    let url: String
    let sha256: String?
}

struct AppUpdateManifest: Codable, Equatable, Sendable {
    let version: String
    let tag: String
    let publishedAt: String?
    let commit: String?
    let notes: String?
    let htmlUrl: String?
    let macos: AppUpdateAsset?
    let windowsInstaller: AppUpdateAsset?
    let windowsPortable: AppUpdateAsset?
}

struct AvailableAppUpdate: Equatable, Sendable {
    let version: String
    let tag: String
    let notes: String
    let publishedAt: String?
    let commit: String?
    let releasePageURL: String
    let downloadURL: String
    let expectedSHA256: String?
}

enum AppUpdatePhase: Equatable {
    case idle
    case checking
    case available(AvailableAppUpdate)
    case upToDate(String)
    case downloading(Double)
    case installing
    case error(String)
}

// MARK: - Nonisolated GitHub Release DTOs

private struct GitHubReleaseDTO: Decodable {
    let tag_name: String
    let name: String?
    let body: String?
    let html_url: String?
    let published_at: String?
    let draft: Bool?
    let prerelease: Bool?
    let assets: [GitHubReleaseAssetDTO]?
}

private struct GitHubReleaseAssetDTO: Decodable {
    let name: String
    let browser_download_url: String
}

// MARK: - Streaming Download Delegate

private final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let onProgress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var savedFileURL: URL?
    private var fileMoveError: Error?
    private var lastReportedBucket: Int = -1

    init(
        destinationURL: URL,
        continuation: CheckedContinuation<URL, Error>,
        onProgress: @escaping @Sendable (Double) -> Void
    ) {
        self.destinationURL = destinationURL
        self.continuation = continuation
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        let bucket = Int((fraction * 100.0).rounded())
        lock.lock()
        let shouldReport = bucket != lastReportedBucket
        if shouldReport { lastReportedBucket = bucket }
        lock.unlock()
        if shouldReport {
            onProgress(fraction)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        do {
            try? FileManager.default.removeItem(at: destinationURL)
            try FileManager.default.moveItem(at: location, to: destinationURL)
            lock.lock()
            savedFileURL = destinationURL
            lock.unlock()
        } catch {
            lock.lock()
            fileMoveError = error
            lock.unlock()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        guard let cont = continuation else {
            lock.unlock()
            return
        }
        continuation = nil
        let err = error ?? fileMoveError
        let saved = savedFileURL
        lock.unlock()

        if let err {
            cont.resume(throwing: err)
            return
        }
        if let http = task.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            cont.resume(throwing: NSError(
                domain: "AppUpdater",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Download failed with HTTP \(http.statusCode)."]
            ))
            return
        }
        if let saved {
            cont.resume(returning: saved)
        } else {
            cont.resume(throwing: NSError(
                domain: "AppUpdater",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Downloaded update archive could not be saved."]
            ))
        }
    }
}

// MARK: - Main-Actor AppUpdater Controller

@MainActor
final class AppUpdater: ObservableObject {
    static let shared = AppUpdater()

    static let githubRepo = "Shaudars/retehic"
    static let skippedVersionDefaultsKey = "retehic.updater.skippedVersion"

    @Published var phase: AppUpdatePhase = .idle
    @Published var availableUpdate: AvailableAppUpdate? = nil
    @Published var isBannerVisible: Bool = false

    private var pollTask: Task<Void, Never>? = nil
    private var activeObserver: NSObjectProtocol? = nil
    private var transientHideTask: Task<Void, Never>? = nil
    private var dismissedSessionVersion: String? = nil
    private var lastCheckedAt: Date? = nil
    private var isBusy: Bool = false
    private let checkSession: URLSession

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 30
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpAdditionalHeaders = [
            "User-Agent": "retehic-macos-updater/1.0"
        ]
        self.checkSession = URLSession(configuration: cfg)
    }

    var currentVersion: String {
        if let raw = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return "1.1.0"
    }

    func startAutomaticChecks() {
        guard pollTask == nil else { return }

        if activeObserver == nil {
            activeObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let last = self.lastCheckedAt, Date().timeIntervalSince(last) < 600 {
                        return
                    }
                    Task { await self.checkForUpdates(userInitiated: false) }
                }
            }
        }

        pollTask = Task { [weak self] in
            // Short delay so cold startup stays instant
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            while !Task.isCancelled {
                guard let self else { break }
                await self.checkForUpdates(userInitiated: false)
                // Re-check every 15 minutes while app stays open
                try? await Task.sleep(nanoseconds: 900_000_000_000)
            }
        }
    }

    func showUpdateBanner() {
        if availableUpdate != nil {
            withAnimation(.spring(duration: 0.28)) {
                isBannerVisible = true
                if let update = availableUpdate {
                    phase = .available(update)
                }
            }
        } else {
            Task { await checkForUpdates(userInitiated: true) }
        }
    }

    func dismissBannerForNow() {
        if let ver = availableUpdate?.version {
            dismissedSessionVersion = ver
        }
        withAnimation(.easeOut(duration: 0.2)) {
            isBannerVisible = false
        }
    }

    func skipAvailableVersion() {
        if let ver = availableUpdate?.version {
            UserDefaults.standard.set(ver, forKey: Self.skippedVersionDefaultsKey)
            dismissedSessionVersion = ver
        }
        withAnimation(.easeOut(duration: 0.2)) {
            isBannerVisible = false
        }
    }

    func checkForUpdates(userInitiated: Bool) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }

        transientHideTask?.cancel()
        if userInitiated {
            withAnimation(.spring(duration: 0.25)) {
                phase = .checking
                isBannerVisible = true
            }
        }

        let localVer = currentVersion
        let result = await Self.fetchLatestUpdateOffMain(session: checkSession, currentVersion: localVer)
        lastCheckedAt = Date()

        switch result {
        case .success(let maybeUpdate):
            if let update = maybeUpdate {
                let previouslyNotified = availableUpdate?.version == update.version
                availableUpdate = update
                phase = .available(update)

                let skipped = UserDefaults.standard.string(forKey: Self.skippedVersionDefaultsKey)
                let shouldPopup = userInitiated || (
                    dismissedSessionVersion != update.version &&
                    skipped != update.version
                )

                if shouldPopup {
                    withAnimation(.spring(duration: 0.3)) {
                        isBannerVisible = true
                    }
                    if !userInitiated && !previouslyNotified {
                        postSystemNotificationIfPossible(for: update)
                    }
                }
            } else {
                availableUpdate = nil
                if userInitiated {
                    phase = .upToDate(localVer)
                    withAnimation(.spring(duration: 0.25)) {
                        isBannerVisible = true
                    }
                    scheduleAutoHideBanner(afterNanoseconds: 3_500_000_000)
                } else if case .checking = phase {
                    phase = .idle
                }
            }

        case .failure(let err):
            if userInitiated {
                phase = .error(err.localizedDescription)
                withAnimation(.spring(duration: 0.25)) {
                    isBannerVisible = true
                }
            }
        }
    }

    func installAvailableUpdate() async {
        guard let update = availableUpdate, !isBusy else { return }
        isBusy = true
        transientHideTask?.cancel()

        withAnimation(.easeInOut(duration: 0.2)) {
            isBannerVisible = true
            phase = .downloading(0.0)
        }

        let stageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("retehic-update-\(UUID().uuidString)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)
            let zipURL = stageDir.appendingPathComponent("retehic-macos-update.zip")

            let allowedPrefix = "https://github.com/\(Self.githubRepo)/releases/download/"
            guard update.downloadURL.hasPrefix(allowedPrefix),
                  let downloadURL = URL(string: update.downloadURL) else {
                throw NSError(
                    domain: "AppUpdater",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "Refusing update download from untrusted or invalid URL."]
                )
            }

            let downloadedZip = try await Self.downloadArchiveOffMain(
                from: downloadURL,
                to: zipURL,
                onProgress: { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if case .downloading = self.phase {
                            self.phase = .downloading(progress)
                        }
                    }
                }
            )

            withAnimation(.easeInOut(duration: 0.18)) {
                phase = .installing
            }

            let stagedAppURL = try await Self.verifyAndExtractMacBundleOffMain(
                zipURL: downloadedZip,
                stageDir: stageDir,
                expectedSHA256: update.expectedSHA256
            )

            let currentBundleURL = Bundle.main.bundleURL
            if currentBundleURL.pathExtension.lowercased() == "app" {
                // Persist current workspace so relaunch restores all open/unsaved investigation nodes
                GraphViewModel.shared.savePendingUpdateSession()
                try Self.spawnDetachedSwapAndRelaunch(
                    currentAppURL: currentBundleURL,
                    stagedAppURL: stagedAppURL,
                    stageDir: stageDir
                )
                NSApplication.shared.terminate(nil)
                return
            } else {
                // Running outside a .app bundle (e.g. `swift run`): place updated bundle in ~/Downloads
                let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                    ?? FileManager.default.temporaryDirectory
                let destURL = downloadsDir.appendingPathComponent("retehic.app")
                try? FileManager.default.removeItem(at: destURL)
                try FileManager.default.moveItem(at: stagedAppURL, to: destURL)
                try? FileManager.default.removeItem(at: stageDir)
                NSWorkspace.shared.activateFileViewerSelecting([destURL])
                isBusy = false
                phase = .upToDate(update.version)
                availableUpdate = nil
                scheduleAutoHideBanner(afterNanoseconds: 4_000_000_000)
                return
            }
        } catch {
            try? FileManager.default.removeItem(at: stageDir)
            isBusy = false
            withAnimation(.easeInOut(duration: 0.2)) {
                phase = .error(error.localizedDescription)
            }
        }
    }

    private func scheduleAutoHideBanner(afterNanoseconds ns: UInt64) {
        transientHideTask?.cancel()
        transientHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: ns)
            guard !Task.isCancelled, let self else { return }
            if case .upToDate = self.phase {
                withAnimation(.easeOut(duration: 0.22)) {
                    self.isBannerVisible = false
                    self.phase = .idle
                }
            }
        }
    }

    private func postSystemNotificationIfPossible(for update: AvailableAppUpdate) {
        // Guard carefully: UNUserNotificationCenter throws an ObjC exception if not running from a valid .app bundle
        guard Bundle.main.bundleURL.pathExtension.lowercased() == "app",
              let bundleId = Bundle.main.bundleIdentifier,
              !bundleId.isEmpty else {
            return
        }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "retehic \(update.tag) Available"
            content.body = update.notes.isEmpty
                ? "Open retehic and click Update Now to install without using the terminal."
                : update.notes
            content.sound = .default
            let req = UNNotificationRequest(
                identifier: "retehic-update-\(update.version)",
                content: content,
                trigger: nil
            )
            center.add(req, withCompletionHandler: nil)
        }
    }

    // MARK: - Nonisolated Networking, Verification, Extraction & Swap Helpers

    nonisolated static func compareSemver(_ remoteRaw: String, isNewerThan localRaw: String) -> Bool {
        let rParts = parseSemverParts(remoteRaw)
        let lParts = parseSemverParts(localRaw)
        let count = max(rParts.count, lParts.count, 3)
        for i in 0..<count {
            let r = i < rParts.count ? rParts[i] : 0
            let l = i < lParts.count ? lParts[i] : 0
            if r != l { return r > l }
        }
        return false
    }

    nonisolated private static func parseSemverParts(_ raw: String) -> [Int] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        if let dash = s.firstIndex(of: "-") {
            s = String(s[..<dash])
        }
        return s.split(separator: ".").map { Int($0) ?? 0 }
    }

    nonisolated private static func fetchLatestUpdateOffMain(
        session: URLSession,
        currentVersion: String
    ) async -> Result<AvailableAppUpdate?, Error> {
        let cacheBust = Int(Date().timeIntervalSince1970)
        let manifestURLString = "https://github.com/\(githubRepo)/releases/latest/download/latest.json?t=\(cacheBust)"

        // 1. Try fast CDN-served latest.json manifest first (includes SHA-256 checksums, no 60/hr API rate limit)
        if let manifestURL = URL(string: manifestURLString) {
            var req = URLRequest(url: manifestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let manifest = try? JSONDecoder().decode(AppUpdateManifest.self, from: data),
               let macAsset = manifest.macos,
               !macAsset.url.isEmpty {
                if compareSemver(manifest.version, isNewerThan: currentVersion) {
                    let cleanNotes = (manifest.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    return .success(AvailableAppUpdate(
                        version: manifest.version,
                        tag: manifest.tag.isEmpty ? "v\(manifest.version)" : manifest.tag,
                        notes: cleanNotes,
                        publishedAt: manifest.publishedAt,
                        commit: manifest.commit,
                        releasePageURL: manifest.htmlUrl ?? "https://github.com/\(githubRepo)/releases/latest",
                        downloadURL: macAsset.url,
                        expectedSHA256: macAsset.sha256
                    ))
                } else {
                    return .success(nil)
                }
            }
        }

        // 2. Fallback to GitHub Releases REST API (handles manual releases without latest.json)
        guard let apiURL = URL(string: "https://api.github.com/repos/\(githubRepo)/releases/latest") else {
            return .failure(NSError(
                domain: "AppUpdater",
                code: -3,
                userInfo: [NSLocalizedDescriptionKey: "Invalid GitHub Releases API URL."]
            ))
        }
        do {
            var req = URLRequest(url: apiURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 14)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                throw NSError(domain: "AppUpdater", code: -4, userInfo: [NSLocalizedDescriptionKey: "No HTTP response from GitHub."])
            }
            if http.statusCode == 404 {
                // Repository has no published releases yet
                return .success(nil)
            }
            guard (200...299).contains(http.statusCode) else {
                throw NSError(
                    domain: "AppUpdater",
                    code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: "GitHub update check returned HTTP \(http.statusCode)."]
                )
            }

            let release = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
            if release.draft == true { return .success(nil) }

            let remoteVersion = release.tag_name.hasPrefix("v") || release.tag_name.hasPrefix("V")
                ? String(release.tag_name.dropFirst())
                : release.tag_name
            guard compareSemver(remoteVersion, isNewerThan: currentVersion) else {
                return .success(nil)
            }

            let assets = release.assets ?? []
            let macAsset = assets.first(where: {
                let lower = $0.name.lowercased()
                return lower.contains("macos") && lower.hasSuffix(".zip")
            }) ?? assets.first(where: { $0.name.lowercased().hasSuffix(".zip") })

            guard let macAsset else {
                return .success(nil)
            }

            let summary = Self.summarizeReleaseNotes(release.body ?? release.name ?? "")
            return .success(AvailableAppUpdate(
                version: remoteVersion,
                tag: release.tag_name,
                notes: summary,
                publishedAt: release.published_at,
                commit: nil,
                releasePageURL: release.html_url ?? "https://github.com/\(githubRepo)/releases/latest",
                downloadURL: macAsset.browser_download_url,
                expectedSHA256: nil
            ))
        } catch {
            return .failure(error)
        }
    }

    nonisolated private static func summarizeReleaseNotes(_ raw: String) -> String {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix(">") && !$0.hasPrefix("**macOS") && !$0.hasPrefix("**Windows") }
        guard let first = lines.first else { return "New release available on GitHub." }
        let cleaned = first
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
        return cleaned.count > 160 ? String(cleaned.prefix(157)) + "…" : cleaned
    }

    nonisolated private static func downloadArchiveOffMain(
        from url: URL,
        to destinationURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 30
            cfg.timeoutIntervalForResource = 300
            cfg.httpAdditionalHeaders = ["User-Agent": "retehic-macos-updater/1.0"]
            let delegate = UpdateDownloadDelegate(
                destinationURL: destinationURL,
                continuation: continuation,
                onProgress: onProgress
            )
            let dlSession = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
            let task = dlSession.downloadTask(with: url)
            task.resume()
            dlSession.finishTasksAndInvalidate()
        }
    }

    nonisolated private static func verifyAndExtractMacBundleOffMain(
        zipURL: URL,
        stageDir: URL,
        expectedSHA256: String?
    ) async throws -> URL {
        if let expected = expectedSHA256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !expected.isEmpty {
            let fileData = try Data(contentsOf: zipURL, options: .mappedIfSafe)
            let digest = SHA256.hash(data: fileData)
            let actual = digest.map { String(format: "%02x", $0) }.joined()
            guard actual == expected else {
                throw NSError(
                    domain: "AppUpdater",
                    code: -10,
                    userInfo: [NSLocalizedDescriptionKey: "SHA-256 checksum mismatch for downloaded macOS update."]
                )
            }
        }

        let unpackDir = stageDir.appendingPathComponent("unpacked", isDirectory: true)
        try FileManager.default.createDirectory(at: unpackDir, withIntermediateDirectories: true)

        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zipURL.path, unpackDir.path]
        try ditto.run()
        ditto.waitUntilExit()

        guard ditto.terminationStatus == 0 else {
            throw NSError(
                domain: "AppUpdater",
                code: Int(ditto.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: "Failed to unpack macOS update archive (ditto exit \(ditto.terminationStatus))."]
            )
        }

        let candidateApp = unpackDir.appendingPathComponent("retehic.app", isDirectory: true)
        let appURL: URL
        if FileManager.default.fileExists(atPath: candidateApp.path) {
            appURL = candidateApp
        } else {
            let items = (try? FileManager.default.contentsOfDirectory(at: unpackDir, includingPropertiesForKeys: nil)) ?? []
            guard let found = items.first(where: { $0.pathExtension.lowercased() == "app" }) else {
                throw NSError(
                    domain: "AppUpdater",
                    code: -11,
                    userInfo: [NSLocalizedDescriptionKey: "Update archive did not contain retehic.app."]
                )
            }
            appURL = found
        }

        let execPath = appURL.appendingPathComponent("Contents/MacOS/retehic").path
        guard FileManager.default.isExecutableFile(atPath: execPath) else {
            throw NSError(
                domain: "AppUpdater",
                code: -12,
                userInfo: [NSLocalizedDescriptionKey: "Extracted retehic.app is missing its executable binary."]
            )
        }

        // Clear any quarantine extended attributes so non-notarized relaunch is seamless
        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-cr", appURL.path]
        try? xattr.run()
        xattr.waitUntilExit()

        return appURL
    }

    nonisolated private static func spawnDetachedSwapAndRelaunch(
        currentAppURL: URL,
        stagedAppURL: URL,
        stageDir: URL
    ) throws {
        let script = """
        for i in {1..150}; do
          kill -0 "$APP_PID" 2>/dev/null || break
          sleep 0.1
        done
        BACKUP_APP="${OLD_APP}.backup.$$"
        if mv "$OLD_APP" "$BACKUP_APP" 2>/dev/null && mv "$NEW_APP" "$OLD_APP" 2>/dev/null; then
          rm -rf "$BACKUP_APP" "$STAGE_DIR"
          open "$OLD_APP"
        else
          [[ -d "$BACKUP_APP" && ! -d "$OLD_APP" ]] && mv "$BACKUP_APP" "$OLD_APP"
          /usr/bin/osascript \
            -e 'on run argv' \
            -e 'set oldApp to item 1 of argv' \
            -e 'set newApp to item 2 of argv' \
            -e 'set stageDir to item 3 of argv' \
            -e 'do shell script "rm -rf " & quoted form of oldApp & " && mv " & quoted form of newApp & " " & quoted form of oldApp & " && rm -rf " & quoted form of stageDir with administrator privileges' \
            -e 'end run' -- "$OLD_APP" "$NEW_APP" "$STAGE_DIR" && open "$OLD_APP"
        fi
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-c", script]
        var env = ProcessInfo.processInfo.environment
        env["APP_PID"] = "\(ProcessInfo.processInfo.processIdentifier)"
        env["OLD_APP"] = currentAppURL.path
        env["NEW_APP"] = stagedAppURL.path
        env["STAGE_DIR"] = stageDir.path
        proc.environment = env
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
    }
}

// MARK: - Floating In-App Update Notification Banner / Card

struct UpdateNotificationOverlay: View {
    @ObservedObject var updater: AppUpdater

    var body: some View {
        if updater.isBannerVisible {
            cardContent
                .padding(14)
                .frame(width: 345)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 13))
                .overlay(
                    RoundedRectangle(cornerRadius: 13)
                        .strokeBorder(borderColor, lineWidth: 1.2)
                )
                .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private var borderColor: Color {
        switch updater.phase {
        case .error:
            return Color.red.opacity(0.6)
        case .upToDate:
            return Color.green.opacity(0.55)
        default:
            return Color.cyan.opacity(0.55)
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        switch updater.phase {
        case .idle:
            EmptyView()

        case .checking:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Checking GitHub for Updates…")
                        .font(.callout.weight(.semibold))
                    Text("Current version: v\(updater.currentVersion)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                closeButton
            }

        case .upToDate(let ver):
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("retehic is Up to Date")
                        .font(.callout.weight(.semibold))
                    Text("Running latest version v\(ver)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                closeButton
            }

        case .available(let update):
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.cyan.opacity(0.20))
                            .frame(width: 30, height: 30)
                        Image(systemName: "arrow.down.circle.dotted")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.cyan)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("Update Available")
                                .font(.callout.weight(.bold))
                            Text(update.tag)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.cyan, in: Capsule())
                        }
                        Text("Installed: v\(updater.currentVersion)\(update.commit.map { " • Commit \($0)" } ?? "")")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)
                    closeButton
                }

                if !update.notes.isEmpty {
                    Text(update.notes)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(3)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 7))
                }

                HStack(spacing: 8) {
                    Button {
                        Task { await updater.installAvailableUpdate() }
                    } label: {
                        Label("Update & Relaunch", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                            .font(.caption.weight(.bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                    .controlSize(.small)

                    if let url = URL(string: update.releasePageURL) {
                        Button("Notes") {
                            NSWorkspace.shared.open(url)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Spacer()

                    Button("Skip") {
                        updater.skipAvailableVersion()
                    }
                    .font(.caption2)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }

        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.cyan)
                    Text("Downloading Update…")
                        .font(.callout.weight(.semibold))
                    Spacer()
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(.cyan)
                }
                ProgressView(value: progress, total: 1.0)
                    .tint(.cyan)
                Text("Your open investigation will be restored automatically after relaunch.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

        case .installing:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Installing & Relaunching…")
                        .font(.callout.weight(.semibold))
                    Text("Verifying package and replacing app bundle")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

        case .error(let msg):
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Update Failed")
                            .font(.callout.weight(.semibold))
                        Text(msg)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    Spacer()
                    closeButton
                }
                HStack(spacing: 8) {
                    if updater.availableUpdate != nil {
                        Button("Retry") {
                            Task { await updater.installAvailableUpdate() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)
                        .controlSize(.small)
                    } else {
                        Button("Check Again") {
                            Task { await updater.checkForUpdates(userInitiated: true) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if let urlStr = updater.availableUpdate?.releasePageURL,
                       let url = URL(string: urlStr) {
                        Button("Download in Browser") {
                            NSWorkspace.shared.open(url)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var closeButton: some View {
        Button {
            updater.dismissBannerForNow()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
    }
}
