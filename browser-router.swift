import Cocoa
import CoreServices

let identifier = "local.portable-link"
struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

func run(_ path: String, _ args: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    try process.run()
    process.waitUntilExit()
    if process.terminationStatus != 0 { throw Failure("\(path) failed") }
}

func build() throws {
    let source = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    let folder = source.deletingLastPathComponent()
    let fm = FileManager.default
    let buildDirectory = folder.appendingPathComponent("build.noindex", isDirectory: true)
    try fm.createDirectory(at: buildDirectory, withIntermediateDirectories: true)
    let destination = buildDirectory.appendingPathComponent("browser-router.app")
    let staging = buildDirectory.appendingPathComponent(".build-\(UUID().uuidString)")
    try fm.createDirectory(at: staging, withIntermediateDirectories: false)
    let backup = staging.appendingPathComponent("previous.app")
    defer {
        if fm.fileExists(atPath: backup.path) && !fm.fileExists(atPath: destination.path) {
            do { try fm.moveItem(at: backup, to: destination) }
            catch { fputs("Browser Router: previous app retained at \(backup.path)\n", stderr) }
        }
        if fm.fileExists(atPath: destination.path) || !fm.fileExists(atPath: backup.path) {
            try? fm.removeItem(at: staging)
        }
    }
    let app = staging.appendingPathComponent(destination.lastPathComponent)
    let contents = app.appendingPathComponent("Contents")
    try fm.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
    let info: [String: Any] = [
        "CFBundleIdentifier": identifier, "CFBundleExecutable": "browser-router",
        "CFBundleName": "Browser Router", "CFBundleDisplayName": "Browser Router",
        "CFBundlePackageType": "APPL", "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleVersion": "5.0.0", "CFBundleShortVersionString": "5.0.0",
        "CFBundleDevelopmentRegion": "en", "LSMinimumSystemVersion": "12.0",
        "LSBackgroundOnly": true,
        "CFBundleURLTypes": [["CFBundleTypeRole": "Viewer", "CFBundleURLName": "Web site URL",
                              "CFBundleURLSchemes": ["http", "https"]]],
        "CFBundleDocumentTypes": [["CFBundleTypeRole": "Viewer", "CFBundleTypeName": "HTML document",
                                   "LSItemContentTypes": ["public.html"]]]
    ]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: contents.appendingPathComponent("Info.plist"))
    #if arch(arm64)
    let target = "arm64-apple-macos12.0"
    #else
    let target = "x86_64-apple-macos12.0"
    #endif
    try run("/usr/bin/swiftc", ["-Osize", "-target", target, "-file-prefix-map", folder.path + "=.", source.path, "-o",
                                contents.appendingPathComponent("MacOS/browser-router").path])
    try run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
    try run("/usr/bin/codesign", ["--verify", "--strict", app.path])
    if fm.fileExists(atPath: destination.path) {
        try fm.moveItem(at: destination, to: backup)
    }
    try fm.moveItem(at: app, to: destination)
}

func normalized(_ host: String) -> String {
    String(host.lowercased().dropLast(host.hasSuffix(".") ? 1 : 0))
}

