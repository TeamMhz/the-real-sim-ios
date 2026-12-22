import Foundation
import CryptoKit

/// In-app game updates. The game files are content-addressed by SHA-256 in a
/// manifest. Newer files are downloaded into Application Support and served in
/// place of the bundled copies, so a new game version needs no new .ipa.
struct GameManifest: Codable {
    struct Entry: Codable { let h: String; let s: Int }
    let build: Int
    let label: String
    let files: [String: Entry]
}

final class GameUpdater {
    static let repo = "TeamMhz/the-real-sim-ios"
    static let mainBase = URL(string: "https://raw.githubusercontent.com/\(repo)/main/www/")!

    let bundleRoot = Bundle.main.resourceURL!.appendingPathComponent("www")
    let otaRoot: URL
    let blobs: URL
    let otaManifestURL: URL
    let bundled: GameManifest
    private(set) var active: GameManifest
    private(set) var activeIsOTA = false
    private var pending: GameManifest?
    private var pendingBase = GameUpdater.mainBase
    private var busy = false

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        otaRoot = support.appendingPathComponent("game-ota")
        blobs = otaRoot.appendingPathComponent("blobs")
        otaManifestURL = otaRoot.appendingPathComponent("manifest.json")
        try? FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
        let b = (try? Data(contentsOf: bundleRoot.appendingPathComponent("manifest.json")))
            .flatMap { try? JSONDecoder().decode(GameManifest.self, from: $0) }
            ?? GameManifest(build: 0, label: "", files: [:])
        bundled = b
        active = b
        if let d = try? Data(contentsOf: otaManifestURL),
           let m = try? JSONDecoder().decode(GameManifest.self, from: d) {
            if m.build > b.build {
                active = m
                activeIsOTA = true
            } else {
                // A newer .ipa was installed: its bundled game wins, drop old downloads.
                try? FileManager.default.removeItem(at: otaRoot)
                try? FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
            }
        }
    }

    /// Where to read a requested game file from: a downloaded blob or the app bundle.
    func resolve(_ path: String) -> URL? {
        if path == "manifest.json" {
            return activeIsOTA ? otaManifestURL : bundleRoot.appendingPathComponent(path)
        }
        if activeIsOTA, let e = active.files[path] {
            let blob = blobs.appendingPathComponent(e.h)
            if FileManager.default.fileExists(atPath: blob.path) { return blob }
        }
        let f = bundleRoot.appendingPathComponent(path).standardizedFileURL
        guard f.path.hasPrefix(bundleRoot.standardizedFileURL.path) else { return nil }
        return f
    }

    private func needsDownload(_ path: String, _ e: GameManifest.Entry) -> Bool {
        if bundled.files[path]?.h == e.h { return false }
        return !FileManager.default.fileExists(atPath: blobs.appendingPathComponent(e.h).path)
    }

    /// The raw URL pinned to the newest commit, so the manifest and every file come
    /// from the same version (the "main" URLs are cached for minutes, file by file).
    private func latestBase() async -> URL {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/commits/main")!)
        req.setValue("application/vnd.github.sha", forHTTPHeaderField: "Accept")
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.timeoutInterval = 15
        if let (d, r) = try? await URLSession.shared.data(for: req),
           (r as? HTTPURLResponse)?.statusCode == 200,
           let sha = String(data: d, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           sha.count == 40 {
            return URL(string: "https://raw.githubusercontent.com/\(Self.repo)/\(sha)/www/")!
        }
        return Self.mainBase
    }

    struct CheckResult: Codable {
        let available: Bool
        let current: String
        let currentBuild: Int
        var label: String = ""
        var build: Int = 0
        var files: Int = 0
        var bytes: Int = 0
        var error: String? = nil
    }

    func check() async -> CheckResult {
        var cur = CheckResult(available: false, current: active.label, currentBuild: active.build)
        do {
            let base = await latestBase()
            var req = URLRequest(url: base.appendingPathComponent("manifest.json"))
            req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            req.timeoutInterval = 20
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                cur.error = "no-manifest"; return cur
            }
            let m = try JSONDecoder().decode(GameManifest.self, from: data)
            guard m.build > active.build else { return cur }
            let need = m.files.filter { needsDownload($0.key, $0.value) }
            pending = m
            pendingBase = base
            cur = CheckResult(available: true, current: active.label, currentBuild: active.build,
                              label: m.label, build: m.build, files: need.count,
                              bytes: need.values.reduce(0) { $0 + $1.s })
            return cur
        } catch {
            cur.error = "offline"
            return cur
        }
    }

    /// Downloads every changed file, verifies its hash, then switches to the new
    /// manifest in one step. If anything fails the current game stays as it is.
    func install(progress: @escaping (Int, Int) -> Void) async throws {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        if pending == nil { _ = await check() }
        guard let m = pending else { return }
        let todo = m.files.filter { needsDownload($0.key, $0.value) }.map { ($0.key, $0.value) }
        let total = todo.reduce(0) { $0 + $1.1.s }
        var done = 0
        progress(0, total)
        var it = todo.makeIterator()
        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<6 {
                if let (path, e) = it.next() { group.addTask { try await self.download(path, e) } }
            }
            while let n = try await group.next() {
                done += n
                progress(done, total)
                if let (path, e) = it.next() { group.addTask { try await self.download(path, e) } }
            }
        }
        let data = try JSONEncoder().encode(m)
        try data.write(to: otaManifestURL, options: .atomic)
        active = m
        activeIsOTA = true
        pending = nil
        cleanup()
    }

    private func download(_ path: String, _ e: GameManifest.Entry) async throws -> Int {
        let url = path.split(separator: "/").reduce(pendingBase) { $0.appendingPathComponent(String($1)) }
        var lastError: Error = URLError(.unknown)
        for _ in 0..<3 {
            do {
                var req = URLRequest(url: url)
                req.timeoutInterval = 60
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let h = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard h == e.h else { throw URLError(.cannotDecodeContentData) }
                try data.write(to: blobs.appendingPathComponent(e.h), options: .atomic)
                return e.s
            } catch { lastError = error }
        }
        throw lastError
    }

    /// Delete downloaded files the active version no longer uses.
    private func cleanup() {
        let keep = Set(active.files.values.map { $0.h })
        let items = (try? FileManager.default.contentsOfDirectory(atPath: blobs.path)) ?? []
        for name in items where !keep.contains(name) {
            try? FileManager.default.removeItem(at: blobs.appendingPathComponent(name))
        }
    }
}
