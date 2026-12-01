import PhotosUI
import SwiftUI
import UIKit
import OpenMausBotCore

/// 单聊与多人群聊统一原生聊天视图：
/// - 气泡最高利用 88% 屏宽，零隐藏按钮/时间戳挤压；
/// - 顶栏与底部状态条实时高亮全部并发工作的 Bot；
/// - 多个 Bot 真并发回复时同步流式输出各自独立气泡；
/// - 原生 safeAreaInset 键盘贴合 + 交互式拖动收起键盘 + 原生全屏右滑返回。
struct ChatConversationView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    let target: ChatTarget

    @State private var draftText = ""
    @State private var replyToMessage: WireMessage?
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var pendingAttachments: [ParsedInlineAttachment] = []
    @State private var uploadingImage = false
    @State private var showingRoomSettings = false
    @State private var showingBotModel = false
    @State private var previewImagePath: String?
    @State private var rawMessageIds: Set<String> = []
    @FocusState private var composerFocused: Bool

    private var group: WireGroup? {
        guard case .group(let id) = target else { return nil }
        return store.groups.first(where: { $0.id == id })
    }

    private var bot: WireBot? {
        guard case .bot(let id) = target else { return nil }
        return store.bots.first(where: { $0.id == id })
    }

    private var threadId: String {
        group?.threadId ?? bot?.threadId ?? ""
    }

    private var groupMembers: [WireBot] {
        guard let group else { return [] }
        let map = Dictionary(uniqueKeysWithValues: store.bots.map { ($0.id, $0) })
        return group.memberIds.compactMap { map[$0] }
    }

    private var messages: [WireMessage] {
        store.displayedMessages(for: target).filter { message in
            if message.reaction != nil { return false }
            if message.kind == "digest" { return false }
            if message.kind == "text" {
                let hasText = !(message.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                let hasAtt = !(message.attachments?.isEmpty ?? true)
                return hasText || hasAtt || message.isLivePlaceholder
            }
            if message.kind == "thinking" { return true }
            if message.kind == "options" && message.card != nil { return true }
            if message.kind == "activity" && message.tool != nil { return true }
            return false
        }
    }

    private var isWorking: Bool {
        if let group { return group.isCurrentlyWorking }
        if let bot { return bot.isWorking }
        return false
    }

    private var concurrentWorkers: [WireBot] {
        guard let group else {
            return (bot?.isWorking == true) ? [bot!] : []
        }
        let activeIds = group.activeThreadSpeakerIds
        let map = Dictionary(uniqueKeysWithValues: groupMembers.map { ($0.id, $0) })
        var result: [WireBot] = activeIds.compactMap { map[$0] }
        let seen = Set(result.map(\.id))
        for member in groupMembers where !seen.contains(member.id) && (member.busy == true || member.waitingForTeammates == true) {
            result.append(member)
        }
        return result
    }

    private var mentionSuggestions: [WireBot] {
        guard group != nil, let query = AttachmentMarkup.activeMentionQuery(in: draftText) else { return [] }
        if query.isEmpty { return groupMembers }
        return groupMembers.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        GeometryReader { proxy in
            let maxBubbleWidth = max(240, proxy.size.width * 0.88 - (group != nil ? 28 : 0))
            ScrollViewReader { scrollProxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if store.hasMoreByThread[threadId] == true {
                            HStack {
                                Spacer()
                                Button {
                                    Task { await store.loadOlderMessages(threadId: threadId) }
                                } label: {
                                    if store.loadingOlderThreads.contains(threadId) {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Text("加载更早消息")
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                    }
                                }
                                .padding(.vertical, 8)
                                Spacer()
                            }
                        }

                        if messages.isEmpty {
                            emptyPlaceholder
                        }

                        ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                            let prev = index > 0 ? messages[index - 1] : nil
                            let showClusterName = group != nil
                                && !message.isUser
                                && message.kind == "text"
                                && (prev == nil || prev?.isUser == true || prev?.from?.botId != message.from?.botId)

                            messageRow(message, showSpeakerName: showClusterName, maxBubbleWidth: maxBubbleWidth)
                                .id(message.id)
                        }

                        if store.pendingThinkingThreads.contains(threadId) && !messages.contains(where: { $0.isLivePlaceholder }) {
                            thinkingBubbleRow(
                                speakerName: bot?.name,
                                text: "正在建立响应，马上回复…",
                                maxBubbleWidth: maxBubbleWidth
                            )
                            .id("pending-thinking-bubble")
                        }

                        Color.clear
                            .frame(height: 8)
                            .id("bottom-anchor")
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(GrokTheme.appBackground(scheme))
                .onChange(of: messages.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) {
                        scrollProxy.scrollTo("bottom-anchor", anchor: .bottom)
                    }
                }
                .onChange(of: store.liveRevision) { _, _ in
                    scrollProxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
                .onAppear {
                    scrollProxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 6) {
                        if !concurrentWorkers.isEmpty || isWorking {
                            concurrentWorkingBar
                        }
                        if !mentionSuggestions.isEmpty {
                            mentionPickerStrip
                        }
                        composerBar
                    }
                    .padding(.top, 6)
                    .background(
                        GrokTheme.appBackground(scheme)
                            .opacity(0.96)
                            .overlay(alignment: .top) {
                                Divider().overlay(GrokTheme.hairline(scheme))
                            }
                            .ignoresSafeArea(edges: .bottom)
                    )
                }
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                headerCapsule
            }
            if group != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        showingRoomSettings = true
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("群聊设置")
                }
            } else if bot != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        showingBotModel = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("切换模型与速度")
                }
            }
        }
        .sheet(isPresented: $showingRoomSettings) {
            if let group {
                RoomSettingsView(groupId: group.id)
            }
        }
        .sheet(isPresented: $showingBotModel) {
            if let bot {
                BotModelSheet(botId: bot.id)
            }
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { previewImagePath != nil },
                set: { if !$0 { previewImagePath = nil } }
            )
        ) {
            if let path = previewImagePath {
                FullscreenImageView(path: path)
            }
        }
        .task(id: threadId) {
            guard !threadId.isEmpty else { return }
            await store.ensureThreadLoaded(threadId: threadId)
            await store.markRead(for: target)
        }
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await handlePickedPhotos(items) }
        }
    }

    // MARK: - 顶栏居中胶囊（并发思考光环）

    private var headerCapsule: some View {
        Button {
            Haptics.light()
            if group != nil {
                showingRoomSettings = true
            } else if bot != nil {
                showingBotModel = true
            }
        } label: {
            HStack(spacing: 8) {
                if let group {
                    let activeSet = Set(group.activeThreadSpeakerIds)
                    if let custom = group.avatarUrl, !custom.isEmpty {
                        RoomAvatarView(group: group, members: groupMembers, size: 26, working: group.isCurrentlyWorking)
                    } else {
                        HStack(spacing: -6) {
                            ForEach(Array(groupMembers.prefix(3))) { member in
                                BotMascotView(
                                    bot: member,
                                    localShapeId: store.localMascotShape(for: member.id),
                                    size: 22,
                                    working: activeSet.contains(member.id)
                                )
                            }
                            if groupMembers.count > 3 {
                                Text("+\(groupMembers.count - 3)")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                    .frame(width: 22, height: 22)
                                    .background(GrokTheme.raisedSurface(scheme))
                                    .clipShape(Circle())
                            }
                        }
                    }
                    Text(group.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                        .lineLimit(1)
                } else if let bot {
                    BotMascotView(
                        bot: bot,
                        localShapeId: store.localMascotShape(for: bot.id),
                        size: 24,
                        working: bot.isWorking
                    )
                    VStack(alignment: .leading, spacing: 0.5) {
                        Text(bot.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                            .lineLimit(1)
                        HStack(spacing: 3) {
                            Text(store.displayModelBadge(for: bot))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        }
                    }
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(GrokTheme.raisedSurface(scheme).opacity(0.88))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 空态提示

    private var emptyPlaceholder: some View {
        VStack(spacing: 12) {
            if let group {
                RoomAvatarView(group: group, members: groupMembers, size: 68)
                Text(group.name)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Text(groupEmptyHint(group))
                    .font(.system(size: 14))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            } else if let bot {
                BotMascotView(bot: bot, size: 64)
                Text(bot.name)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                if let desc = bot.description, !desc.isEmpty {
                    Text(desc)
                        .font(.system(size: 14))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }

    private func groupEmptyHint(_ group: WireGroup) -> String {
        switch group.defaultResponder.kind {
        case "everyone":
            return "所有成员都会并行看到每条消息，并自主决定是否回复；@ 某人可明确点名回复。"
        case "mentions":
            return "仅回复被 @ 提及的成员；可一次 @ 多位成员并发工作。"
        case "member":
            let lead = groupMembers.first(where: { $0.id == group.defaultResponder.botId })?.name ?? "默认成员"
            return "默认由 \(lead) 回复，@ 其他人可切换或并发协作。"
        default:
            return "发送消息即可开始协作。"
        }
    }

    // MARK: - 消息行渲染

    @ViewBuilder
    private func messageRow(_ message: WireMessage, showSpeakerName: Bool, maxBubbleWidth: CGFloat) -> some View {
        if message.kind == "thinking" {
            thinkingBubbleRow(
                speakerName: message.from?.name,
                text: message.text ?? "正在思考…",
                maxBubbleWidth: maxBubbleWidth
            )
        } else if message.kind == "options", let card = message.card {
            ApprovalCardView(threadId: threadId, message: message, card: card)
                .frame(maxWidth: maxBubbleWidth, alignment: .leading)
        } else if message.kind == "activity", let tool = message.tool {
            ToolActivityRowView(message: message, tool: tool)
        } else {
            let parsed = AttachmentMarkup.split(message.text ?? "")
            let showRaw = rawMessageIds.contains(message.id)
            let quoted = message.replyToId.flatMap { rid in messages.first(where: { $0.id == rid }) }
            let speakerBot = message.from.flatMap { speaker in store.bots.first(where: { $0.id == speaker.botId }) }

            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                if showSpeakerName, let name = message.from?.name {
                    Text(name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .padding(.leading, 32)
                }

                HStack(alignment: .bottom, spacing: 7) {
                    if message.isUser {
                        Spacer(minLength: 32)
                    } else if group != nil {
                        if let speakerBot {
                            BotMascotView(bot: speakerBot, localShapeId: store.localMascotShape(for: speakerBot.id), size: 22)
                        } else if let from = message.from {
                            BotMascotView(name: from.name, colorName: from.color, size: 22)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        if let quoted {
                            quoteBanner(quoted, insideUserBubble: message.isUser)
                        }

                        // 消息内联上传的图片 + 服务端附带图片
                        let imagePaths = parsed.images.map(\.path) + (message.attachments?.filter { $0.kind == "image" }.map(\.path) ?? [])
                        if !imagePaths.isEmpty {
                            VStack(spacing: 6) {
                                ForEach(imagePaths, id: \.self) { path in
                                    Button {
                                        previewImagePath = path
                                    } label: {
                                        AuthenticatedImageView(path: path, contentMode: .fill) {
                                            RoundedRectangle(cornerRadius: 12)
                                                .fill(GrokTheme.raisedSurface(scheme))
                                                .frame(height: 150)
                                                .overlay(ProgressView())
                                        }
                                        .frame(maxWidth: 240, maxHeight: 220)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // 语音条附件
                        if let audioList = message.attachments?.filter({ $0.kind == "audio" }), !audioList.isEmpty {
                            ForEach(audioList) { note in
                                Button {
                                    Task { await store.playAttachmentAudio(path: note.path, messageId: message.id) }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: store.speakingMessageId == message.id ? "stop.circle.fill" : "play.circle.fill")
                                            .font(.system(size: 20))
                                        Text(store.speakingMessageId == message.id ? "正在播放语音…" : "播放语音条")
                                            .font(.system(size: 14, weight: .medium))
                                        if let ms = note.durationMs {
                                            Text("\(max(1, Int(ms / 1000)))s")
                                                .font(.system(size: 12))
                                                .opacity(0.7)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(GrokTheme.accent.opacity(0.14))
                                    .foregroundStyle(GrokTheme.accent)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // 文件芯片
                        let fileNames = parsed.files.map(\.name) + (message.attachments?.filter { $0.kind == "file" }.compactMap(\.name) ?? [])
                        if !fileNames.isEmpty {
                            ForEach(fileNames, id: \.self) { fileName in
                                HStack(spacing: 6) {
                                    Image(systemName: "doc.fill")
                                        .font(.system(size: 13))
                                    Text(fileName)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(message.isUser ? Color.white.opacity(0.15) : GrokTheme.raisedSurface(scheme))
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                        }

                        // 正文内容（支持原生 Markdown 与查看原文切换）
                        if !parsed.displayText.isEmpty {
                            if showRaw {
                                Text(parsed.displayText)
                                    .font(.system(size: 13.5, design: .monospaced))
                                    .foregroundStyle(message.isUser ? Color.white : GrokTheme.primaryInk(scheme))
                                    .textSelection(.enabled)
                            } else {
                                MarkdownContentView(text: parsed.displayText, isUser: message.isUser)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(message.isUser ? GrokTheme.userBubble(scheme) : GrokTheme.cardSurface(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 19, style: .continuous)
                            .stroke(
                                message.isUser ? Color.clear : GrokTheme.hairline(scheme),
                                lineWidth: 0.6
                            )
                    )
                    .frame(maxWidth: maxBubbleWidth, alignment: message.isUser ? .trailing : .leading)
                    .contextMenu {
                        if !message.isLivePlaceholder && !message.isOptimistic {
                            Button {
                                replyToMessage = message
                                composerFocused = true
                            } label: {
                                Label("回复", systemImage: "arrowshape.turn.up.left")
                            }

                            if !parsed.displayText.isEmpty {
                                Button {
                                    UIPasteboard.general.string = parsed.displayText
                                    Haptics.light()
                                } label: {
                                    Label("复制全文", systemImage: "doc.on.doc")
                                }
                            }

                            if !message.isUser && !parsed.displayText.isEmpty {
                                Button {
                                    Task {
                                        await store.toggleSpeak(
                                            messageId: message.id,
                                            text: parsed.displayText,
                                            botId: speakerBot?.id,
                                            voiceId: speakerBot?.voice
                                        )
                                    }
                                } label: {
                                    Label(
                                        store.speakingMessageId == message.id ? "停止朗读" : "朗读回复",
                                        systemImage: store.speakingMessageId == message.id ? "stop.circle" : "speaker.wave.2"
                                    )
                                }

                                Button {
                                    if rawMessageIds.contains(message.id) {
                                        rawMessageIds.remove(message.id)
                                    } else {
                                        rawMessageIds.insert(message.id)
                                    }
                                } label: {
                                    Label(showRaw ? "恢复排版" : "查看原文", systemImage: "chevron.left.forwardslash.chevron.right")
                                }
                            }

                            Menu("快捷表态") {
                                ForEach(["👍", "👎", "❤️", "😂", "🎉", "👀"], id: \.self) { emoji in
                                    Button(emoji) {
                                        Task { await store.toggleReaction(threadId: threadId, messageId: message.id, emoji: emoji) }
                                    }
                                }
                            }
                        }
                    }

                    if !message.isUser {
                        Spacer(minLength: 8)
                    }
                }

                // 表情回应胶囊
                if let reactions = message.reactions, !reactions.isEmpty {
                    let grouped = Dictionary(grouping: reactions, by: \.emoji)
                    HStack(spacing: 6) {
                        ForEach(grouped.keys.sorted(), id: \.self) { emoji in
                            Button {
                                Task { await store.toggleReaction(threadId: threadId, messageId: message.id, emoji: emoji) }
                            } label: {
                                HStack(spacing: 3) {
                                    Text(emoji)
                                    if let count = grouped[emoji]?.count, count > 1 {
                                        Text("\(count)")
                                            .font(.system(size: 11.5, weight: .medium))
                                    }
                                }
                                .font(.system(size: 13))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(GrokTheme.raisedSurface(scheme))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, (!message.isUser && group != nil) ? 30 : 4)
                }
            }
        }
    }

    private func thinkingBubbleRow(speakerName: String?, text: String, maxBubbleWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if group != nil, let speakerName, !speakerName.isEmpty {
                Text(speakerName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .padding(.leading, 32)
            }
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(text)
                    .font(.system(size: 13.5))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .lineLimit(2)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(GrokTheme.cardSurface(scheme).opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(GrokTheme.hairline(scheme), lineWidth: 0.6)
            )
            .frame(maxWidth: maxBubbleWidth, alignment: .leading)
        }
    }

    private func quoteBanner(_ quoted: WireMessage, insideUserBubble: Bool) -> some View {
        let sender = quoted.isUser ? "你" : (quoted.from?.name ?? bot?.name ?? "Bot")
        let snippet = AttachmentMarkup.split(quoted.text ?? "").displayText
        return HStack(spacing: 6) {
            Capsule()
                .fill(insideUserBubble ? Color.white.opacity(0.6) : GrokTheme.accent)
                .frame(width: 2.5)
            VStack(alignment: .leading, spacing: 2) {
                Text(sender)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(insideUserBubble ? Color.white.opacity(0.85) : GrokTheme.accent)
                Text(snippet.isEmpty ? "（附件消息）" : snippet)
                    .font(.system(size: 12))
                    .foregroundStyle(insideUserBubble ? Color.white.opacity(0.75) : GrokTheme.secondaryInk(scheme))
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .background(insideUserBubble ? Color.white.opacity(0.12) : GrokTheme.raisedSurface(scheme).opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - 底部并发工作汇总条

    private var concurrentWorkingBar: some View {
        let summary: String = {
            if concurrentWorkers.isEmpty {
                return "团队正在工作…"
            }
            if concurrentWorkers.count == 1 {
                return "\(concurrentWorkers[0].name) 正在工作…"
            }
            if concurrentWorkers.count == 2 {
                return "\(concurrentWorkers[0].name)、\(concurrentWorkers[1].name) 正在并发工作…"
            }
            let rest = concurrentWorkers.count - 2
            return "\(concurrentWorkers[0].name)、\(concurrentWorkers[1].name) 和另外 \(rest) 个正在并发工作…"
        }()

        return HStack(spacing: 8) {
            HStack(spacing: -6) {
                ForEach(Array(concurrentWorkers.prefix(3))) { worker in
                    BotMascotView(bot: worker, size: 20, working: true)
                }
            }
            Text(summary)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }

    // MARK: - @提及候选条

    private var mentionPickerStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(mentionSuggestions) { member in
                    Button {
                        Haptics.light()
                        draftText = AttachmentMarkup.replaceActiveMention(in: draftText, with: member.name)
                    } label: {
                        HStack(spacing: 6) {
                            BotMascotView(bot: member, size: 18)
                            Text(member.name)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(GrokTheme.primaryInk(scheme))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(GrokTheme.raisedSurface(scheme))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.vertical, 2)
    }

    // MARK: - 原生贴合键盘输入框

    private var composerBar: some View {
        VStack(spacing: 6) {
            if let replyToMessage {
                HStack(spacing: 8) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(GrokTheme.accent)
                    Text("回复 \(replyToMessage.isUser ? "自己" : (replyToMessage.from?.name ?? bot?.name ?? ""))：\(AttachmentMarkup.split(replyToMessage.text ?? "").displayText)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        self.replyToMessage = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
            }

            if !pendingAttachments.isEmpty || uploadingImage {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pendingAttachments) { item in
                            HStack(spacing: 5) {
                                Image(systemName: item.kind == "image" ? "photo.fill" : "doc.fill")
                                    .font(.system(size: 12))
                                Text(item.name)
                                    .font(.system(size: 12))
                                    .lineLimit(1)
                                Button {
                                    pendingAttachments.removeAll { $0.id == item.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 13))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(GrokTheme.raisedSurface(scheme))
                            .clipShape(Capsule())
                        }
                        if uploadingImage {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 4, matching: .images) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                }
                .padding(.bottom, 4)

                TextField(
                    group.map { "给 \($0.name) 发消息" } ?? bot.map { "给 \($0.name) 发消息" } ?? "输入消息…",
                    text: $draftText,
                    axis: .vertical
                )
                .focused($composerFocused)
                .lineLimit(1...6)
                .font(.system(size: 15.5))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(GrokTheme.cardSurface(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(GrokTheme.hairline(scheme), lineWidth: 0.75)
                )

                let canSend = !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingAttachments.isEmpty
                if isWorking && !canSend {
                    Button {
                        Task { await store.stopWorking(for: target) }
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(.red)
                    }
                    .padding(.bottom, 2)
                    .accessibilityLabel("停止生成")
                } else {
                    Button {
                        Task { await sendCurrentDraft() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(canSend ? GrokTheme.primaryInk(scheme) : GrokTheme.tertiaryInk(scheme))
                    }
                    .disabled(!canSend || uploadingImage)
                    .padding(.bottom, 2)
                    .accessibilityLabel("发送")
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    private func sendCurrentDraft() async {
        let textToSend = draftText
        let attachmentsToSend = pendingAttachments
        let replyId = replyToMessage?.id

        var mentionedIds: [String] = []
        if group != nil {
            for member in groupMembers where textToSend.contains("@\(member.name)") {
                mentionedIds.append(member.id)
            }
        }

        draftText = ""
        pendingAttachments = []
        replyToMessage = nil

        await store.sendMessage(
            to: target,
            text: textToSend,
            attachments: attachmentsToSend,
            replyToId: replyId,
            mentions: mentionedIds
        )
    }

    private func handlePickedPhotos(_ items: [PhotosPickerItem]) async {
        uploadingImage = true
        defer {
            uploadingImage = false
            selectedPhotoItems = []
        }
        for item in items {
            guard let rawData = try? await item.loadTransferable(type: Data.self) else { continue }
            let jpegData: Data
            if let uiImage = UIImage(data: rawData), let compressed = uiImage.jpegData(compressionQuality: 0.82) {
                jpegData = compressed
            } else {
                jpegData = rawData
            }
            if let uploaded = try? await store.uploadImageData(jpegData, mime: "image/jpeg") {
                pendingAttachments.append(
                    ParsedInlineAttachment(
                        kind: "image",
                        path: uploaded.path,
                        name: uploaded.name ?? "photo.jpg"
                    )
                )
            }
        }
    }
}