struct Destination {
    let id: String
    let profile: String
    init(_ value: Any?) throws {
        guard let fields = value as? [String:String], Set(fields.keys).isSubset(of: ["bundleId","profile"]),
              let bundle = fields["bundleId"], bundle.range(of: #"\A[a-zA-Z0-9.-]+\z"#, options: .regularExpression) != nil,
              bundle.lowercased() != identifier else { throw Failure("Invalid browser setting") }
        id = bundle
        profile = fields["profile"] ?? ""
        guard ![".",".."].contains(profile), !profile.contains("/"), !profile.contains("\0"),
              profile == profile.trimmingCharacters(in: .whitespacesAndNewlines) else { throw Failure("Invalid profile") }
    }

    func arguments(_ url: String, _ background: Bool) -> [String] {
        var args = ["-b", id]
        if background || !profile.isEmpty { args.append("-g") }
        if !profile.isEmpty {
            args += ["-n", "--args", "--profile-directory=" + profile]
            if background { args.append("--open-in-background") }
        }
        return args + [url]
    }
}

let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
let configFile = ProcessInfo.processInfo.environment["BROWSER_ROUTER_CONFIG"]
    .map { URL(fileURLWithPath: $0) }
    ?? support.appendingPathComponent("Browser Router/browser-router.json")

func currentHandler(_ scheme:String) -> String? {
    guard let url = URL(string: scheme + "://example.org"),
          let app = NSWorkspace.shared.urlForApplication(toOpen:url) else { return nil }
    return Bundle(url:app)?.bundleIdentifier
}

func listProfiles() {
    for (id, relative) in [("com.apple.Safari",""), ("org.mozilla.firefox",""),
                           ("com.google.Chrome","Google/Chrome"), ("com.brave.Browser","BraveSoftware/Brave-Browser"),
                           ("com.microsoft.edgemac","Microsoft Edge"), ("org.chromium.Chromium","Chromium"),
                           ("com.vivaldi.Vivaldi","Vivaldi")] {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil else { continue }
        print(id)
        guard !relative.isEmpty, let data = try? Data(contentsOf: support.appendingPathComponent(relative + "/Local State")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              let profile = json["profile"] as? [String:Any],
              let cache = profile["info_cache"] as? [String:[String:Any]] else { continue }
        for key in cache.keys.sorted() {
            print("  \(key)  \(cache[key]?["name"] as? String ?? "")")
        }
    }
}

struct Settings {
    let fallback: Destination
    let expand: Bool
    var hosts = [String:Destination]()
    init() throws {
        let data = try Data(contentsOf: configFile)
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String:Any],
              Set(json.keys).isSubset(of: ["default","hosts","expandShortUrls"]),
              let entries = (json["hosts"] ?? [:]) as? [String:Any] else { throw Failure("Invalid settings") }
        if let flag = json["expandShortUrls"], CFGetTypeID(flag as CFTypeRef) != CFBooleanGetTypeID() {
            throw Failure("expandShortUrls must be a boolean")
        }
        expand = json["expandShortUrls"] as? Bool ?? false
        fallback = try Destination(json["default"])
        for (host, value) in entries {
            let key = normalized(host)
            let name = key.hasPrefix("*.") ? String(key.dropFirst(2)) : key
            guard !name.isEmpty, !name.contains(where: { $0.isWhitespace || $0.isNewline }), name.count <= 253, name.split(separator: ".", omittingEmptySubsequences:false)
                    .allSatisfy({ $0.range(of: #"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"#, options:.regularExpression) != nil }),
                  hosts[key] == nil else { throw Failure("Invalid or duplicate hostname: \(host)") }
            hosts[key] = try Destination(value)
        }
    }

    func destination(_ host: String) -> Destination {
        let key = normalized(host)
        if let match = hosts[key] { return match }
        var remaining = key[...]
        while let dot = remaining.firstIndex(of: ".") {
            remaining = remaining[remaining.index(after:dot)...]
            if let match = hosts["*." + remaining] { return match }
        }
        return fallback
    }

    func validate() throws {
        for id in Set(hosts.values.map(\.id) + [fallback.id]) {
            if NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) == nil {
                throw Failure("Browser not found: \(id)")
            }
        }
    }
}

let shorteners = """
aka.ms bit.ly buff.ly d.to dub.sh goo.gl is.gd msteams.link ow.ly safelinks.protection.outlook.com
shorturl.at spoti.fi t.co tiny.cc tinyurl.com urlshortener.teams.microsoft.com wu8.in
""".split(whereSeparator: { $0.isWhitespace }).map(String.init)

func web(_ url: URL) -> Bool {
    ["http","https"].contains(url.scheme?.lowercased() ?? "") && !(url.host ?? "").isEmpty
}

final class Expansion: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private var redirects = 0
    private var result: URL?
    private let done = DispatchSemaphore(value: 0)
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        redirects += 1
        completionHandler(redirects <= 3 && request.url.map(web) == true ? request : nil)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) { result = http.url }
        completionHandler(.cancel)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) { done.signal() }
    func resolve(_ url: URL, method: String) -> URL? {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.httpMethod = method
        session.dataTask(with: request).resume()
        return done.wait(timeout: .now() + .milliseconds(500)) == .success ? result : nil
    }
}

