import AppKit
import ScreenCaptureKit
import Vision

func log(_ text: String) {
    print(text)
    fflush(stdout)
}

func readText(_ image: CGImage, language: Language = .automatic) throws -> [String] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = language.recognition
    request.automaticallyDetectsLanguage = language == .automatic
    request.minimumTextHeight = 0.005
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
}

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}

// Exclude editable instructions and match only a status label.
func working(_ node: AXUIElement, depth: Int = 0) -> Bool {
    guard depth < 16 else { return false }
    let role = attribute(node, "AXRole") as? String
    if role == "AXTextArea" || role == "AXTextField" { return false }
    if ["AXDescription", "AXValue", "AXTitle"].contains(where: {
        attribute(node, $0) as? String == "Working"
    }) { return true }
    return (attribute(node, "AXChildren") as? [AXUIElement] ?? []).contains {
        working($0, depth: depth + 1)
    }
}

// A repeated OCR result or an unchanged frame after a polling interval counts as stable.
func key(_ s: String) -> String {
    s.lowercased().filter { !$0.isWhitespace }
        .trimmingCharacters(in: CharacterSet(charactersIn: "。.!！?？,，;；:：…"))
}

// Ignore existing bubbles and require two equal observations.
struct Changes {
    private var previous: [String]?
    private var announced = Set<String>()

    mutating func accept(_ lines: [String]) -> [String] {
        let edgeNoise = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "•·●◦▪︎"))
        let lines = lines.map { $0.trimmingCharacters(in: edgeNoise) }
            .filter { $0.contains { $0.isNumber } || $0.contains { $0.isLetter } && ($0.count > 1 || !$0.allSatisfy { $0.isASCII }) }
        let keys = lines.map(key)
        defer { previous = keys }
        if previous == nil {
            announced.formUnion(keys)
            return []
        }
        guard previous == keys else { return [] }
        return lines.filter { !key($0).isEmpty && announced.insert(key($0)).inserted }
    }
}

func voice(_ text: String, play: Bool, path: String?, language: Language, timbre: Timbre) throws {
    guard play || path != nil else { return }
    let say = Process()
    say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    guard let selected = language.voice(for: text, timbre: timbre) else { throw Failure("Voice unavailable") }
    say.arguments = ["-v", selected.identifier] + (path.map { ["-o", $0] } ?? [])
    // OCR output stays data, even if a line resembles command-line options.
    let pipe = Pipe()
    say.standardInput = pipe
    try say.run()
    pipe.fileHandleForWriting.write(Data((text + "\n").utf8))
    pipe.fileHandleForWriting.closeFile()
    say.waitUntilExit()
    if say.terminationStatus != 0 { throw Failure("say failed") }
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

final class Frames: NSObject, SCStreamOutput, SCStreamDelegate {
    private let context = CIContext()
    private let lock = NSLock()
    private var image: CGImage?
    private var version = 0
    private var failure: Error?

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.withLock { failure = error }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard type == .screen, let buffer = sample.imageBuffer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int,
              status == SCFrameStatus.complete.rawValue else { return }
        let input = CIImage(cvPixelBuffer: buffer)
        guard let frame = context.createCGImage(input, from: input.extent) else { return }
        lock.withLock { image = frame; version += 1 }
    }

    func latest() throws -> (CGImage?, Int) {
        try lock.withLock {
            if let failure { throw failure }
            return (image, version)
        }
    }
}

#if !MENU
@main struct Voice {
    static func main() async {
        do { try await run() }
        catch { log("Error: \(error)"); exit(1) }
    }

