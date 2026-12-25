import Foundation
import Security

/// Small Keychain wrapper for the AI API keys (never stored in files or backups).
enum Keychain {
    static let service = "com.jaisungnoh.BPCompanion"
    /// The Claude key keeps the account name used before several providers existed.
    static let apiKeyAccount = "anthropic-api-key"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ value: String, account: String) {
        SecItemDelete(query(account) as CFDictionary)
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

/// What the AI says about a photo of food.
struct AIFood {
    var food: String
    var amount: String
    var brand: String
    /// Rough estimate for the portion shown, 0 = unknown.
    var kcal: Int
    /// Rough nutrition for the portion, 0 = unknown: carbohydrate g, protein g, fat g, sodium mg.
    var carbs = 0
    var protein = 0
    var fat = 0
    var sodium = 0

    var hasNutrition: Bool { carbs > 0 || protein > 0 || fat > 0 || sodium > 0 }
    var isEmpty: Bool { food.isEmpty && amount.isEmpty && brand.isEmpty && kcal == 0 && !hasNutrition }
}

// MARK: - Providers (the same set-up as the PlaceCards app: several keys, a priority order)

enum AIProviderType: String, CaseIterable, Identifiable {
    case claude, openai, gemini
    /// Listed last: an available fallback, not the first thing to reach for.
    case gateway

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude (Anthropic)"
        case .openai: return "ChatGPT (OpenAI)"
        case .gemini: return "Gemini (Google)"
        case .gateway: return "Gateway (factchat-cloud)"
        }
    }

    var shortName: String {
        switch self {
        case .claude: return "Claude"
        case .openai: return "ChatGPT"
        case .gemini: return "Gemini"
        case .gateway: return "Gateway"
        }
    }

    /// Editable in Settings; these defaults can age, so any model ID can be typed in.
    var defaultModel: String {
        switch self {
        case .claude: return "claude-opus-5-5"
        case .openai: return "gpt-4o"
        case .gemini: return "gemini-2.0-flash"
        case .gateway: return "claude-sonnet-5"
        }
    }

    /// Quick picks next to the model field (Claude only: the IDs are known exactly).
    var presetModels: [(id: String, name: String)] {
        switch self {
        case .claude:
            return [("claude-opus-5-5", "Opus 5.5 — most accurate"),
                    ("claude-sonnet-5-5", "Sonnet 5.5 — balanced"),
                    ("claude-haiku-5-5", "Haiku 5.5 — fastest, cheapest")]
        default:
            return []
        }
    }

    /// Rough cost of reading one photo (about 2,000 tokens in, 150 out) — an estimate only.
    var costNote: String {
        switch self {
        case .claude: return "Estimated cost per photo: Opus 5.5 ≈ $0.01 · Sonnet 5.5 ≈ $0.005 · Haiku 5.5 ≈ $0.0003. Haiku is plenty for most meals."
        case .openai: return "Estimated cost per photo with gpt-4o: about $0.006. Check OpenAI's current pricing."
        case .gemini: return "Estimated cost per photo with a Flash model: well under $0.001. Check Google's current pricing."
        case .gateway: return "Cost depends on the gateway and the model you choose."
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .claude: return "sk-ant-…"
        case .openai: return "sk-…"
        case .gemini: return "AIza…"
        case .gateway: return "API key"
        }
    }

    var keychainAccount: String {
        self == .claude ? Keychain.apiKeyAccount : "ai-key-\(rawValue)"
    }

    private var modelDefaultsKey: String {
        self == .claude ? SettingsKey.aiModel : "aiModel.\(rawValue)"
    }

    var model: String {
        get {
            let stored = UserDefaults.standard.string(forKey: modelDefaultsKey)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            return stored.isEmpty ? defaultModel : stored
        }
        nonmutating set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: modelDefaultsKey)
        }
    }

    var apiKey: String? {
        guard let key = Keychain.read(keychainAccount), !key.isEmpty else { return nil }
        return key
    }
}

/// The language the AI writes its answer in (the app's own screens stay English).
enum ScanResultLanguage: String, CaseIterable, Identifiable {
    case korean, english, japanese, chinese

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .korean: return "한국어"
        case .english: return "English"
        case .japanese: return "日本語"
        case .chinese: return "中文"
        }
    }

    private var promptName: String {
        switch self {
        case .korean: return "Korean"
        case .english: return "English"
        case .japanese: return "Japanese"
        case .chinese: return "Chinese"
        }
    }

    var instruction: String { "Write the text values (food, amount, brand) in \(promptName)." }

    private static let defaultsKey = "scanResultLanguage"

    static func current() -> ScanResultLanguage {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(ScanResultLanguage.init(rawValue:)) ?? .korean
    }

    func save() { UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey) }
}

