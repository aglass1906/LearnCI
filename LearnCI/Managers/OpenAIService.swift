import Foundation

struct WordTranslationResult: Equatable {
    let translation: String
    let partOfSpeech: String
    let lemma: String?
    let level: String?
    let verbTense: String?
    let grammarNotes: String?
    let usageNote: String?
    let exampleTarget: String?
    let exampleEnglish: String?
}

extension WordTranslationResult {
    func replacingTranslation(with translation: String) -> WordTranslationResult {
        WordTranslationResult(
            translation: translation,
            partOfSpeech: partOfSpeech,
            lemma: lemma,
            level: level,
            verbTense: verbTense,
            grammarNotes: grammarNotes,
            usageNote: usageNote,
            exampleTarget: exampleTarget,
            exampleEnglish: exampleEnglish
        )
    }

    static func translationOnly(_ translation: String) -> WordTranslationResult {
        WordTranslationResult(
            translation: translation,
            partOfSpeech: "",
            lemma: nil,
            level: nil,
            verbTense: nil,
            grammarNotes: nil,
            usageNote: nil,
            exampleTarget: nil,
            exampleEnglish: nil
        )
    }
}

enum OpenAIServiceError: Error, LocalizedError {
    case invalidURL
    case noAPIKey
    case invalidResponse
    case apiError(String)
    case decodingError

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "The OpenAI request URL was invalid."
        case .noAPIKey:
            return "No OpenAI API key is saved. Add one in Profile → AI Settings."
        case .invalidResponse:
            return "OpenAI returned an unexpected response."
        case .apiError(let message):
            return message
        case .decodingError:
            return "Could not read the OpenAI response."
        }
    }
}

enum OpenAIAPIKeyStorage {
    private static let userDefaultsKey = "OpenAI_API_Key"

    static var apiKey: String? {
        UserDefaults.standard.string(forKey: userDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var isConfigured: Bool {
        guard let apiKey else { return false }
        return !apiKey.isEmpty
    }

    static func save(_ apiKey: String) {
        UserDefaults.standard.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), forKey: userDefaultsKey)
    }

    static func remove() {
        UserDefaults.standard.removeObject(forKey: userDefaultsKey)
    }
}