    @MainActor static func run() async throws {
        _ = NSApplication.shared
        let args = Array(CommandLine.arguments.dropFirst())
        func option(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i+1 < args.count else { return nil }
            return args[i+1]
        }
        guard let language = Language(rawValue: option("--language") ?? "en-US"),
              let timbre = Timbre(rawValue: option("--voice") ?? "female") else {
            throw Failure("Unsupported --language or --voice")
        }
        let folder = option("--audio-dir")
        let speak = args.contains("--speak")
        let output = option("--audio")
        guard [speak, output != nil, folder != nil].filter({$0}).count <= 1 else {
            throw Failure("Choose --speak, --audio or --audio-dir")
        }
        if args.contains("--self-test") {
            var history = Changes()
            let old = ["478", "57 × 13 = 741"]
            let reply = "法国的首都是巴黎。"
            let stable = old + [reply]
            let steps: [([String], [String])] = [
                (old, []), (old + ["•"], []), (old + ["•"], []), (old, []), (["478", "57×13=741"], []),
                (old + ["法国的首都是巴"], []), (stable, []), (stable, [reply]),
                (stable, []), ([], []), (stable, []), (stable, []),
                (["下一条"], []), (["下一条"], ["下一条"]),
                (["地球的天然卫星叫月球。"], []),
                (["地球的天然卫星叫月球。•"], ["地球的天然卫星叫月球。"]),
                (["地球的天然卫星叫月球。"], []), (["• 地球的天然卫星叫月球。"], []),
                ([], []), (["西班牙的首"], []), (["西班牙的首都是马德里。"], []),
                (["西班牙的首都是马德里。"], ["西班牙的首都是马德里。"]),
                ([], []), (["加拿大的首都是渥太华•"], []),
                (["加拿大的首都是渥太华•"], ["加拿大的首都是渥太华"]),
                (["加拿大的首都是渥太华。"], []), (["加拿大的首都是渥太华。"], []),
                (["3.14"], []), (["3.14"], ["3.14"]), (["314"], []), (["314"], ["314"])
            ]
            for (i, step) in steps.enumerated() {
                if history.accept(step.0) != step.1 { throw Failure("Test failed at step \(i)") }
            }
            var screens = DisplayChanges()
            let mirror: [CGWindowID: [String]] = [1: ["old"], 2: ["T"]]
            let updated: [CGWindowID: [String]] = [1: ["old", "新的回答"], 2: ["T"]]
            guard screens.accept([1: ["old"]], waiting: true).isEmpty,
                  screens.accept(mirror, waiting: false).isEmpty,
                  screens.accept(updated, waiting: false).isEmpty,
                  screens.accept(updated, waiting: false) == ["新的回答"],
                  screens.accept([2: ["新的回答"]], waiting: false).isEmpty,
                  screens.accept([2: ["新的回答"]], waiting: false).isEmpty,
                  Language.english.resolved(for: "新的回答") == .chinese else { throw Failure("Multi-display regression") }
            log("Multi-display and Mandarin fallback checks passed")
            for language in Language.allCases where language != .automatic {
                guard Language.automatic.resolved(for: language.sample) == language else { throw Failure("Detection: \(language)") }
                let pair = Timbre.allCases.compactMap { language.voice(for: language.sample, timbre: $0) }
                guard pair.count == 2 else { log("Some system voices are unavailable for \(language.rawValue)"); continue }
                guard pair[0].identifier != pair[1].identifier else { throw Failure("Voices: \(language)") }
                log("\(language.rawValue) \(pair[0].name) / \(pair[1].name)")
            }
            log("Passed \(steps.count) change detection checks")
            return
        }
        if let output, FileManager.default.fileExists(atPath: output) { throw Failure("Output exists") }
        if let file = option("--image") {
            let data = try Data(contentsOf: URL(fileURLWithPath: file))
            guard let img = NSBitmapImageRep(data: data)?.cgImage else { throw Failure("Invalid image") }
            let lines = try readText(img, language: language)
            log("OCR \(lines)")
            if let number = option("--line"), let i = Int(number), i > 0, lines.indices.contains(i-1) {
                try voice(lines[i-1], play: speak, path: output, language: language, timbre: timbre)
            } else if output != nil || speak { throw Failure("Choose --line starting from 1") }
            return
        }
        let duration = Double(option("--seconds") ?? "60") ?? 60
        var count = 0
        try await observeSkydive(duration: duration, debug: args.contains("--debug"), language: language, status: log) { message in
            count += 1
            let path = folder.map { "\($0)/reply-\(count).aiff" } ?? output
            if let path, FileManager.default.fileExists(atPath: path) { throw Failure("Output exists") }
            try voice(message, play: speak, path: path, language: language, timbre: timbre)
            if let path { log("Saved \(path)") }
            return output == nil
        }
        if count == 0 && (output != nil || folder != nil) { throw Failure("No new stable text captured") }
    }
}
#endif

@MainActor final class Overlay {
    let frames = Frames()
    let stream: SCStream
    var generation = -1
    var lines: [String] = []

    init(_ window: SCWindow) throws {
        let cfg = SCStreamConfiguration()
        cfg.width = Int(window.frame.width)
        cfg.height = Int(window.frame.height)
        cfg.showsCursor = false
        cfg.ignoreShadowsSingleWindow = true
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 5)
        stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window),
                          configuration: cfg, delegate: frames)
        try stream.addStreamOutput(frames, type: .screen, sampleHandlerQueue: DispatchQueue(label: "skydive.frames"))
    }

    func current(_ language: Language) throws -> [String]? {
        let (image, version) = try frames.latest()
        guard let image else { return nil }
        if generation != version {
            lines = try readText(image, language: language)
            generation = version
        }
        return lines
    }
}

