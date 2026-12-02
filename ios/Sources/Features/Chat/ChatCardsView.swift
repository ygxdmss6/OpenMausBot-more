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
                        .buttonStyle(.grokLiquid(cornerRadius: 11))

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
                            .buttonStyle(.grokLiquid(cornerRadius: 11))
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
                        .buttonStyle(.grokLiquid(cornerRadius: 11))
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
                            .buttonStyle(.grokLiquid(pressScale: 1.03, maxStretch: 0.14, maxShift: 5, cornerRadius: 11))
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
                                .buttonStyle(.grokLiquid(cornerRadius: 10))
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

// MARK: - 跨 Bot 协作解析与系统噪音活动过滤器（对齐桌面端 activity-runs.ts）

struct HandoffTarget: Equatable {
    let verb: String
    let bot: WireBot?
    let name: String
    let colorName: String?
}

enum ActivityHelpers {
    private static let zhPrefixes = [
        "发消息给", "已发送给", "发送给", "已转交给", "转交给",
        "已交给", "交给", "已通知", "通知", "已告知", "告知",
        "已联系", "联系", "询问", "问了",
    ]

    static func resolveHandoff(message: WireMessage, tool: WireTool, bots: [WireBot]) -> HandoffTarget? {
        guard tool.ok != false else { return nil }

        if let comm = message.comm {
            let matchedBot = comm.withBotId.flatMap { id in bots.first(where: { $0.id == id }) }
                ?? comm.withName.flatMap { name in bots.first(where: { $0.name == name }) }
            let resolvedName = matchedBot?.name ?? comm.withName ?? ""
            if !resolvedName.isEmpty {
                let verb = extractZhVerb(from: tool.name) ?? extractZhVerb(from: tool.displayTitle) ?? "发消息给"
                return HandoffTarget(verb: verb, bot: matchedBot, name: resolvedName, colorName: comm.withColor)
            }
        }

        if let refBotId = message.threadRef?.botId,
           let matchedBot = bots.first(where: { $0.id == refBotId }) {
            let verb = extractZhVerb(from: tool.name) ?? extractZhVerb(from: tool.displayTitle) ?? "发消息给"
            return HandoffTarget(verb: verb, bot: matchedBot, name: matchedBot.name, colorName: nil)
        }

        for candidate in [tool.name, tool.displayTitle] {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in zhPrefixes where trimmed.hasPrefix(prefix) {
                let rawTarget = trimmed.dropFirst(prefix.count)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
                guard !rawTarget.isEmpty else { continue }
                let matchedBot = bots.first(where: { $0.name == rawTarget })
                    ?? bots.first(where: { rawTarget.contains($0.name) || $0.name.contains(rawTarget) })
                let normalizedVerb = (prefix == "已发送给" || prefix == "发送给") ? "发消息给" : prefix
                return HandoffTarget(
                    verb: normalizedVerb,
                    bot: matchedBot,
                    name: matchedBot?.name ?? rawTarget,
                    colorName: nil
                )
            }
        }

        let title = tool.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        for enPrefix in ["Messaged ", "Asked ", "Contacted ", "Notified "] where title.hasPrefix(enPrefix) {
            let rawTarget = title.dropFirst(enPrefix.count)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            guard !rawTarget.isEmpty else { continue }
            let matchedBot = bots.first(where: { $0.name.caseInsensitiveCompare(rawTarget) == .orderedSame })
            return HandoffTarget(verb: "发消息给", bot: matchedBot, name: matchedBot?.name ?? rawTarget, colorName: nil)
        }

        let lowerName = tool.name.lowercased()
        if lowerName.contains("coordinate_bots") || lowerName.contains("ask_bot") || lowerName.contains("message_bot") || lowerName.contains("talk_to") {
            let haystack = [tool.input, tool.summary, tool.displayTitle].compactMap { $0 }.joined(separator: " ")
            if let matchedBot = bots.first(where: {
                $0.id != message.from?.botId && (haystack.contains($0.name) || haystack.contains($0.id))
            }) {
                return HandoffTarget(verb: "发消息给", bot: matchedBot, name: matchedBot.name, colorName: nil)
            }
        }
        return nil
    }

