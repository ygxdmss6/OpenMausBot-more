import Foundation

public struct CompanionEndpoint: Codable, Sendable, Equatable {
    public let url: String
    public let kind: String
    public let priority: Int

    public init(url: String, kind: String, priority: Int) {
        self.url = url
        self.kind = kind
        self.priority = priority
    }
}

public struct PairingInvite: Sendable, Equatable {
    public let primaryBaseURL: URL
    public let fallbackBaseURLs: [URL]
    public let token: String
    public let code: String?
    public let name: String?

    public var allCandidateURLs: [URL] {
        var result: [URL] = []
        var seen = Set<String>()
        for url in [primaryBaseURL] + fallbackBaseURLs {
            let key = url.absoluteString.lowercased()
            if seen.insert(key).inserted {
                result.append(url)
            }
        }
        return result
    }

    public init(
        primaryBaseURL: URL,
        fallbackBaseURLs: [URL] = [],
        token: String,
        code: String? = nil,
        name: String? = nil
    ) {
        self.primaryBaseURL = primaryBaseURL
        self.fallbackBaseURLs = fallbackBaseURLs
        self.token = token
        self.code = code
        self.name = name
    }

    /// 兼容 `openmausbot://pair?...` 二维码与 `https://host/pair#code=XXXX-XXXX-XXXX` 配对链接解析。
    public static func parse(_ raw: String) -> PairingInvite? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed) else {
            return nil
        }

        let scheme = components.scheme?.lowercased()
        if (scheme == "http" || scheme == "https"),
           let fragment = components.fragment,
           let baseURL = normalizeServerURL(trimmed) {
            let fragItems = fragment.split(separator: "&").reduce(into: [String: String]()) { acc, part in
                let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 {
                    acc[kv[0]] = kv[1].removingPercentEncoding ?? kv[1]
                }
            }
            if let rawCode = fragItems["code"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               rawCode.count >= 12 {
                return PairingInvite(primaryBaseURL: baseURL, fallbackBaseURLs: [], token: rawCode, code: rawCode, name: baseURL.host)
            }
        }

        guard scheme == "openmausbot",
              components.host?.lowercased() == "pair" else {
            return nil
        }

        let query = Dictionary(
            (components.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let value = item.value else { return nil }
                return (item.name, value)
            },
            uniquingKeysWith: { _, latest in latest }
        )

        guard let rawAddress = query["address"],
              let token = query["token"],
              isValidPairingToken(token) else {
            return nil
        }

        guard let primaryURL = normalizeServerURL(rawAddress) else {
            return nil
        }

        var fallbacks: [URL] = []
        if let encodedEndpoints = query["endpoints"],
           let data = decodeBase64URL(encodedEndpoints),
           let decoded = try? JSONDecoder().decode([CompanionEndpoint].self, from: data) {
            for endpoint in decoded.sorted(by: { $0.priority < $1.priority }) {
                if let url = normalizeServerURL(endpoint.url) {
                    fallbacks.append(url)
                }
            }
        }

        if let hosts = query["hosts"] {
            let port = primaryURL.port
            for host in hosts.split(separator: ",").map(String.init) {
                let candidate = port.map { "http://\(host):\($0)" } ?? "http://\(host)"
                if let url = normalizeServerURL(candidate) {
                    fallbacks.append(url)
                }
            }
        }

        let code = query["code"].flatMap { $0.count == 6 && $0.allSatisfy(\.isNumber) ? $0 : nil }
        let name = query["name"]?.trimmingCharacters(in: .whitespacesAndNewlines)

        return PairingInvite(
            primaryBaseURL: primaryURL,
            fallbackBaseURLs: fallbacks,
            token: token,
            code: code,
            name: (name?.isEmpty == false) ? name : nil
        )
    }

    /// 将用户手动输入的域名/IP（如 `example.com` 或 `192.168.1.10:8799`）归一化为合法 Base URL。
    public static func normalizeServerURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let withScheme: String
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            withScheme = trimmed
        } else {
            let hostPart = trimmed.split(separator: "/").first.map(String.init) ?? trimmed
            let looksLocal = hostPart.contains(":") || hostPart.hasPrefix("10.") || hostPart.hasPrefix("192.168.") || hostPart.hasPrefix("100.") || hostPart.hasPrefix("127.") || hostPart.hasSuffix(".local")
            withScheme = (looksLocal ? "http://" : "https://") + trimmed
        }

        guard var components = URLComponents(string: withScheme),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host,
              !host.isEmpty,
              components.user == nil,
              components.password == nil else {
            return nil
        }
        components.path = ""
        components.query = nil
        components.fragment = nil
        return components.url
    }

    private static func isValidPairingToken(_ token: String) -> Bool {
        guard token.hasPrefix("omb_pair_"), token.count == 52 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        return token.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func decodeBase64URL(_ input: String) -> Data? {
        var base64 = input
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: base64)
    }
}
