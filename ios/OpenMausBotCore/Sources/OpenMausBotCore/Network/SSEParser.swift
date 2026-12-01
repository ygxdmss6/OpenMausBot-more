import Foundation

public struct SSEMessage: Sendable, Equatable {
    public let id: String?
    public let event: String?
    public let data: String

    public init(id: String? = nil, event: String? = nil, data: String) {
        self.id = id
        self.event = event
        self.data = data
    }
}

/// 增量式 SSE（Server-Sent Events）行解析器，支持任意 TCP 拆包、粘包、多行 `data:` 与 `:` 心跳注释。
public struct SSELineParser: Sendable {
    private var currentId: String?
    private var currentEvent: String?
    private var dataLines: [String] = []

    public init() {}

    /// 喂入一行文本（不含末尾换行符），当遇到空行事件边界时返回完整 `SSEMessage`。
    public mutating func feedLine(_ rawLine: String) -> SSEMessage? {
        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
        if line.isEmpty {
            defer {
                currentEvent = nil
                dataLines.removeAll(keepingCapacity: true)
            }
            guard !dataLines.isEmpty else { return nil }
            return SSEMessage(id: currentId, event: currentEvent, data: dataLines.joined(separator: "\n"))
        }

        if line.hasPrefix(":") {
            // 心跳注释帧
            return nil
        }

        let field: String
        let value: String
        if let colon = line.firstIndex(of: ":") {
            field = String(line[..<colon])
            var rest = line[line.index(after: colon)...]
            if rest.first == " " { rest = rest.dropFirst() }
            value = String(rest)
        } else {
            field = line
            value = ""
        }

        switch field {
        case "data":
            dataLines.append(value)
        case "id":
            if !value.contains("\0") {
                currentId = value
            }
        case "event":
            currentEvent = value
        default:
            break
        }
        return nil
    }
}

/// 字节块流式解码器，可将任意 `Data` 片段转为连续的 `SSEMessage` 列表。
public struct SSEByteStreamDecoder: Sendable {
    private var buffer = Data()
    private var lineParser = SSELineParser()

    public init() {}

    public mutating func feed(_ chunk: Data) -> [SSEMessage] {
        buffer.append(chunk)
        var messages: [SSEMessage] = []
        while let newlineIndex = buffer.firstIndex(of: 0x0A) { // \n
            let lineData = buffer[buffer.startIndex..<newlineIndex]
            buffer.removeSubrange(buffer.startIndex...newlineIndex)
            let line = String(decoding: lineData, as: UTF8.self)
            if let message = lineParser.feedLine(line) {
                messages.append(message)
            }
        }
        return messages
    }
}
