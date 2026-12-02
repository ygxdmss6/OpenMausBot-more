import SwiftUI
import UIKit
import OpenMausBotCore

/// 高性能线程安全 Markdown 与附件解析内存缓存（基于 NSCache，滚屏复现 0.01ms 命中，彻底消除主线程重复 cmark 解析掉帧）。
enum MarkdownRenderCache {
    private final class BlocksBox: NSObject {
        let blocks: [MarkdownBlock]
        init(_ blocks: [MarkdownBlock]) { self.blocks = blocks }
    }

    private final class AttributedBox: NSObject {
        let attributed: AttributedString?
        init(_ attributed: AttributedString?) { self.attributed = attributed }
    }

    private final class AttachmentSplitBox: NSObject {
        let value: ParsedMessageContent
        init(_ value: ParsedMessageContent) { self.value = value }
    }

    private static let blocksCache: NSCache<NSString, BlocksBox> = {
        let c = NSCache<NSString, BlocksBox>()
        c.countLimit = 400
        return c
    }()

    private static let inlineCache: NSCache<NSString, AttributedBox> = {
        let c = NSCache<NSString, AttributedBox>()
        c.countLimit = 1600
        return c
    }()

    private static let splitCache: NSCache<NSString, AttachmentSplitBox> = {
        let c = NSCache<NSString, AttachmentSplitBox>()
        c.countLimit = 600
        return c
    }()

    private static let inlineOptions = AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .inlineOnlyPreservingWhitespace,
        failurePolicy: .returnPartiallyParsedIfPossible
    )

    static func blocks(for text: String) -> [MarkdownBlock] {
        let key = text as NSString
        if let hit = blocksCache.object(forKey: key) {
            return hit.blocks
        }
        let parsed = MarkdownBlockParser.parse(text)
        blocksCache.setObject(BlocksBox(parsed), forKey: key)
        return parsed
    }

    static func inlineAttributed(for source: String) -> AttributedString? {
        // 纯普通文本无任何 Markdown 标记字符时直接走系统原生 Text，跳过 cmark 解析器
        if !source.contains("*") && !source.contains("`") && !source.contains("[") && !source.contains("_") && !source.contains("~") && !source.contains("\\") {
            return nil
        }
        let key = source as NSString
        if let hit = inlineCache.object(forKey: key) {
            return hit.attributed
        }
        let parsed = try? AttributedString(markdown: source, options: inlineOptions)
        inlineCache.setObject(AttributedBox(parsed), forKey: key)
        return parsed
    }

    static func splitAttachments(for text: String) -> ParsedMessageContent {
        if !text.contains("<attached-") {
            return AttachmentMarkup.split(text)
        }
        let key = text as NSString
        if let hit = splitCache.object(forKey: key) {
            return hit.value
        }
        let parsed = AttachmentMarkup.split(text)
        splitCache.setObject(AttachmentSplitBox(parsed), forKey: key)
        return parsed
    }
}

/// 纯原生 SwiftUI Markdown 渲染组件：支持标题、富文本段落、可横向滚动代码块（一键复制）、GFM 表格、引用块与列表。
struct MarkdownContentView: View, Equatable {
    @Environment(\.colorScheme) private var scheme
    let text: String
    let isUser: Bool

    static func == (lhs: MarkdownContentView, rhs: MarkdownContentView) -> Bool {
        lhs.text == rhs.text && lhs.isUser == rhs.isUser
    }

    private var blocks: [MarkdownBlock] {
        MarkdownRenderCache.blocks(for: text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                blockView(block)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(_, let level, let content):
            inlineMarkdownText(content)
                .font(.system(size: headingSize(level), weight: .semibold))
                .foregroundStyle(textColor)
                .padding(.top, level <= 2 ? 4 : 2)

        case .paragraph(_, let content):
            inlineMarkdownText(content)
                .font(.system(size: 15.5))
                .lineSpacing(4)
                .foregroundStyle(textColor)

        case .codeBlock(_, let language, let code):
            CodeBlockCardView(language: language, code: code)

        case .quote(_, let content):
            HStack(alignment: .top, spacing: 8) {
                Capsule()
                    .fill(GrokTheme.accent.opacity(0.55))
                    .frame(width: 3)
                inlineMarkdownText(content)
                    .font(.system(size: 14.5))
                    .lineSpacing(3)
                    .foregroundStyle(isUser ? Color.white.opacity(0.85) : GrokTheme.secondaryInk(scheme))
            }
            .padding(.vertical, 2)

        case .list(_, let ordered, let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 6) {
                        Text(ordered ? "\(index + 1)." : "•")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(isUser ? Color.white.opacity(0.75) : GrokTheme.secondaryInk(scheme))
                            .frame(minWidth: ordered ? 18 : 10, alignment: .leading)
                        inlineMarkdownText(item)
                            .font(.system(size: 15.5))
                            .lineSpacing(4)
                            .foregroundStyle(textColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

        case .table(_, let headers, let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                            inlineMarkdownText(header)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(GrokTheme.primaryInk(scheme))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(minWidth: 88, alignment: .leading)
                        }
                    }
                    .background(GrokTheme.raisedSurface(scheme))

                    ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                        Divider().overlay(GrokTheme.hairline(scheme))
                        HStack(spacing: 0) {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                inlineMarkdownText(cell)
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .frame(minWidth: 88, alignment: .leading)
                            }
                        }
                        .background(rIdx.isMultiple(of: 2) ? Color.clear : GrokTheme.raisedSurface(scheme).opacity(0.45))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(GrokTheme.hairline(scheme), lineWidth: 0.75)
                )
            }

        case .divider:
            Divider().overlay(GrokTheme.hairline(scheme))
        }
    }

    private var textColor: Color {
        isUser ? GrokTheme.userBubbleText(scheme) : GrokTheme.primaryInk(scheme)
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 19
        case 2: return 17.5
        case 3: return 16.5
        default: return 15.5
        }
    }

    private func inlineMarkdownText(_ source: String) -> Text {
        if let attributed = MarkdownRenderCache.inlineAttributed(for: source) {
            return Text(attributed)
        }
        return Text(source)
    }
}

private struct CodeBlockCardView: View {
    @Environment(\.colorScheme) private var scheme
    let language: String?
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language?.isEmpty == false ? language! : "代码")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.65))
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    Haptics.light()
                    copied = true
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        Text(copied ? "已复制" : "复制")
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(copied ? Color.green : Color.white.opacity(0.8))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.grokLiquid(cornerRadius: 8))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.06))

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Color(hex: 0xE6EDF3))
                    .textSelection(.enabled)
                    .padding(12)
            }
        }
        .background(Color(hex: 0x11141B))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(scheme == .dark ? 0.12 : 0.08), lineWidth: 0.75)
        )
    }
}