func route(_ raw: String, background: Bool = false) throws -> [String] {
    let settings = try Settings()
    guard let url = URL(string: raw) else { throw Failure("Invalid URL") }
    if url.isFileURL && (url.host ?? "").isEmpty && !url.path.isEmpty {
        return settings.fallback.arguments(raw, background)
    }
    guard web(url), let host = url.host else { throw Failure("Expected HTTP or HTTPS") }
    let key = normalized(host)
    if settings.expand && shorteners.contains(where: { key == $0 || key.hasSuffix("." + $0) }) {
        guard let expanded = Expansion().resolve(url, method: "HEAD") ?? Expansion().resolve(url, method: "GET"),
              let finalHost = expanded.host else {
            fputs("Browser Router: could not expand short URL\n", stderr)
            return settings.fallback.arguments(raw, background)
        }
        return settings.destination(finalHost)
            .arguments(expanded.absoluteString, background)
    }
    return settings.destination(key).arguments(raw, background)
}

class Router: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(receive(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }
    @objc func receive(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        if let raw = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue {
            open(raw, background: NSEvent.modifierFlags.contains(.command))
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.isFileURL { open(url.absoluteString, background: false) }
    }
    func open(_ raw: String, background: Bool) {
        do { try run("/usr/bin/open", route(raw, background: background)) }
        catch {
            NSApp.setActivationPolicy(.accessory)
            let alert = NSAlert()
            alert.messageText = "Could not open the link"
            alert.informativeText = "\(error)\nCheck your browser and \(configFile.path)."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    if args == ["-build"] {
        try build()
    } else if args == ["--profiles"] {
        listProfiles()
    } else if args == ["--config"] {
        print(configFile.path)
    } else if args == ["--validate"] {
        try Settings().validate()
        print("Valid settings. All configured browsers found.")
    } else if args == ["--restore-default"] {
        let previous = UserDefaults.standard.dictionary(forKey: "previousHandlers") as? [String:String] ?? [:]
        for scheme in ["http","https"] {
            guard currentHandler(scheme) == identifier else { continue }
            guard let id = previous[scheme], id != identifier,
                  NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) != nil,
                  LSSetDefaultHandlerForURLScheme(scheme as CFString, id as CFString) == noErr,
                  currentHandler(scheme) == id else {
                throw Failure("Choose a default browser in System Settings before removal.")
            }
        }
    } else if args == ["-set-default"] {
        try Settings().validate()
        let workspace = NSWorkspace.shared
        var previous = UserDefaults.standard.dictionary(forKey:"previousHandlers") as? [String:String] ?? [:]
        for scheme in ["http","https"] {
            if let id = currentHandler(scheme),
               id != identifier { previous[scheme] = id }
        }
        UserDefaults.standard.set(previous, forKey:"previousHandlers")
        let schemes = ["http", "https"]
        var status = LSRegisterURL(Bundle.main.bundleURL as CFURL, true)
        for scheme in schemes where status == noErr {
            status = LSSetDefaultHandlerForURLScheme(scheme as CFString, identifier as CFString)
        }
        if status != noErr { throw Failure("Registration failed: \(status)") }
        for scheme in schemes {
            let probe = URL(string: "\(scheme)://example.org")!
            guard workspace.urlForApplication(toOpen: probe)?.resolvingSymlinksInPath().path ==
                    Bundle.main.bundleURL.resolvingSymlinksInPath().path else {
                throw Failure("\(scheme) registration failed. Check the default browser in System Settings.")
            }
        }
    } else if args.count == 2 && args[0] == "-check-url" {
        print("/usr/bin/open", try route(args[1]).map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " "))
    } else if args == ["--help"] {
        print("browser-router --profiles | --config | --validate | -check-url URL | -set-default | --restore-default")
    } else if args.isEmpty {
        let router = Router()
        let app = NSApplication.shared
        app.delegate = router
        withExtendedLifetime(router) { app.run() }
    } else { throw Failure("Unknown option. Try --help") }
} catch {
    fputs("Browser Router: \(error)\n", stderr)
    exit(1)
}
