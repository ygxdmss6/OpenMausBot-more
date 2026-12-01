import Foundation

public struct ParsedInlineAttachment: Sendable, Equatable, Identifiable {
    public var id: String { "\(kind):\(path):\(name)" }
    public let kind: String // "image" | "file"
    public let path: String
    public let name: String

    public init(kind: String, path: String, name: String) {
        self.kind = kind
        self.path = path
        self.name = name
    }
}

public struct ParsedMessageContent: Sendable, Equatable {
    public let displayText: String
    public let images: [ParsedInlineAttachment]
    public let files: [ParsedInlineAttachment]
}

public enum AttachmentMarkup {
    /// 与 Web 端 `composeMessage` 保持 100% 一致的附件序列化格式。
    public static func compose(text: String, attachments: [ParsedInlineAttachment]) -> String {
        var parts: [String] = []
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { parts.append(trimmed) }
        for item in attachments {
            let tag = item.kind == "image" ? "attached-image" : "attached-file"
            parts.append("<\(tag) path=\"\(escapeAttribute(item.path))\" name=\"\(escapeAttribute(item.name))\" />")
        }
        return parts.joined(separator: "\n\n")
    }

    /// 提取用户消息文本内联的 `<attached-image ... />` 和 `<attached-file ... />` 标签。
    public static func split(_ text: String) -> ParsedMessageContent {
        guard text.contains("<attached-") else {
            return ParsedMessageContent(displayText: text, images: [], files: [])
        }
        let pattern = #"<attached-(image|file)\s+path="([^"]*)"\s+name="([^"]*)"\s*/>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return ParsedMessageContent(displayText: text, images: [], files: [])
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        if matches.isEmpty {
            return ParsedMessageContent(displayText: text, images: [], files: [])
        }

        var images: [ParsedInlineAttachment] = []
        var files: [ParsedInlineAttachment] = []
        for match in matches {
            let kind = nsText.substring(with: match.range(at: 1))
            let path = decodeAttribute(nsText.substring(with: match.range(at: 2)))
            let name = decodeAttribute(nsText.substring(with: match.range(at: 3)))
            let item = ParsedInlineAttachment(kind: kind, path: path, name: name)
            if kind == "image" {
                images.append(item)
            } else {
                files.append(item)
            }
        }

        let cleaned = regex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: nsText.length),
            withTemplate: ""
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)

        return ParsedMessageContent(displayText: cleaned, images: images, files: files)
    }

    /// 识别输入框末尾正在输入的 `@关键词`，供原生 `@提及` 候选条实时弹出。
    public static func activeMentionQuery(in text: String) -> String? {
        guard let atIndex = text.lastIndex(of: "@") else { return nil }
        if atIndex > text.startIndex {
            let before = text[text.index(before: atIndex)]
            if !before.isWhitespace && !before.isNewline {
                return nil
            }
        }
        let suffix = String(text[text.index(after: atIndex)...])
        if suffix.contains(where: { $0.isWhitespace || $0.isNewline }) {
            return nil
        }
        return suffix
    }

    /// 将输入框末尾的 `@关键词` 替换为 `@名字 `。
    public static func replaceActiveMention(in text: String, with name: String) -> String {
        guard let atIndex = text.lastIndex(of: "@") else {
            return text + "@\(name) "
        }
        return String(text[..<atIndex]) + "@\(name) "
    }

    private static func escapeAttribute(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\t", with: "&#9;")
            .replacingOccurrences(of: "\r", with: "&#13;")
            .replacingOccurrences(of: "\n", with: "&#10;")
    }

    private static func decodeAttribute(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&#9;", with: "\t")
            .replacingOccurrences(of: "&#13;", with: "\r")
            .replacingOccurrences(of: "&#10;", with: "\n")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
