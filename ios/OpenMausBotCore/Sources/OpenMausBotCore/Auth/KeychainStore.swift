import Foundation
import Security

public struct ServerProfile: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var name: String
    public var baseURL: String
    public var fallbackURLs: [String]
    public var deviceId: String?
    public var pairedAt: Double

    public var allCandidateURLs: [URL] {
        var result: [URL] = []
        var seen = Set<String>()
        for raw in [baseURL] + fallbackURLs {
            if let url = URL(string: raw) {
                let key = url.absoluteString.lowercased()
                if seen.insert(key).inserted {
                    result.append(url)
                }
            }
        }
        return result
    }

    public init(
        id: String = UUID().uuidString,
        name: String,
        baseURL: String,
        fallbackURLs: [String] = [],
        deviceId: String? = nil,
        pairedAt: Double = Date().timeIntervalSince1970 * 1000
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.fallbackURLs = fallbackURLs
        self.deviceId = deviceId
        self.pairedAt = pairedAt
    }
}

/// 基于 Apple Keychain 的安全凭据存储器：所有长效 Bearer Token 只落盘在系统加密钥匙串中。
public struct KeychainStore: Sendable {
    public let service: String

    public init(service: String = "com.openmausbot.ios.credentials") {
        self.service = service
    }

    public func saveToken(_ token: String, for account: String) throws {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    public func loadToken(for account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func deleteToken(for account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
