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

/// 字节块流式解码器，可将任意 `Data` 片段或单字节流（`URLSession.AsyncBytes`）转为连续的 `SSEMessage`。
/// 注意：不可使用 Foundation `AsyncBytes.lines`，因为它会跳过空行，而 SSE 协议依赖空行作为事件边界。
public struct SSEByteStreamDecoder: Sendable {
    private var lineBuffer: [UInt8] = []
    private var lineParser = SSELineParser()

    public init() {
        lineBuffer.reserveCapacity(512)
    }

    /// 逐字节喂入（专为 `for try await byte in bytes` 零吞空行、零高开销分配设计）。
    public mutating func feedByte(_ byte: UInt8) -> SSEMessage? {
        if byte == 0x0A { // \n
            let line = String(decoding: lineBuffer, as: UTF8.self)
            lineBuffer.removeAll(keepingCapacity: true)
            return lineParser.feedLine(line)
        }
        lineBuffer.append(byte)
        return nil
    }

    public mutating func feed(_ chunk: Data) -> [SSEMessage] {
        var messages: [SSEMessage] = []
        for byte in chunk {
            if let message = feedByte(byte) {
                messages.append(message)
            }
        }
        return messages
    }
}