enum AIError: LocalizedError {
    case noKey
    case http(Int, String, String)       // status, provider, message
    case refused(String)
    case badAnswer(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .noKey:
            return "Add an AI key in Settings › AI Food Recognition first."
        case .http(401, let p, _), .http(403, let p, _):
            return "\(p): the API key was not accepted. Check it in Settings › AI Food Recognition."
        case .http(429, let p, _):
            return "\(p): too many requests right now. Wait a moment and try again."
        case .http(let code, let p, let message):
            return message.isEmpty ? "\(p) returned an error (\(code))." : "\(p): \(message)"
        case .refused(let p):
            return "\(p) could not analyse this photo."
        case .badAnswer(let p):
            return "\(p)'s answer could not be read. Try again."
        case .network(let message):
            return "No connection: \(message)"
        }
    }
}

/// An AI account (the user's own key) that can look at a photo and answer a prompt.
protocol AIProvider {
    /// The model's raw text reply.
    /// `jpeg` is nil when only a text description is analysed.
    func read(jpeg: Data?, prompt: String, format: AIReplyFormat) async throws -> String
}

extension AIProvider {
    /// Food analysis (the original use).
    func read(jpeg: Data?, prompt: String) async throws -> String {
        try await read(jpeg: jpeg, prompt: prompt, format: .food)
    }
}

/// What JSON the AI should answer with: the plain-text instruction and the schema for
/// providers that support structured output.
struct AIReplyFormat {
    let suffix: String
    let schema: [String: Any]

    static let food = AIReplyFormat(suffix: AIFoodAnalyzer.jsonSuffix, schema: AIFoodAnalyzer.schema)

    static let bloodPressure = AIReplyFormat(
        suffix: "\nReply with only a JSON object with the integer keys systolic, diastolic, pulse (0 if not visible).",
        schema: [
            "type": "object",
            "properties": [
                "systolic": ["type": "integer"],
                "diastolic": ["type": "integer"],
                "pulse": ["type": "integer"],
            ],
            "required": ["systolic", "diastolic", "pulse"],
            "additionalProperties": false,
        ])
}

enum AIProviderFactory {
    static func make(_ type: AIProviderType, apiKey: String) -> AIProvider {
        switch type {
        case .claude: return ClaudeProvider(apiKey: apiKey, model: type.model)
        case .openai:
            return OpenAICompatibleProvider(type: type, apiKey: apiKey, model: type.model,
                                            endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!)
        case .gateway:
            // The trailing slash matters for this gateway's documented endpoint.
            return OpenAICompatibleProvider(type: type, apiKey: apiKey, model: type.model,
                                            endpoint: URL(string: "https://factchat-cloud.mindlogic.ai/v1/gateway/chat/completions/")!)
        case .gemini: return GeminiProvider(apiKey: apiKey, model: type.model)
        }
    }
}

/// Tries every provider that has a key, in the priority order set in Settings, moving to the
/// next on any failure — one provider being down or rate-limited does not stop the feature.
enum AIProviderChain {
    private static let priorityKey = "aiProviderPriority"

    /// Saved order; providers missing from it (added later) are appended in declaration order.
    static func priority() -> [AIProviderType] {
        let stored = (UserDefaults.standard.array(forKey: priorityKey) as? [String] ?? [])
            .compactMap(AIProviderType.init(rawValue:))
        return stored + AIProviderType.allCases.filter { !stored.contains($0) }
    }

    static func savePriority(_ order: [AIProviderType]) {
        UserDefaults.standard.set(order.map(\.rawValue), forKey: priorityKey)
    }

    static func candidates() -> [(type: AIProviderType, apiKey: String)] {
        priority().compactMap { type in type.apiKey.map { (type, $0) } }
    }

    static func hasAnyConfiguredProvider() -> Bool { !candidates().isEmpty }