// Keep one baseline across all screens. A new overlay can appear after the user
// submits a prompt, so its first frame after startup may already be the answer.
struct DisplayChanges {
    private var changes = Changes()
    private var ready = false

    mutating func accept(_ lines: [CGWindowID: [String]], waiting: Bool) -> [String] {
        guard !lines.isEmpty, ready || !waiting else { return [] }
        ready = true
        return changes.accept(lines.keys.sorted().flatMap { lines[$0] ?? [] })
    }
}

@MainActor func observeSkydive(duration: Double, debug: Bool, language: Language = .automatic,
                              status: (String) -> Void, onReply: (String) throws -> Bool) async throws {
    guard CGPreflightScreenCaptureAccess() else { throw Failure("Screen Recording permission required") }
    let axEnabled = AXIsProcessTrusted()
    let start = Date()
    func stamp() -> String { String(format: "%.2fs", Date().timeIntervalSince(start)) }
    var changes = DisplayChanges()
    var previousStatus: Bool?
    var overlays: [CGWindowID: Overlay] = [:]
    var previous: [CGWindowID: [String]] = [:]
    var refresh = Date.distantPast
    var ax: AXUIElement?
    var activeCount = 0
    var captured = false
    var failures: [CGWindowID: Int] = [:]
    defer {
        for overlay in overlays.values { Task { try? await overlay.stream.stopCapture() } }
    }

    while Date().timeIntervalSince(start) < duration {
        try Task.checkCancellation()
        if Date().timeIntervalSince(refresh) >= 1 {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            refresh = Date()
            let windows = content.windows.filter { window in
                window.owningApplication?.bundleIdentifier == "com.openai.sky.dive" &&
                (window.title ?? "").isEmpty &&
                content.displays.contains { display in
                    abs(window.frame.width - display.frame.width) < 3 &&
                    abs(window.frame.height - display.frame.height) < 3
                }
            }
            let ids = Set(windows.map(\.windowID))
            for id in Set(overlays.keys).subtracting(ids) {
                if let old = overlays.removeValue(forKey: id) { try? await old.stream.stopCapture() }
                previous[id] = nil
                failures[id] = nil
            }
            if windows.isEmpty {
                if activeCount > 0 { status("Waiting for Skydive") }
                activeCount = 0
                ax = nil
            }
            for window in windows where overlays[window.windowID] == nil {
                let id = window.windowID
                do {
                    let overlay = try Overlay(window)
                    try await overlay.stream.startCapture()
                    overlays[id] = overlay
                    if axEnabled, let app = window.owningApplication {
                        ax = AXUIElementCreateApplication(app.processID)
                    }
                    if debug { status("\(stamp()) overlay \(id)") }
                } catch {
                    failures[id, default: 0] += 1
                    if failures[id, default: 0] >= 4 { throw error }
                    status("Reconnecting")
                }
            }
        }
        if let ax {
            let busy = (attribute(ax, "AXWindows") as? [AXUIElement] ?? []).contains { working($0) }
            if busy != previousStatus { status("\(stamp()) AX Working=\(busy)"); previousStatus = busy }
        }
        var lines: [CGWindowID: [String]] = [:]
        for (id, overlay) in overlays {
            do {
                if let current = try overlay.current(language) {
                    failures[id] = nil
                    if debug && previous[id] != current { status("\(stamp()) OCR \(id) \(current)") }
                    lines[id] = current
                }
            } catch {
                failures[id, default: 0] += 1
                if failures[id, default: 0] >= 4 { throw error }
                overlays[id] = nil
                try? await overlay.stream.stopCapture()
                activeCount = 0
                status("Reconnecting")
            }
        }
        if !lines.isEmpty && activeCount != lines.count {
            activeCount = lines.count
            captured = true
            status("Listening · \(activeCount) overlay\(activeCount == 1 ? "" : "s")")
        }
        previous = lines
        let added = changes.accept(lines, waiting: lines.count < overlays.count && Date().timeIntervalSince(start) < 2)
        if !added.isEmpty {
            let message = added.joined(separator: " ")
            try Task.checkCancellation()
            #if !MENU
            status("\(stamp()) new: \(message)")
            #endif
            if try !onReply(message) { return }
        }
        try await Task.sleep(for: .milliseconds(350))
    }
    if !captured { throw Failure("No visible Skydive overlay") }
}