    /// 过滤系统审计/慢启动通知/自动审批回执噪音（对齐桌面端：不在聊天流与命令小框里刷屏）。
    static func isSystemNoise(_ tool: WireTool) -> Bool {
        let lower = tool.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let titleLower = tool.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let noisePrefixes = [
            "notice:", "recovery:", "approved ", "auto-approved", "permission:", "allowlist:",
        ]
        for p in noisePrefixes {
            if lower.hasPrefix(p) || titleLower.hasPrefix(p) {
                return true
            }
        }
        return false
    }

    /// 清理步骤标题使其像桌面端 NowCard 一样清爽可读（如 `running Run mcp_...` → `Running mcp_...`）。
    static func cleanStepLabel(_ tool: WireTool) -> String {
        let raw = tool.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.lowercased().hasPrefix("running ") {
            return "Running \(raw.dropFirst(8))"
        }
        return raw
    }

    /// 1:1 复刻桌面端 `zh.json` 趣味中文工作状态词，按当前执行阶段智能挑选并轮换。
    static func friendlyWorkingPhrases(steps: [WireMessage], hasLiveText: Bool) -> [String] {
        if hasLiveText {
            return ["正在撰写回复", "正在整理内容", "马上就好"]
        }
        let latest = steps.last?.tool?.displayTitle.lowercased() ?? steps.last?.tool?.name.lowercased() ?? ""
        if latest.contains("computer") || latest.contains("window") || latest.contains("screen") || latest.contains("click") || latest.contains("browser") {
            return ["正在一点点推进", "正在操作屏幕", "正在到处点击", "正在琢磨"]
        }
        if latest.contains("bash") || latest.contains("shell") || latest.contains("exec") || latest.contains("cmd") || latest.contains("terminal") {
            return ["正在运行几条命令", "正在一点点推进", "正在处理", "正在琢磨"]
        }
        if latest.contains("search") || latest.contains("read") || latest.contains("grep") || latest.contains("find") || latest.contains("fetch") {
            return ["正在四处查找", "正在拼凑线索", "正在琢磨", "正在一点点推进"]
        }
        if latest.contains("edit") || latest.contains("write") || latest.contains("patch") {
            return ["正在编写代码", "正在一点点推进", "正在处理", "正在琢磨"]
        }
        return ["正在琢磨", "正在仔细思考", "正在一点点推进", "正在处理", "正在拼凑线索"]
    }

    private static func extractZhVerb(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in zhPrefixes where trimmed.hasPrefix(prefix) {
            return (prefix == "已发送给" || prefix == "发送给") ? "发消息给" : prefix
        }
        return nil
    }
}

/// 跨 Bot 协作居中清雅一行：`发消息给 [18pt 有机吉祥物] 目标 Bot 名`（点击可展开协作明细）。
struct HandoffActivityRowView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let message: WireMessage
    let tool: WireTool
    let handoff: HandoffTarget

    @State private var expanded = false

    var body: some View {
        let hasDetails = (tool.summary?.isEmpty == false) || (tool.input?.isEmpty == false) || (tool.output?.isEmpty == false)
        VStack(alignment: .center, spacing: 6) {
            Button {
                guard hasDetails else { return }
                withAnimation(.easeInOut(duration: 0.16)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(handoff.verb)
                        .font(.system(size: 13.5))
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
                        .font(.system(size: 13.5))
                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        .lineLimit(1)
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .center)
                .contentShape(Rectangle())
            }
            .buttonStyle(.grokLiquid(pressScale: 1.04, maxStretch: 0.16, maxShift: 5, cornerRadius: 999))

            if expanded && hasDetails {
                ActivityStepDetailBox(tool: tool)
            }
        }
    }
}

/// 历史已完成命令步骤的折叠小框：默认只占清爽一行（如 `✓ 执行了 4 步操作 ⌄`），点开才展示命令列表。
struct CollapsedActivityRunView: View {
    @Environment(\.colorScheme) private var scheme
    let steps: [WireMessage]
    let thinkingNotes: [String]
    let leadingPadding: CGFloat