    /// Runs `operation` on each provider in turn until one succeeds. `isFallback` is true when
    /// the answering provider was not the first choice. Throws the last provider's error when
    /// all fail (the most likely relevant one for a shared failure such as no network).
    static func run<T>(_ operation: (AIProvider) async throws -> T)
        async throws -> (result: T, provider: AIProviderType, isFallback: Bool) {
        let list = candidates()
        guard !list.isEmpty else { throw AIError.noKey }
        var lastError: Error = AIError.noKey
        for (index, candidate) in list.enumerated() {
            do {
                let result = try await operation(AIProviderFactory.make(candidate.type, apiKey: candidate.apiKey))
                return (result, candidate.type, index > 0)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }
}

// MARK: - Food analysis

/// Identifies food in a photo with the user's AI provider(s) over plain HTTP APIs (there is
/// no official Swift SDK). The photo is only sent when the user taps "Analyze with AI".
enum AIFoodAnalyzer {
    static let consentKey = "aiPhotoConsent"

    static var hasKey: Bool { AIProviderChain.hasAnyConfiguredProvider() }

    private static var basePrompt: String {
        """
        This photo shows a meal, food, or a food package or label. Identify what the person is eating, \
        for a diet diary.
        \(fields)
        If there is no food in the photo, return empty strings and 0.
        \(ScanResultLanguage.current().instruction)
        """
    }

    private static var fields: String {
        """
        - food: name of the dish or dishes, short, comma separated (for example "김치찌개, 공기밥").
        - amount: rough portion (for example "1공기", "2조각", "약 300 g").
        - brand: brand and product name only if a package or label is clearly visible or mentioned, \
        otherwise empty. Never invent a brand.
        - calories_kcal: rough estimate for the whole portion, 0 if you cannot tell.
        - carbs_g, protein_g, fat_g: rough grams for the whole portion; sodium_mg: rough milligrams of \
        sodium (not salt) for the whole portion. 0 if you cannot tell.
        """
    }

    /// For a meal described in words (typed or spoken).
    static func textPrompt(_ description: String) -> String {
        """
        A person described what they ate for a diet diary (it may be dictated, so expect small \
        recognition errors): "\(description)".
        Work out the dishes and estimate the portion, calories and nutrition for the whole meal.
        \(fields)
        \(ScanResultLanguage.current().instruction)
        """
    }

    static let jsonSuffix = "\nReply with only a JSON object with the keys food, amount, brand, calories_kcal, carbs_g, protein_g, fat_g, sodium_mg."

    static var prompt: String { basePrompt }

    static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "food": ["type": "string"],
            "amount": ["type": "string"],
            "brand": ["type": "string"],
            "calories_kcal": ["type": "integer"],
            "carbs_g": ["type": "integer"],
            "protein_g": ["type": "integer"],
            "fat_g": ["type": "integer"],
            "sodium_mg": ["type": "integer"],
        ],
        "required": ["food", "amount", "brand", "calories_kcal", "carbs_g", "protein_g", "fat_g", "sodium_mg"],
        "additionalProperties": false,
    ]

    /// Sends the JPEG to the first provider that answers and returns what it recognised.
    /// `hint`: what the person already typed in the Food field, if anything — it helps when the
    /// photo is unclear (dark, blurry, a package seen from far away).
    static func analyze(jpeg: Data, hint: String = "") async throws
        -> (food: AIFood, provider: AIProviderType, isFallback: Bool) {
        var p = prompt
        if !hint.isEmpty {
            p += "\nThe person says this is: \"\(hint)\". Use it as a hint for what the photo shows; if the photo clearly shows something else, trust the photo."
        }
        return try await run(jpeg: jpeg, prompt: p)
    }

    /// Same for a description in words (no photo is sent).
    static func analyze(description: String) async throws
        -> (food: AIFood, provider: AIProviderType, isFallback: Bool) {
        try await run(jpeg: nil, prompt: textPrompt(description))
    }

    private static func run(jpeg: Data?, prompt: String) async throws
        -> (food: AIFood, provider: AIProviderType, isFallback: Bool) {
        let (food, provider, isFallback) = try await AIProviderChain.run { provider in
            let text = try await provider.read(jpeg: jpeg, prompt: prompt)
            guard let food = parse(text) else { throw AIError.badAnswer("The AI") }
            return food
        }
        return (food, provider, isFallback)
    }

