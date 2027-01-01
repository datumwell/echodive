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
            .filter { $0.contains { $0.isLetter || $0.isNumber } }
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

@MainActor func observeSkydive(duration: Double, debug: Bool, language: Language = .automatic, status: (String) -> Void,
                    onReply: (String) throws -> Bool) async throws {
    guard CGPreflightScreenCaptureAccess() else { throw Failure("Screen Recording permission required") }
    let axEnabled = AXIsProcessTrusted()
    if !axEnabled { status("AX unavailable. OCR only.") }
    let start = Date()
    func stamp() -> String { String(format: "%.2fs", Date().timeIntervalSince(start)) }
    var changes = Changes()
    var previous: [String]?
    var previousStatus: Bool?
    var captured = false
    var stream: SCStream?
    var currentID: CGWindowID?
    var refresh = Date.distantPast
    var frames = Frames()
    var attempts = 0
    var generation = -1
    var cached = [String]()
    var ax: AXUIElement?
    defer {
        if let stream { Task { try? await stream.stopCapture() } }
    }
    while Date().timeIntervalSince(start) < duration {
        try Task.checkCancellation()
        if stream == nil || Date().timeIntervalSince(refresh) >= 1 {
            refresh = Date()
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            let candidates = content.windows.filter { window in
                window.owningApplication?.bundleIdentifier == "com.openai.sky.dive" &&
                (window.title ?? "").isEmpty &&
                content.displays.contains { display in
                    abs(window.frame.width - display.frame.width) < 3 &&
                    abs(window.frame.height - display.frame.height) < 3
                }
            }
            let launcher = content.windows.first {
                $0.owningApplication?.bundleIdentifier == "com.openai.sky.dive" && $0.title == "Skydive Launcher"
            }
            let active = candidates.filter { w in
                guard let r = launcher?.frame else { return candidates.count == 1 }
                return w.frame.contains(CGPoint(x: r.midX, y: r.midY))
            }
            guard active.count == 1, let w = active.first, let owner = w.owningApplication else {
                if let old = stream {
                    try? await old.stopCapture()
                    stream = nil
                    status("Waiting for Skydive")
                }
                try await Task.sleep(for: .milliseconds(500))
                continue
            }
            if stream != nil && currentID == w.windowID { continue }
            if let old = stream { try? await old.stopCapture() }
            stream = nil
            if currentID != w.windowID {
                // An existing overlay on another screen may contain unrelated old replies.
                changes = Changes()
                previous = nil
                currentID = w.windowID
            }
            generation = -1
            frames = Frames()
            let cfg = SCStreamConfiguration()
            cfg.width = Int(w.frame.width)
            cfg.height = Int(w.frame.height)
            cfg.showsCursor = false
            cfg.ignoreShadowsSingleWindow = true
            cfg.minimumFrameInterval = CMTime(value: 1, timescale: 5)
            let source = SCStream(filter: SCContentFilter(desktopIndependentWindow: w),
                                  configuration: cfg, delegate: frames)
            try source.addStreamOutput(frames, type: .screen, sampleHandlerQueue: DispatchQueue(label: "skydive.frames"))
            do {
                try await source.startCapture()
            } catch {
                attempts += 1
                if attempts >= 4 { throw error }
                status("Reconnecting")
                frames = Frames()
                try await Task.sleep(for: .milliseconds(600))
                continue
            }
            stream = source
            ax = axEnabled ? AXUIElementCreateApplication(owner.processID) : nil
            status("\(stamp()) overlay \(w.windowID) \(cfg.width)x\(cfg.height)")
        }
        if let ax {
            let busy = (attribute(ax, "AXWindows") as? [AXUIElement] ?? []).contains { working($0) }
            if busy != previousStatus { status("\(stamp()) AX Working=\(busy)"); previousStatus = busy }
        }
        let image: CGImage?
        let version: Int
        do {
            (image, version) = try frames.latest()
        } catch {
            attempts += 1
            if attempts >= 4 { throw error }
            status("Reconnecting")
            stream = nil
            frames = Frames()
            generation = -1
            try await Task.sleep(for: .milliseconds(500))
            continue
        }
        guard let image else {
            try await Task.sleep(for: .milliseconds(100))
            continue
        }
        if version != generation {
            attempts = 0
            cached = try readText(image, language: language)
            generation = version
        }
        let lines = cached
        captured = true
        if previous == nil { status("\(stamp()) baseline \(lines.count) lines") }
        if debug, previous != lines { status("\(stamp()) OCR \(lines)") }
        previous = lines
        let added = changes.accept(lines)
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