    @State private var expanded = false
    @State private var expandedStepId: String?

    var body: some View {
        let visibleSteps = steps.filter { msg in
            guard let tool = msg.tool else { return false }
            return !ActivityHelpers.isSystemNoise(tool)
        }
        let hasFailure = visibleSteps.contains { $0.tool?.ok == false }
        let title: String = {
            if !visibleSteps.isEmpty {
                return visibleSteps.count == 1 ? "已执行 1 步操作" : "已执行 \(visibleSteps.count) 步操作"
            }
            return "查看思考过程"
        }()

        if visibleSteps.isEmpty && thinkingNotes.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    Haptics.light()
                    withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: hasFailure ? "exclamationmark.circle" : "checkmark")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(hasFailure ? Color.orange : GrokTheme.tertiaryInk(scheme))
                        Text(title)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(expanded ? GrokTheme.cardSurface(scheme) : GrokTheme.cardSurface(scheme).opacity(0.65))
                    .clipShape(Capsule())
                }
                .buttonStyle(.grokLiquid(cornerRadius: 999))

                if expanded {
                    ActivityStepsCard(
                        steps: visibleSteps,
                        thinkingNotes: thinkingNotes,
                        expandedStepId: $expandedStepId
                    )
                }
            }
            .padding(.leading, leadingPadding)
        }
    }
}

/// 1:1 复刻电脑版工作中状态小框：旋转打转的小 Bot 吉祥物 + 趣味中文状态词（`正在琢磨 ⌄` / `正在一点点推进 ⌄`），点击小框展开实时命令清单与思考过程。
struct LiveWorkingActivityView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    let group: WireGroup?
    let bot: WireBot?
    let groupMembers: [WireBot]
    let workers: [WireBot]
    let liveSteps: [WireMessage]
    let liveThinking: [String]
    let hasLiveStreamingText: Bool
    let leadingPadding: CGFloat

    @State private var expanded = false
    @State private var expandedStepId: String?

    var body: some View {
        let visibleSteps = liveSteps.filter { msg in
            guard let tool = msg.tool else { return false }
            return !ActivityHelpers.isSystemNoise(tool)
        }
        let canExpand = !visibleSteps.isEmpty || !liveThinking.isEmpty

        TimelineView(.periodic(from: .now, by: 2.2)) { context in
            let tick = Int(context.date.timeIntervalSince1970 / 2.2)
            let phrases = ActivityHelpers.friendlyWorkingPhrases(steps: visibleSteps, hasLiveText: hasLiveStreamingText)
            let currentPhrase = phrases[abs(tick / 2) % phrases.count]
            let activeBot: WireBot? = {
                if !workers.isEmpty {
                    return workers[abs(tick) % workers.count]
                }
                return bot ?? groupMembers.first
            }()

            VStack(alignment: .leading, spacing: 8) {
                Button {
                    guard canExpand else { return }
                    Haptics.light()
                    withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        if let activeBot {
                            BotMascotView(
                                bot: activeBot,
                                localShapeId: store.localMascotShape(for: activeBot.id),
                                size: 22,
                                working: true
                            )
                            .id(activeBot.id)
                            .transition(.scale(scale: 0.82).combined(with: .opacity))
                        } else {
                            ProgressView()
                                .controlSize(.small)
                        }

                        Text(statusAttributedText(phrase: currentPhrase))
                            .font(.system(size: 14, weight: .regular))
                            .lineLimit(1)

                        if canExpand {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        }
                    }
                    .padding(.horizontal, expanded ? 12 : 6)
                    .padding(.vertical, 6)
                    .background(expanded ? GrokTheme.cardSurface(scheme) : Color.clear)
                    .clipShape(Capsule())
                    .contentShape(Rectangle())
                }
                .buttonStyle(.grokLiquid(cornerRadius: 999))

                if expanded && canExpand {
                    ActivityStepsCard(
                        steps: visibleSteps,
                        thinkingNotes: liveThinking,
                        expandedStepId: $expandedStepId
                    )
                }
            }
            .padding(.leading, leadingPadding)
        }
    }

    private func statusAttributedText(phrase: String) -> AttributedString {
        let nameInk = GrokTheme.primaryInk(scheme).opacity(0.84)
        let mutedInk = GrokTheme.tertiaryInk(scheme)

        func styled(_ s: String, _ color: Color) -> AttributedString {
            var part = AttributedString(s)
            part.foregroundColor = color
            return part
        }

        if group == nil || workers.count <= 1 {
            if group != nil, let single = workers.first {
                return styled(single.name, nameInk) + styled(" · \(phrase)", mutedInk)
            }
            return styled(phrase, mutedInk)
        }
        if workers.count == 2 {
            return styled("\(workers[0].name), \(workers[1].name)", nameInk)
                + styled(" · \(phrase)", mutedInk)
        }
        let rest = workers.count - 2
        return styled("\(workers[0].name), \(workers[1].name) 和 ", nameInk)
            + styled("另外 \(rest) 个 · \(phrase)", mutedInk)
    }
}

