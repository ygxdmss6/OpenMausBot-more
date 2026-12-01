import Foundation

/// 面向原生 SwiftUI 高性能渲染的块级 Markdown 节点，支持标题、围栏代码块、引用、列表、表格和正文段落。
public enum MarkdownBlock: Sendable, Equatable, Identifiable {
    case heading(id: Int, level: Int, text: String)
    case paragraph(id: Int, text: String)
    case codeBlock(id: Int, language: String?, code: String)
    case quote(id: Int, text: String)
    case list(id: Int, ordered: Bool, items: [String])
    case table(id: Int, headers: [String], rows: [[String]])
    case divider(id: Int)

    public var id: Int {
        switch self {
        case .heading(let id, _, _),
             .paragraph(let id, _),
             .codeBlock(let id, _, _),
             .quote(let id, _),
             .list(let id, _, _),
             .table(let id, _, _),
             .divider(let id):
            return id
        }
    }
}

public enum MarkdownBlockParser {
    public static func parse(_ raw: String) -> [MarkdownBlock] {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var nextId = 0
        var i = 0

        func makeId() -> Int {
            defer { nextId += 1 }
            return nextId
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // 围栏代码块
            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                i += 1
                var codeLines: [String] = []
                while i < lines.count {
                    if lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.codeBlock(id: makeId(), language: lang.isEmpty ? nil : lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            // 水平分割线
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                blocks.append(.divider(id: makeId()))
                i += 1
                continue
            }

            // 标题
            if let heading = parseHeading(trimmed) {
                blocks.append(.heading(id: makeId(), level: heading.level, text: heading.text))
                i += 1
                continue
            }

            // GFM 表格（当前行含 `|` 且下一行为分隔线 `| --- |`）
            if trimmed.contains("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
                let headers = splitTableCells(trimmed)
                i += 2
                var rows: [[String]] = []
                while i < lines.count {
                    let rowLine = lines[i].trimmingCharacters(in: .whitespaces)
                    if rowLine.isEmpty || !rowLine.contains("|") { break }
                    rows.append(splitTableCells(rowLine))
                    i += 1
                }
                blocks.append(.table(id: makeId(), headers: headers, rows: rows))
                continue
            }

            // 引用块
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let cur = lines[i].trimmingCharacters(in: .whitespaces)
                    guard cur.hasPrefix(">") else { break }
                    let body = String(cur.dropFirst()).trimmingCharacters(in: .whitespaces)
                    quoteLines.append(body)
                    i += 1
                }
                blocks.append(.quote(id: makeId(), text: quoteLines.joined(separator: "\n")))
                continue
            }

            // 无序或有序列表
            if let firstItem = parseListItem(trimmed) {
                let ordered = firstItem.ordered
                var items: [String] = [firstItem.text]
                i += 1
                while i < lines.count {
                    let cur = lines[i].trimmingCharacters(in: .whitespaces)
                    guard let nextItem = parseListItem(cur), nextItem.ordered == ordered else { break }
                    items.append(nextItem.text)
                    i += 1
                }
                blocks.append(.list(id: makeId(), ordered: ordered, items: items))
                continue
            }

            // 普通段落（合并连续非空普通文本行）
            var paraLines: [String] = [line]
            i += 1
            while i < lines.count {
                let nextLine = lines[i]
                let nextTrimmed = nextLine.trimmingCharacters(in: .whitespaces)
                if nextTrimmed.isEmpty
                    || nextTrimmed.hasPrefix("```")
                    || nextTrimmed.hasPrefix(">")
                    || nextTrimmed == "---"
                    || nextTrimmed == "***"
                    || parseHeading(nextTrimmed) != nil
                    || parseListItem(nextTrimmed) != nil
                    || (nextTrimmed.contains("|") && i + 1 < lines.count && isTableSeparator(lines[i + 1])) {
                    break
                }
                paraLines.append(nextLine)
                i += 1
            }
            blocks.append(.paragraph(id: makeId(), text: paraLines.joined(separator: "\n")))
        }

        return blocks
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        var hashes = 0
        for ch in trimmed {
            if ch == "#" { hashes += 1 } else { break }
        }
        guard (1...6).contains(hashes) else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.first == " " else { return nil }
        return (hashes, String(rest.dropFirst()).trimmingCharacters(in: .whitespaces))
    }

    private static func parseListItem(_ trimmed: String) -> (ordered: Bool, text: String)? {
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
            return (false, String(trimmed.dropFirst(2)))
        }
        if let dot = trimmed.firstIndex(of: "."), dot > trimmed.startIndex {
            let prefix = trimmed[..<dot]
            let after = trimmed.index(after: dot)
            if prefix.allSatisfy(\.isNumber), after < trimmed.endIndex, trimmed[after] == " " {
                return (true, String(trimmed[trimmed.index(after: after)...]))
            }
        }
        return nil
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-") && trimmed.contains("|") else { return false }
        let cells = splitTableCells(trimmed)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let s = cell.trimmingCharacters(in: .whitespaces)
            return !s.isEmpty && s.allSatisfy { $0 == "-" || $0 == ":" }
        }
    }

    private static func splitTableCells(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