    /// Reads the JSON object out of the answer (also when it is wrapped in text or code fences).
    static func parse(_ answer: String) -> AIFood? {
        var s = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = s.firstIndex(of: "{"), let end = s.lastIndex(of: "}"), start < end {
            s = String(s[start...end])
        }
        guard let data = s.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func str(_ k: String) -> String { (o[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        func num(_ k: String) -> Int {
            max((o[k] as? Int) ?? Int((o[k] as? Double) ?? 0), 0)
        }
        return AIFood(food: str("food"), amount: str("amount"), brand: str("brand"), kcal: num("calories_kcal"),
                      carbs: num("carbs_g"), protein: num("protein_g"), fat: num("fat_g"), sodium: num("sodium_mg"))
    }
}

// MARK: - HTTP

private func perform(_ request: URLRequest, provider: AIProviderType)
    async throws -> [String: Any] {
    let data: Data
    let response: URLResponse
    do {
        (data, response) = try await URLSession.shared.data(for: request)
    } catch {
        throw AIError.network(error.localizedDescription)
    }
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    guard (200..<300).contains(status) else {
        var message = ""
        if let error = json?["error"] as? [String: Any] { message = (error["message"] as? String) ?? "" }
        else if let error = json?["error"] as? String { message = error }
        throw AIError.http(status, provider.shortName, message)
    }
    guard let json else { throw AIError.badAnswer(provider.shortName) }
    return json
}

// MARK: Claude (Anthropic Messages API)

struct ClaudeProvider: AIProvider {
    let apiKey: String
    let model: String

    func read(jpeg: Data?, prompt: String, format: AIReplyFormat) async throws -> String {
        do {
            return try await call(jpeg, prompt: prompt, format: format, structured: true)
        } catch AIError.http(let code, _, _) where code == 400 {
            // A model that rejects the structured-output option: ask for plain JSON instead.
            return try await call(jpeg, prompt: prompt, format: format, structured: false)
        }
    }

    private func call(_ jpeg: Data?, prompt: String, format: AIReplyFormat, structured: Bool) async throws -> String {
        var content: [[String: Any]] = []
        if let jpeg {
            content.append(["type": "image",
                            "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]])
        }
        content.append(["type": "text", "text": structured ? prompt : prompt + format.suffix])
        var output: [String: Any] = ["effort": "low"]
        if structured { output["format"] = ["type": "json_schema", "schema": format.schema] }
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "output_config": output,
            "messages": [[
                "role": "user",
                "content": content,
            ]],
        ]
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let json = try await perform(request, provider: .claude)
        if (json["stop_reason"] as? String) == "refusal" { throw AIError.refused("Claude") }
        // The answer is the text block (thinking blocks, if any, are skipped).
        let blocks = json["content"] as? [[String: Any]] ?? []
        guard let text = blocks.first(where: { ($0["type"] as? String) == "text" })?["text"] as? String else {
            throw AIError.badAnswer("Claude")
        }
        return text
    }
}

// MARK: OpenAI and the factchat gateway (OpenAI-compatible chat completions)

struct OpenAICompatibleProvider: AIProvider {
    let type: AIProviderType
    let apiKey: String
    let model: String
    let endpoint: URL

    func read(jpeg: Data?, prompt: String, format: AIReplyFormat) async throws -> String {
        var content: [[String: Any]] = [["type": "text", "text": prompt + format.suffix]]
        if let jpeg {
            content.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())"]])
        }
        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": content]],
        ]
        var request = URLRequest(url: endpoint, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let json = try await perform(request, provider: type)
        guard let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let text = message["content"] as? String else { throw AIError.badAnswer(type.shortName) }
        return text
    }
}

// MARK: Gemini (Google Generative Language API)

struct GeminiProvider: AIProvider {
    let apiKey: String
    let model: String

    func read(jpeg: Data?, prompt: String, format: AIReplyFormat) async throws -> String {
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent") else {
            throw AIError.network("invalid model name")
        }
        var parts: [[String: Any]] = [["text": prompt + format.suffix]]
        if let jpeg {
            parts.append(["inline_data": ["mime_type": "image/jpeg", "data": jpeg.base64EncodedString()]])
        }
        let body: [String: Any] = ["contents": [["role": "user", "parts": parts]]]
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")   // header, not the URL
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let json = try await perform(request, provider: .gemini)
        guard let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else { throw AIError.badAnswer("Gemini") }
        let text = parts.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw AIError.badAnswer("Gemini") }
        return text
    }
}
