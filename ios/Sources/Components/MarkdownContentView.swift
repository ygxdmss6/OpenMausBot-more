import SwiftUI
import UIKit
import OpenMausBotCore

/// 纯原生 SwiftUI Markdown 渲染组件：支持标题、富文本段落、可横向滚动代码块（一键复制）、GFM 表格、引用块与列表。
struct MarkdownContentView: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    let isUser: Bool

    private var blocks: [MarkdownBlock] {
        MarkdownBlockParser.parse(text)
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
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        if let attributed = try? AttributedString(markdown: source, options: options) {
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
