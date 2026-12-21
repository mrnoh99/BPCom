import Foundation
import Security

/// Small Keychain wrapper for the Claude API key (never stored in files or backups).
enum Keychain {
    static let service = "com.jaisungnoh.BPCompanion"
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

/// What Claude says about a photo of food.
struct AIFood {
    var food: String
    var amount: String
    var brand: String
    /// Rough estimate for the portion shown, 0 = unknown.
    var kcal: Int

    var isEmpty: Bool { food.isEmpty && amount.isEmpty && brand.isEmpty && kcal == 0 }
}

/// Identifies food in a photo with Claude (vision) over the Messages API.
///
/// The Swift ecosystem has no official Anthropic SDK, so this calls the HTTP API directly
/// (`POST /v1/messages`). The user's own API key is read from the Keychain. The photo is
/// only sent when the user taps "Analyze with AI".
enum AIFoodAnalyzer {
    static let models: [(id: String, name: String)] = [
        ("claude-opus-5-5", "Opus 5.5 — most accurate"),
        ("claude-sonnet-5-5", "Sonnet 5.5 — balanced"),
        ("claude-haiku-5-5", "Haiku 5.5 — fastest, cheapest"),
    ]
    static let defaultModel = "claude-opus-5-5"
    static let consentKey = "aiPhotoConsent"

    static var model: String {
        UserDefaults.standard.string(forKey: SettingsKey.aiModel) ?? defaultModel
    }

    static var hasKey: Bool {
        !(Keychain.read(Keychain.apiKeyAccount) ?? "").isEmpty
    }

    enum AIError: LocalizedError {
        case noKey
        case http(Int, String)
        case refused
        case badAnswer
        case network(String)

        var errorDescription: String? {
            switch self {
            case .noKey:
                return "Add your Claude API key in Settings › AI Food Recognition first."
            case .http(401, _), .http(403, _):
                return "The API key was not accepted. Check it in Settings › AI Food Recognition."
            case .http(429, _):
                return "Too many requests right now. Wait a moment and try again."
            case .http(let code, let message):
                return message.isEmpty ? "Claude returned an error (\(code))." : "Claude: \(message)"
            case .refused:
                return "Claude could not analyse this photo."
            case .badAnswer:
                return "Claude's answer could not be read. Try again."
            case .network(let message):
                return "No connection to Claude: \(message)"
            }
        }
    }

    private static let prompt = """
    This photo shows a meal, food, or a food package or label. Identify what the person is eating, \
    for a diet diary. Answer in Korean.
    - food: name of the dish or dishes, short, comma separated (for example "김치찌개, 공기밥").
    - amount: rough portion (for example "1공기", "2조각", "약 300 g").
    - brand: brand and product name only if a package or label is clearly visible, otherwise empty. \
    Never invent a brand.
    - calories_kcal: rough estimate for the whole portion shown, 0 if you cannot tell.
    If there is no food in the photo, return empty strings and 0.
    """

    private static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "food": ["type": "string"],
            "amount": ["type": "string"],
            "brand": ["type": "string"],
            "calories_kcal": ["type": "integer"],
        ],
        "required": ["food", "amount", "brand", "calories_kcal"],
        "additionalProperties": false,
    ]

    /// Sends the JPEG to Claude and returns what it recognised.
    static func analyze(jpeg: Data) async throws -> AIFood {
        guard let key = Keychain.read(Keychain.apiKeyAccount), !key.isEmpty else { throw AIError.noKey }
        do {
            return try await request(jpeg, key: key, structured: true)
        } catch AIError.http(let code, _) where code == 400 {
            // A model that rejects the structured-output option: ask for plain JSON instead.
            return try await request(jpeg, key: key, structured: false)
        }
    }

    private static func request(_ jpeg: Data, key: String, structured: Bool) async throws -> AIFood {
        var output: [String: Any] = ["effort": "low"]
        if structured { output["format"] = ["type": "json_schema", "schema": schema] }

        let text = structured ? prompt : prompt + "\nReply with only a JSON object with the keys food, amount, brand, calories_kcal."
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "output_config": output,
            "messages": [[
                "role": "user",
                "content": [
                    ["type": "image",
                     "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]],
                    ["type": "text", "text": text],
                ],
            ]],
        ]

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AIError.network(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]

        guard status == 200 else {
            let message = ((json?["error"] as? [String: Any])?["message"] as? String) ?? ""
            throw AIError.http(status, message)
        }
        if (json?["stop_reason"] as? String) == "refusal" { throw AIError.refused }

        // The answer is the text block (thinking blocks, if any, are skipped).
        let blocks = json?["content"] as? [[String: Any]] ?? []
        guard let answer = blocks.first(where: { ($0["type"] as? String) == "text" })?["text"] as? String,
              let result = parse(answer) else { throw AIError.badAnswer }
        return result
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
        let kcal = (o["calories_kcal"] as? Int) ?? Int((o["calories_kcal"] as? Double) ?? 0)
        return AIFood(food: str("food"), amount: str("amount"), brand: str("brand"), kcal: max(kcal, 0))
    }
}