actor OpenAIService {
    private let baseURL = "https://api.openai.com/v1"
    
    // In a real app, we might store this in Keychain. 
    // For this implementation, we'll read from UserDefaults via a helper or pass it in.
    private var apiKey: String? {
        OpenAIAPIKeyStorage.apiKey
    }
    
    func translateCaptionCueBatch(
        cues: [YouTubeCaptionCue],
        sourceLanguage: String,
        targetLanguage: String = "English"
    ) async throws -> [YouTubeTranslatedCue] {
        guard let apiKey = apiKey, !apiKey.isEmpty else {
            throw OpenAIServiceError.noAPIKey
        }
        guard !cues.isEmpty else { return [] }

        let url = URL(string: "\(baseURL)/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")

        let cuePayload = cues.map { ["cueIndex": $0.index, "text": $0.normalizedText] }
        let cueJSONData = try JSONSerialization.data(withJSONObject: cuePayload, options: [.sortedKeys])
        let cueJSONString = String(data: cueJSONData, encoding: .utf8) ?? "[]"

        let prompt = """
        Translate each caption cue from \(sourceLanguage) to \(targetLanguage).
        Return strict JSON with the shape {"translations":[{"cueIndex":0,"text":"..."}]}.
        Preserve meaning naturally, keep each translation concise, and do not omit any cue.

        Cues:
        \(cueJSONString)
        """

        let body: [String: Any] = [
            "model": "gpt-4o-mini",
            "messages": [
                ["role": "system", "content": "You are a subtitle translator. Respond strictly in JSON."],
                ["role": "user", "content": prompt]
            ],
            "response_format": ["type": "json_object"]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            var errorMessage = "Status code: \((response as? HTTPURLResponse)?.statusCode ?? 0)"
            if let errorJson = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errorObj = errorJson["error"] as? [String: Any],
               let msg = errorObj["message"] as? String {
                errorMessage = msg
            }
            throw OpenAIServiceError.apiError(errorMessage)
        }

        struct ChatCompletionResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String
                }
                let message: Message
            }
            let choices: [Choice]
        }

        struct TranslationWrapper: Decodable {
            struct Item: Decodable {
                let cueIndex: Int
                let text: String
            }
            let translations: [Item]
        }

        let result = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        guard let contentString = result.choices.first?.message.content,
              let contentData = contentString.data(using: .utf8) else {
            throw OpenAIServiceError.decodingError
        }

        let wrapper = try JSONDecoder().decode(TranslationWrapper.self, from: contentData)
        let cueIDs = Dictionary(uniqueKeysWithValues: cues.map { ($0.index, $0.id) })

        return wrapper.translations.map { item in
            YouTubeTranslatedCue(
                cueID: cueIDs[item.cueIndex],
                cueIndex: item.cueIndex,
                text: item.text
            )
        }
    }

    func translateStudyBlockBatch(
        blocks: [StudyBlock],
        sourceLanguage: String,
        targetLanguage: String = "English"
    ) async throws -> [Int: String] {
        guard let apiKey = apiKey, !apiKey.isEmpty else {
            throw OpenAIServiceError.noAPIKey
        }
        guard !blocks.isEmpty else { return [:] }

        let url = URL(string: "\(baseURL)/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")

        let blockPayload = blocks.map { ["blockIndex": $0.index, "text": $0.targetText] }
        let blockJSONData = try JSONSerialization.data(withJSONObject: blockPayload, options: [.sortedKeys])
        let blockJSONString = String(data: blockJSONData, encoding: .utf8) ?? "[]"

        let prompt = """
        Translate each study block from \(sourceLanguage) to \(targetLanguage).
        Return strict JSON with the shape {"translations":[{"blockIndex":0,"text":"..."}]}.
        Preserve meaning naturally, keep each translation concise, and do not omit any block.

        Blocks:
        \(blockJSONString)
        """

        let body: [String: Any] = [
            "model": "gpt-4o-mini",
            "messages": [
                ["role": "system", "content": "You are a subtitle translator. Respond strictly in JSON."],
                ["role": "user", "content": prompt]
            ],
            "response_format": ["type": "json_object"]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            var errorMessage = "Status code: \((response as? HTTPURLResponse)?.statusCode ?? 0)"
            if let errorJson = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errorObj = errorJson["error"] as? [String: Any],
               let msg = errorObj["message"] as? String {
                errorMessage = msg
            }
            throw OpenAIServiceError.apiError(errorMessage)
        }

        struct ChatCompletionResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String
                }
                let message: Message
            }
            let choices: [Choice]
        }

        struct TranslationWrapper: Decodable {
            struct Item: Decodable {
                let blockIndex: Int
                let text: String
            }
            let translations: [Item]
        }

        let result = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        guard let contentString = result.choices.first?.message.content,
              let contentData = contentString.data(using: .utf8) else {
            throw OpenAIServiceError.decodingError
        }

        let wrapper = try JSONDecoder().decode(TranslationWrapper.self, from: contentData)
        return Dictionary(uniqueKeysWithValues: wrapper.translations.map { ($0.blockIndex, $0.text) })
    }
    
    func generateWordTimings(for audioURL: URL, languageCode: String? = nil) async throws -> [WordTiming] {
        guard let apiKey = apiKey, !apiKey.isEmpty else {
            throw OpenAIServiceError.noAPIKey
        }
        
        let url = URL(string: "\(baseURL)/audio/transcriptions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        
        let boundary = UUID().uuidString
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        
        var body = Data()
        
        // Model
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"model\"\r\n\r\n".data(using: .utf8)!)
        body.append("whisper-1\r\n".data(using: .utf8)!)
        
        // Response format
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"response_format\"\r\n\r\n".data(using: .utf8)!)
        body.append("verbose_json\r\n".data(using: .utf8)!)
        
        // Timestamp granularities
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"timestamp_granularities[]\"\r\n\r\n".data(using: .utf8)!)
        body.append("word\r\n".data(using: .utf8)!)

        if let languageCode, !languageCode.isEmpty {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"language\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(languageCode)\r\n".data(using: .utf8)!)
        }
        
        // File
        let audioData = try Data(contentsOf: audioURL)
        let fileMeta = Self.multipartFileMetadata(for: audioURL)
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileMeta.filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(fileMeta.mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n".data(using: .utf8)!)
        
        // End boundary
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        
        request.httpBody = body
        
        print("--- GENERATING TIMINGS VIA WHISPER ---")
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            var errorMessage = "Status code: \((response as? HTTPURLResponse)?.statusCode ?? 0)"
            if let errorJson = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errorObj = errorJson["error"] as? [String: Any],
               let msg = errorObj["message"] as? String {
                errorMessage = msg
            } else if let responseString = String(data: data, encoding: .utf8), !responseString.isEmpty {
                errorMessage = responseString
            }
            throw OpenAIServiceError.apiError(errorMessage)
        }
        
        // Decode Whisper output
        struct WhisperResponse: Decodable {
            struct Word: Decodable {
                let word: String
                let start: Double
                let end: Double
            }
            let words: [Word]?
        }
        
        let result: WhisperResponse
        do {
            result = try JSONDecoder().decode(WhisperResponse.self, from: data)
        } catch {
            throw OpenAIServiceError.decodingError
        }

        guard let whisperWords = result.words, !whisperWords.isEmpty else {
            throw OpenAIServiceError.apiError("Whisper did not return any timed words for this audio.")
        }
        
        return whisperWords.map { WordTiming(word: $0.word, start: $0.start, end: $0.end) }
    }

    private static func multipartFileMetadata(for url: URL) -> (filename: String, mimeType: String) {
        switch url.pathExtension.lowercased() {
        case "m4a":
            return ("audio.m4a", "audio/mp4")
        case "mp4":
            return ("audio.mp4", "audio/mp4")
        case "wav":
            return ("audio.wav", "audio/wav")
        case "webm":
            return ("audio.webm", "audio/webm")
        case "mp3", "mpeg":
            return ("audio.mp3", "audio/mpeg")
        default:
            return ("audio.mp3", "audio/mpeg")
        }
    }
    
    func translateWord(
        _ word: String,
        language: String,
        targetLanguage: String = "English",
        context: String?
    ) async throws -> WordTranslationResult {
        guard let apiKey = apiKey, !apiKey.isEmpty else {
            throw OpenAIServiceError.noAPIKey
        }

        let url = URL(string: "\(baseURL)/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")

        let lookupText = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPhrase = lookupText.contains(where: { $0.isWhitespace || $0.isPunctuation })
        var prompt = if isPhrase {
            "Translate the phrase '\(lookupText)' from \(language) to \(targetLanguage) for a language learner."
        } else {
            "Translate the word '\(lookupText)' from \(language) to \(targetLanguage) for a language learner."
        }
        prompt += " Return JSON with string keys: translation, partOfSpeech, lemma, level, verbTense, grammarNotes, usageNote, exampleTarget, exampleEnglish. The exampleEnglish value must be in \(targetLanguage). Keep translation concise. Use CEFR-style level when possible. Leave verbTense empty unless this is a conjugated verb form. Keep grammarNotes and usageNote under 18 words each."
        if let ctx = context, !ctx.isEmpty {
            prompt += " Context sentence: '\(ctx)'"
        }

        let body: [String: Any] = [
            "model": "gpt-4o-mini",
            "messages": [
                ["role": "system", "content": "You are a language translator. Respond strictly in JSON."],
                ["role": "user", "content": prompt]
            ],
            "response_format": ["type": "json_object"]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            var errorMessage = "Status code: \((response as? HTTPURLResponse)?.statusCode ?? 0)"
            if let errorJson = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errorObj = errorJson["error"] as? [String: Any],
               let msg = errorObj["message"] as? String {
                errorMessage = msg
            }
            throw OpenAIServiceError.apiError(errorMessage)
        }

        struct ChatCompletionResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String
                }
                let message: Message
            }
            let choices: [Choice]
        }

        let result = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        guard let contentString = result.choices.first?.message.content,
              let contentData = contentString.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: contentData) as? [String: Any],
              let rawTranslation = json["translation"] else {
            throw OpenAIServiceError.decodingError
        }

        let translation: String
        if let value = rawTranslation as? String {
            translation = value
        } else if let values = rawTranslation as? [String] {
            translation = values.joined(separator: ", ")
        } else {
            translation = String(describing: rawTranslation)
        }

        func stringValue(_ keys: String...) -> String? {
            for key in keys {
                if let value = json[key] as? String {
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                } else if let values = json[key] as? [String] {
                    let trimmed = values.joined(separator: ", ").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
            return nil
        }

        let partOfSpeech = stringValue("partOfSpeech", "part_of_speech") ?? ""

        let trimmedTranslation = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTranslation.isEmpty else {
            throw OpenAIServiceError.decodingError
        }

        return WordTranslationResult(
            translation: trimmedTranslation,
            partOfSpeech: partOfSpeech,
            lemma: stringValue("lemma"),
            level: stringValue("level"),
            verbTense: stringValue("verbTense", "verb_tense"),
            grammarNotes: stringValue("grammarNotes", "grammar_notes"),
            usageNote: stringValue("usageNote", "usage_note"),
            exampleTarget: stringValue("exampleTarget", "example_target"),
            exampleEnglish: stringValue("exampleEnglish", "example_english")
        )
    }

    func analyzeStudyWord(
        _ word: String,
        languageCode: String,
        context: String?,
        existingTranslation: String?,
        existingLevel: String?
    ) async throws -> StudyWordAnalysis {
        guard let apiKey = apiKey, !apiKey.isEmpty else {
            throw OpenAIServiceError.noAPIKey
        }

        let url = URL(string: "\(baseURL)/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")

        let lookupText = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let languageName = Language(rawValue: languageCode)?.displayName ?? languageCode
        var prompt = """
        Analyze the \(languageName) study word or phrase "\(lookupText)" for a language learner. Return JSON with string keys: translation, lemma, partOfSpeech, level, verbTense, grammarNotes. Use CEFR-style level labels when possible. Leave verbTense empty unless this is a conjugated verb form. Keep grammarNotes under 18 words.
        """
        if let existingTranslation, !existingTranslation.isEmpty {
            prompt += "\nKnown translation: \(existingTranslation)"
        }
        if let existingLevel, !existingLevel.isEmpty {
            prompt += "\nKnown level: \(existingLevel)"
        }
        if let context, !context.isEmpty {
            prompt += "\nContext sentence: \(context)"
        }

        let body: [String: Any] = [
            "model": "gpt-4o-mini",
            "messages": [
                ["role": "system", "content": "You are a concise language-learning grammar analyst. Respond strictly in JSON."],
                ["role": "user", "content": prompt]
            ],
            "response_format": ["type": "json_object"]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            var errorMessage = "Status code: \((response as? HTTPURLResponse)?.statusCode ?? 0)"
            if let errorJson = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errorObj = errorJson["error"] as? [String: Any],
               let msg = errorObj["message"] as? String {
                errorMessage = msg
            }
            throw OpenAIServiceError.apiError(errorMessage)
        }

        struct ChatCompletionResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String
                }
                let message: Message
            }
            let choices: [Choice]
        }

        let result = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        guard let contentString = result.choices.first?.message.content,
              let contentData = contentString.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: contentData) as? [String: Any] else {
            throw OpenAIServiceError.decodingError
        }

        func stringValue(_ keys: String...) -> String? {
            for key in keys {
                if let value = json[key] as? String {
                    return value
                }
            }
            return nil
        }

        return StudyWordAnalysis(
            translation: stringValue("translation"),
            lemma: stringValue("lemma"),
            partOfSpeech: stringValue("partOfSpeech", "part_of_speech"),
            level: stringValue("level"),
            verbTense: stringValue("verbTense", "verb_tense"),
            grammarNotes: stringValue("grammarNotes", "grammar_notes")
        )
    }

    // Check if key exists
    func hasKey() -> Bool {
        return apiKey != nil && !apiKey!.isEmpty
    }
}
