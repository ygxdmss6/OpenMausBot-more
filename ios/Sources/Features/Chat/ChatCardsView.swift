import SwiftUI
import UIKit
import OpenMausBotCore

/// 原生审批 / 提问交互卡片：支持允许一次、本次会话允许、拒绝以及选项点击或自由回答。
struct ApprovalCardView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    let threadId: String
    let message: WireMessage
    let card: OptionCardData

    @State private var answerInput = ""
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: card.isPermission ? "checkmark.shield.fill" : "questionmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(card.isPending ? GrokTheme.accent : GrokTheme.secondaryInk(scheme))
                Text(card.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Spacer()
                if !card.isPending {
                    statusTag
                }
            }

            if !card.subtitle.isEmpty {
                Text(card.subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .textSelection(.enabled)
            }

            if let tool = card.tool, !tool.isEmpty {
                Text(tool)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(GrokTheme.raisedSurface(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
            }

            if card.isPending, let requestId = card.requestId {
                if card.isPermission {
                    HStack(spacing: 8) {
                        Button {
                            submit(requestId: requestId, behavior: "allow", always: false)
                        } label: {
                            Text("允许")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(GrokTheme.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }

                        if card.allowSession == true {
                            Button {
                                submit(requestId: requestId, behavior: "allow", always: true)
                            } label: {
                                Text("本次会话允许")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(GrokTheme.raisedSurface(scheme))
                                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                        }

                        Button {
                            submit(requestId: requestId, behavior: "deny", always: false)
                        } label: {
                            Text("拒绝")
                                .font(.system(size: 14, weight: .medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(Color.red.opacity(0.12))
                                .foregroundStyle(.red)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                    }
                    .disabled(busy)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(card.options, id: \.self) { option in
                            Button {
                                submit(requestId: requestId, behavior: "answer", message: option)
                            } label: {
                                HStack {
                                    Text(option)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 12))
                                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(GrokTheme.raisedSurface(scheme))
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .disabled(busy)
                        }

                        if card.fixedOptions != true {
                            HStack(spacing: 8) {
                                TextField("输入自定义回复…", text: $answerInput)
                                    .font(.system(size: 14))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(GrokTheme.raisedSurface(scheme))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                Button("发送") {
                                    let trimmed = answerInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !trimmed.isEmpty else { return }
                                    submit(requestId: requestId, behavior: "answer", message: trimmed)
                                }
                                .font(.system(size: 13.5, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(GrokTheme.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .disabled(busy || answerInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                    }
                }
            } else if let answeredText = card.answeredText, !answeredText.isEmpty {
                Text("已回复：\(answeredText)")
                    .font(.system(size: 13))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
            }
        }
        .padding(14)
        .background(GrokTheme.cardSurface(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(card.isPending ? GrokTheme.accent.opacity(0.45) : GrokTheme.hairline(scheme), lineWidth: card.isPending ? 1.2 : 0.75)
        )
    }

    private var statusTag: some View {
        let label: String
        let tint: Color
        if card.answered == "allow" || card.answered == "allowed-once" || card.answered == "answered" {
            label = "已处理"
            tint = .green
        } else if card.answered == "deny" {
            label = "已拒绝"
            tint = .red
        } else if card.stopped == true {
            label = "已停止"
            tint = .secondary
        } else {
            label = "已失效"
            tint = .secondary
        }
        return Text(label)
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14))
            .foregroundStyle(tint)
            .clipShape(Capsule())
    }

    private func submit(requestId: String, behavior: String, message: String? = nil, always: Bool = false) {
        busy = true
        Task {
            await store.respondToCard(threadId: threadId, requestId: requestId, behavior: behavior, message: message, always: always)
            busy = false
        }
    }
}

/// 折叠式工具调用步骤条：跨 Bot 联络活动 1:1 渲染为原版 Grok Bot 居中清雅行（`发消息给 [小头像] 队友名`），常规工具保持极简胶囊，点击均可展开详情。
struct ToolActivityRowView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let message: WireMessage
    let tool: WireTool

    @State private var expanded = false

    private struct HandoffTarget {
        let verb: String
        let bot: WireBot?
        let name: String
        let colorName: String?
    }

    private static let zhPrefixes = [
        "发消息给", "已发送给", "发送给", "已转交给", "转交给",
        "已交给", "交给", "已通知", "通知", "已告知", "告知",
        "已联系", "联系", "询问", "问了",
    ]

    private var handoffTarget: HandoffTarget? {
        guard tool.ok != false else { return nil }

        // 1. 优先读取服务端结构化 comm 字段
        if let comm = message.comm {
            let matchedBot = comm.withBotId.flatMap { id in store.bots.first(where: { $0.id == id }) }
                ?? comm.withName.flatMap { name in store.bots.first(where: { $0.name == name }) }
            let resolvedName = matchedBot?.name ?? comm.withName ?? ""
            if !resolvedName.isEmpty {
                let verb = extractZhVerb(from: tool.name) ?? extractZhVerb(from: tool.displayTitle) ?? "发消息给"
                return HandoffTarget(verb: verb, bot: matchedBot, name: resolvedName, colorName: comm.withColor)
            }
        }

        // 2. 其次读取 threadRef 引用的队友
        if let refBotId = message.threadRef?.botId,
           let matchedBot = store.bots.first(where: { $0.id == refBotId }) {
            let verb = extractZhVerb(from: tool.name) ?? extractZhVerb(from: tool.displayTitle) ?? "发消息给"
            return HandoffTarget(verb: verb, bot: matchedBot, name: matchedBot.name, colorName: nil)
        }

        // 3. 解析中文协作前缀（如「发消息给 视频监制」或「已发送给 科研执行」）
        for candidate in [tool.name, tool.displayTitle] {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in Self.zhPrefixes where trimmed.hasPrefix(prefix) {
                let rawTarget = trimmed.dropFirst(prefix.count)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
                guard !rawTarget.isEmpty else { continue }
                let matchedBot = store.bots.first(where: { $0.name == rawTarget })
                    ?? store.bots.first(where: { rawTarget.contains($0.name) || $0.name.contains(rawTarget) })
                let normalizedVerb = (prefix == "已发送给" || prefix == "发送给") ? "发消息给" : prefix
                return HandoffTarget(
                    verb: normalizedVerb,
                    bot: matchedBot,
                    name: matchedBot?.name ?? rawTarget,
                    colorName: nil
                )
            }
        }

        // 4. 解析英文 Messaged @Name / coordinate_bots / ask_bot
        let lowerTitle = tool.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        for enPrefix in ["Messaged ", "Asked ", "Contacted ", "Notified "] where lowerTitle.hasPrefix(enPrefix) {
            let rawTarget = lowerTitle.dropFirst(enPrefix.count)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            guard !rawTarget.isEmpty else { continue }
            let matchedBot = store.bots.first(where: { $0.name.caseInsensitiveCompare(rawTarget) == .orderedSame })
            return HandoffTarget(verb: "发消息给", bot: matchedBot, name: matchedBot?.name ?? rawTarget, colorName: nil)
        }

        let lowerName = tool.name.lowercased()
        if lowerName.contains("coordinate_bots") || lowerName.contains("ask_bot") || lowerName.contains("message_bot") || lowerName.contains("talk_to") {
            let haystack = [tool.input, tool.summary, tool.displayTitle].compactMap { $0 }.joined(separator: " ")
            if let matchedBot = store.bots.first(where: {
                $0.id != message.from?.botId && (haystack.contains($0.name) || haystack.contains($0.id))
            }) {
                return HandoffTarget(verb: "发消息给", bot: matchedBot, name: matchedBot.name, colorName: nil)
            }
        }

        return nil
    }

    private func extractZhVerb(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in Self.zhPrefixes where trimmed.hasPrefix(prefix) {
            return (prefix == "已发送给" || prefix == "发送给") ? "发消息给" : prefix
        }
        return nil
    }

    var body: some View {
        let hasDetails = (tool.summary?.isEmpty == false) || (tool.input?.isEmpty == false) || (tool.output?.isEmpty == false)

        VStack(alignment: handoffTarget != nil ? .center : .leading, spacing: 6) {
            if let handoff = handoffTarget {
                // 原版 Grok Bot 居中清雅协作行：发消息给 [小有机吉祥物] 目标 Bot 名
                Button {
                    guard hasDetails else { return }
                    withAnimation(.easeInOut(duration: 0.16)) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(handoff.verb)
                            .font(.system(size: 13.5, weight: .regular))
                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        if let targetBot = handoff.bot {
                            BotMascotView(
                                bot: targetBot,
                                localShapeId: store.localMascotShape(for: targetBot.id),
                                size: 18,
                                working: tool.ok == nil
                            )
                        } else {
                            BotMascotView(
                                name: handoff.name,
                                colorName: handoff.colorName,
                                size: 18,
                                working: tool.ok == nil
                            )
                        }
                        Text(handoff.name)
                            .font(.system(size: 13.5, weight: .regular))
                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                            .lineLimit(1)
                    }
                    .padding(.vertical, 5)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    guard hasDetails else { return }
                    withAnimation(.easeInOut(duration: 0.16)) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        if tool.ok == nil {
                            ProgressView()
                                .scaleEffect(0.68)
                                .frame(width: 13, height: 13)
                        } else if tool.ok == true {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.green.opacity(0.85))
                        } else {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.orange)
                        }
                        if let name = message.from?.name {
                            Text(name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        }
                        Text(tool.displayTitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                            .lineLimit(1)
                        if hasDetails {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(GrokTheme.cardSurface(scheme).opacity(0.75))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    if let summary = tool.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                    }
                    if let input = tool.input, !input.isEmpty {
                        Text("入参：\(input)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    }
                    if let output = tool.output, !output.isEmpty {
                        Text("输出：\(output.prefix(600))")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GrokTheme.cardSurface(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }
}

/// 全屏图片查看器（支持双指缩放、一键保存到相册与下滑关闭）。
struct FullscreenImageView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let path: String

    @State private var uiImage: UIImage?
    @State private var scale: CGFloat = 1.0
    @State private var savedToast = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let uiImage {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .scaleEffect(scale)
                        .gesture(
                            MagnifyGesture()
                                .onChanged { value in
                                    scale = max(1, min(value.magnification, 4))
                                }
                                .onEnded { _ in
                                    withAnimation(.spring(duration: 0.25)) {
                                        if scale < 1.05 { scale = 1 }
                                    }
                                }
                        )
                } else {
                    ProgressView().tint(.white)
                }

                if savedToast {
                    VStack {
                        Spacer()
                        Text("已保存到相册")
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                            .padding(.bottom, 32)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if let uiImage {
                        Button {
                            UIImageWriteToSavedPhotosAlbum(uiImage, nil, nil, nil)
                            Haptics.success()
                            savedToast = true
                            Task {
                                try? await Task.sleep(nanoseconds: 1_500_000_000)
                                savedToast = false
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.down")
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
            .task {
                uiImage = await store.loadImage(path: path)
            }
        }
    }
}
