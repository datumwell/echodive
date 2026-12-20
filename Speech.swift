import AVFoundation
import NaturalLanguage

enum Timbre: String, CaseIterable {
    case female, male
    var label: String { self == .female ? "Female" : "Male" }
}

enum Language: String, CaseIterable {
    case automatic = "auto", chinese = "zh-CN", english = "en-US", japanese = "ja-JP"
    case korean = "ko-KR", french = "fr-FR", german = "de-DE", spanish = "es-ES"

    var label: String {
        switch self {
        case .automatic: return "Auto"
        case .chinese: return "普通话"
        case .english: return "English"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .french: return "Français"
        case .german: return "Deutsch"
        case .spanish: return "Español"
        }
    }

    var sample: String {
        switch self {
        case .automatic, .chinese: return "你好，我可以为你朗读新的回复。"
        case .english: return "Hello, I can read new replies aloud."
        case .japanese: return "こんにちは。新しい返信を読み上げます。"
        case .korean: return "안녕하세요. 새 답변을 읽어 드릴게요."
        case .french: return "Bonjour, je peux lire les nouvelles réponses."
        case .german: return "Hallo, ich kann neue Antworten vorlesen."
        case .spanish: return "Hola, puedo leer las nuevas respuestas."
        }
    }

    var recognition: [String] {
        switch self {
        case .automatic: return ["zh-Hans", "en-US", "ja-JP", "ko-KR", "fr-FR", "de-DE", "es-ES"]
        case .chinese: return ["zh-Hans", "en-US"]
        case .english: return ["zh-Hans", "en-US"]
        default: return [rawValue, "en-US"]
        }
    }

    func resolved(for text: String) -> Language {
        if self == .english, text.range(of: "[一-鿿]", options: .regularExpression) != nil { return .chinese }
        guard self == .automatic else { return self }
        if text.range(of: "[ぁ-ヿ]", options: .regularExpression) != nil { return .japanese }
        if text.range(of: "[가-힣]", options: .regularExpression) != nil { return .korean }
        if text.range(of: "[一-鿿]", options: .regularExpression) != nil { return .chinese }
        switch NLLanguageRecognizer.dominantLanguage(for: text) {
        case .spanish: return .spanish
        case .german: return .german
        case .french: return .french
        default: return .english
        }
    }

    func options(for text: String, timbre: Timbre) -> [AVSpeechSynthesisVoice] {
        let locale = resolved(for: text).rawValue
        let available = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == locale }
        let gender: AVSpeechSynthesisVoiceGender = timbre == .male ? .male : .female
        // Some built-in Eloquence voices have unspecified gender metadata.
        let backup = timbre == .male ? ["Eddy", "Reed", "Rocko", "Grandpa"] : ["Flo", "Shelley", "Grandma"]
        return available.filter {
            $0.gender == gender || ($0.gender == .unspecified && backup.contains($0.name))
        }.sorted { a, b in
            func rank(_ v: AVSpeechSynthesisVoice) -> Int {
                if v.name == "Fred" { return -10 }
                if let i = backup.firstIndex(of: v.name) { return -1 - i }
                return v.quality.rawValue
            }
            return rank(a) == rank(b) ? a.name < b.name : rank(a) > rank(b)
        }
    }

    func voice(for text: String, timbre: Timbre, preferred: String? = nil) -> AVSpeechSynthesisVoice? {
        let voices = options(for: text, timbre: timbre)
        return voices.first { $0.identifier == preferred } ?? voices.first
    }
}