/// 展开后的极简命令与思考清单卡片（1:1 对齐电脑版图 2 `NowCard`）。
private struct ActivityStepsCard: View {
    @Environment(\.colorScheme) private var scheme
    let steps: [WireMessage]
    let thinkingNotes: [String]
    @Binding var expandedStepId: String?

    @State private var showAllSteps = false

    private var displayedSteps: [WireMessage] {
        if showAllSteps || steps.count <= 8 {
            return steps
        }
        return Array(steps.suffix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !showAllSteps && steps.count > 8 {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { showAllSteps = true }
                } label: {
                    Text("展开更早的 \(steps.count - displayedSteps.count) 步操作")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        .padding(.bottom, 2)
                }
                .buttonStyle(.grokLiquid(cornerRadius: 999))
            }

            ForEach(displayedSteps) { msg in
                if let tool = msg.tool {
                    let hasDetail = (tool.summary?.isEmpty == false) || (tool.input?.isEmpty == false) || (tool.output?.isEmpty == false)
                    let isOpen = expandedStepId == msg.id
                    VStack(alignment: .leading, spacing: 4) {
                        Button {
                            guard hasDetail else { return }
                            withAnimation(.easeInOut(duration: 0.14)) {
                                expandedStepId = isOpen ? nil : msg.id
                            }
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(tool.ok == nil ? "●" : (tool.ok == true ? "✓" : "✕"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(
                                        tool.ok == nil
                                            ? GrokTheme.accent
                                            : (tool.ok == false ? Color.orange : GrokTheme.tertiaryInk(scheme))
                                    )
                                    .frame(width: 12, alignment: .center)

                                Text(ActivityHelpers.cleanStepLabel(tool))
                                    .font(.system(size: 13))
                                    .foregroundStyle(tool.ok == nil ? GrokTheme.primaryInk(scheme) : GrokTheme.secondaryInk(scheme))
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                Spacer(minLength: 4)
                                if hasDetail {
                                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.grokLiquid(pressScale: 1.02, maxStretch: 0.10, maxShift: 4, cornerRadius: 8))

                        if isOpen && hasDetail {
                            ActivityStepDetailBox(tool: tool)
                                .padding(.leading, 20)
                        }
                    }
                }
            }

            if let lastThought = thinkingNotes.last, !lastThought.isEmpty {
                Text(lastThought)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .lineLimit(4)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GrokTheme.raisedSurface(scheme).opacity(0.65))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GrokTheme.cardSurface(scheme).opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(GrokTheme.hairline(scheme), lineWidth: 0.6)
        )
    }
}

private struct ActivityStepDetailBox: View {
    @Environment(\.colorScheme) private var scheme
    let tool: WireTool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let summary = tool.summary, !summary.isEmpty {
                Text(summary)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
            }
            if let input = tool.input, !input.isEmpty {
                Text("入参：\(input)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
            }
            if let output = tool.output, !output.isEmpty {
                Text("输出：\(output.prefix(600))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GrokTheme.raisedSurface(scheme).opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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
