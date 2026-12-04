import PhotosUI
import SwiftUI
import UIKit
import OpenMausBotCore

/// 单聊与多人群聊统一原生聊天视图（1:1 像素级对标原版 Grok Bot 与电脑版工作态）：
/// - 顶部液态毛玻璃三件套悬浮顶栏（左返回+其他会话未读黑圆角标 / 中群头像与标题胶囊 / 右 `···` 按钮），支持全屏左缘右滑返回；
/// - 消息间居中时间分隔行（`今天 上午11:24`）、无描边 `#F2F2F4` Bot 气泡与纯黑胶囊用户气泡、群聊连发收尾左下角有机小头像；
/// - 居中清雅跨 Bot 协作行（`发消息给 [小吉祥物] 队友`）；
/// - 历史命令步骤自动归拢为单行折叠胶囊（`✓ 已执行 N 步操作 ⌄`），系统通知/自动审批噪音自动过滤，点开才展开命令清单；
/// - Bot 工作中在消息流末尾直接展示旋转打转的小 Bot 吉祥物 + 趣味中文状态词（`正在琢磨 ⌄` / `正在一点点推进 ⌄`），点击小框展开实时命令；
/// - 底部一体化大圆角液态毛玻璃悬浮胶囊输入栏（内嵌 `+` 选图与原生语音听写麦克风，有文字无缝变形发送键）。
/// 单条消息的预计算不可变渲染快照（单次 O(N) 算完时间分隔、连发聚拢、引用摘要与附件拆分，避免滚屏与打字时反复全量计算）。
private struct PrecomputedMessageItem: Equatable {
    let message: WireMessage
    let showTimeDivider: Bool
    let timeDividerText: String?
    let showSpeakerName: Bool
    let showSpeakerAvatar: Bool
    let speakerBot: WireBot?
    let speakerLocalShape: String?
    let quotedSender: String?
    let quotedSnippet: String?
    let displayText: String
    let imagePaths: [String]
    let audioList: [WireAttachment]
    let fileNames: [String]
    let handoff: HandoffTarget?
    let isShortUserPill: Bool
    let isGroup: Bool
}

private enum ChatRenderEntry: Identifiable, Equatable {
    case message(PrecomputedMessageItem)
    case activityRun(id: String, steps: [WireMessage], thinking: [String], at: Double)

    var id: String {
        switch self {
        case .message(let item): return item.message.id
        case .activityRun(let id, _, _, _): return id
        }
    }

    var at: Double {
        switch self {
        case .message(let item): return item.message.at
        case .activityRun(_, _, _, let at): return at
        }
    }
}

private struct ChatFeedSnapshot: Equatable {
    let entries: [ChatRenderEntry]
    let tailSteps: [WireMessage]
    let tailThinking: [String]
    let hasLiveStreamingText: Bool
    let savedTextIds: [String]
    let savedBotTextIds: Set<String>

    static let empty = ChatFeedSnapshot(
        entries: [],
        tailSteps: [],
        tailThinking: [],
        hasLiveStreamingText: false,
        savedTextIds: [],
        savedBotTextIds: []
    )
}

private struct FeedBuildKey: Equatable {
    let threadId: String
    let threadRevision: Int
    let savedCount: Int
    let shouldShowWorking: Bool
    let memberIds: [String]
    let isGroup: Bool
}

struct ChatConversationView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    let target: ChatTarget

    @State private var draftText = ""
    @State private var replyToMessage: WireMessage?
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var pendingAttachments: [ParsedInlineAttachment] = []
    @State private var uploadingImage = false
    @State private var showingRoomSettings = false
    @State private var showingBotModel = false
    @State private var showingBotComputer = false
    @State private var previewImagePath: String?
    @State private var previewInlineImage: UIImage?
    @State private var rawMessageIds: Set<String> = []
    @State private var dictation = SpeechDictationController()
    @State private var isPinnedToBottom = true
    @State private var unreadBelowCount = 0
    @State private var suppressUnpinUntil: Date = .distantPast
    @State private var seenTextMessageIds: Set<String> = []
    @State private var forceScrollToken = 0
    @State private var feedSnapshot: ChatFeedSnapshot = .empty
    @State private var lastAutoScrollTime: Date = .distantPast
    @FocusState private var composerFocused: Bool

    private var pendingQueued: [PendingQueuedMessage] {
        store.pendingQueuedByThread[threadId] ?? []
    }

    private var failedSends: [FailedSendItem] {
        store.failedSendsByThread[threadId] ?? []
    }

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

    private var otherUnreadCount: Int {
        store.otherUnreadCount(excluding: target)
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

    private var shouldShowWorkingStatusRow: Bool {
        !concurrentWorkers.isEmpty || isWorking || store.pendingThinkingThreads.contains(threadId)
    }

    private var currentThreadRevision: Int {
        store.threadRevision(for: threadId)
    }

    private var feedBuildKey: FeedBuildKey {
        FeedBuildKey(
            threadId: threadId,
            threadRevision: currentThreadRevision,
            savedCount: store.messagesByThread[threadId]?.count ?? 0,
            shouldShowWorking: shouldShowWorkingStatusRow,
            memberIds: group?.memberIds ?? [],
            isGroup: group != nil
        )
    }

    /// 单次 O(N) 构建预计算渲染快照（仅在当前会话消息或工作状态真正变动时触发，输入框打字与其他群发言零开销）。
    private func buildFeedSnapshot() -> ChatFeedSnapshot {
        let allDisplayed = store.displayedMessages(for: target)
        let filtered: [WireMessage] = allDisplayed.filter { message in
            if message.reaction != nil { return false }
            if message.kind == "digest" { return false }
            if message.kind == "text" {
                let hasText = !(message.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                let hasAtt = !(message.attachments?.isEmpty ?? true)
                return hasText || hasAtt
            }
            if message.kind == "thinking" { return true }
            if message.kind == "options" && message.card != nil { return true }
            if message.kind == "activity" && message.tool != nil { return true }
            if message.kind == "screen" && (message.hasImage == true || !(message.png?.isEmpty ?? true)) { return true }
            return false
        }

        // O(1) 查找表，彻底消灭循环内 O(N²) 查找
        let msgById = Dictionary(filtered.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let botById = Dictionary(store.bots.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let isGroupChat = group != nil
        let fallbackBotName = bot?.name ?? "Bot"

        enum RawItem {
            case message(WireMessage, HandoffTarget?)
            case activityRun(id: String, steps: [WireMessage], thinking: [String], at: Double)

            var at: Double {
                switch self {
                case .message(let msg, _): return msg.at
                case .activityRun(_, _, _, let at): return at
                }
            }
            var wireMessage: WireMessage? {
                if case .message(let msg, _) = self { return msg }
                return nil
            }
        }

        var rawItems: [RawItem] = []
        rawItems.reserveCapacity(filtered.count)
        var runSteps: [WireMessage] = []
        var runThinking: [String] = []
        var runStartAt: Double = 0
        var runAnchorId = ""
        var hasLiveText = false
        var savedTextIds: [String] = []
        var savedBotTextIds: Set<String> = []

        func flushBufferedRun() {
            let visibleSteps = runSteps.filter { msg in
                guard let tool = msg.tool else { return false }
                return !ActivityHelpers.isSystemNoise(tool)
            }
            let nonEmptyThinking = runThinking.filter { !$0.isEmpty }
            if !visibleSteps.isEmpty || !nonEmptyThinking.isEmpty {
                rawItems.append(.activityRun(
                    id: "run-\(runAnchorId)",
                    steps: runSteps,
                    thinking: nonEmptyThinking,
                    at: runStartAt
                ))
            }
            runSteps.removeAll(keepingCapacity: true)
            runThinking.removeAll(keepingCapacity: true)
            runStartAt = 0
            runAnchorId = ""
        }

        for msg in filtered {
            if msg.isLivePlaceholder && !(msg.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                hasLiveText = true
            }
            if msg.kind == "text" && !msg.isLivePlaceholder {
                savedTextIds.append(msg.id)
                if !msg.isUser {
                    savedBotTextIds.insert(msg.id)
                }
            }

            if msg.kind == "activity", let tool = msg.tool {
                if let handoff = ActivityHelpers.resolveHandoff(message: msg, tool: tool, bots: store.bots) {
                    flushBufferedRun()
                    rawItems.append(.message(msg, handoff))
                } else {
                    if runAnchorId.isEmpty {
                        runAnchorId = msg.id
                        runStartAt = msg.at
                    }
                    runSteps.append(msg)
                }
            } else if msg.kind == "thinking" {
                let trimmed = (msg.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    if runAnchorId.isEmpty {
                        runAnchorId = msg.id
                        runStartAt = msg.at
                    }
                    runThinking.append(trimmed)
                }
            } else {
                flushBufferedRun()
                rawItems.append(.message(msg, nil))
            }
        }

        let tailSteps: [WireMessage]
        let tailThinking: [String]
        if shouldShowWorkingStatusRow {
            tailSteps = runSteps
            tailThinking = runThinking.filter { !$0.isEmpty }
        } else {
            flushBufferedRun()
            tailSteps = []
            tailThinking = []
        }

        var entries: [ChatRenderEntry] = []
        entries.reserveCapacity(rawItems.count)

        for index in rawItems.indices {
            switch rawItems[index] {
            case .activityRun(let id, let steps, let thinking, let at):
                entries.append(.activityRun(id: id, steps: steps, thinking: thinking, at: at))

            case .message(let message, let handoff):
                let prevRaw: RawItem? = index > 0 ? rawItems[index - 1] : nil
                let nextRaw: RawItem? = index + 1 < rawItems.count ? rawItems[index + 1] : nil
                let prevMsg = prevRaw?.wireMessage
                let nextMsg = nextRaw?.wireMessage

                let showTimeDivider = shouldShowTimestampDivider(prevAt: prevRaw?.at, current: message)
                let timeDividerText = showTimeDivider ? ChatTimestampFormatter.format(epochMs: message.at) : nil

                let isSamePrevSpeaker = !showTimeDivider
                    && prevMsg != nil
                    && prevMsg?.isUser == false
                    && prevMsg?.kind == "text"
                    && prevMsg?.from?.botId == message.from?.botId

                let nextShowsTimeDivider = nextMsg.map { shouldShowTimestampDivider(prevAt: message.at, current: $0) } ?? false
                let isSameNextSpeaker = !nextShowsTimeDivider
                    && nextMsg != nil
                    && nextMsg?.isUser == false
                    && nextMsg?.kind == "text"
                    && nextMsg?.from?.botId == message.from?.botId

                let showSpeakerName = isGroupChat && !message.isUser && message.kind == "text" && !isSamePrevSpeaker
                let showSpeakerAvatar = isGroupChat && !message.isUser && message.kind == "text" && !isSameNextSpeaker

                let speakerBot = message.from.flatMap { botById[$0.botId] }
                let speakerShape = speakerBot.flatMap { store.localMascotShape(for: $0.id) }

                let quotedMsg = message.replyToId.flatMap { msgById[$0] }
                let quotedSender = quotedMsg.map { $0.isUser ? "你" : ($0.from?.name ?? fallbackBotName) }
                let quotedSnippet = quotedMsg.map { MarkdownRenderCache.splitAttachments(for: $0.text ?? "").displayText }

                let parsed = MarkdownRenderCache.splitAttachments(for: message.text ?? "")
                let imagePaths = parsed.images.map(\.path) + (message.attachments?.filter { $0.kind == "image" }.map(\.path) ?? [])
                let audioList = message.attachments?.filter { $0.kind == "audio" } ?? []
                let fileNames = parsed.files.map(\.name) + (message.attachments?.filter { $0.kind == "file" }.compactMap(\.name) ?? [])

                let isShortUserPill = message.isUser
                    && quotedMsg == nil
                    && imagePaths.isEmpty
                    && audioList.isEmpty
                    && fileNames.isEmpty
                    && !parsed.displayText.contains("\n")
                    && parsed.displayText.count <= 18

                entries.append(.message(PrecomputedMessageItem(
                    message: message,
                    showTimeDivider: showTimeDivider,
                    timeDividerText: timeDividerText,
                    showSpeakerName: showSpeakerName,
                    showSpeakerAvatar: showSpeakerAvatar,
                    speakerBot: speakerBot,
                    speakerLocalShape: speakerShape,
                    quotedSender: quotedSender,
                    quotedSnippet: quotedSnippet,
                    displayText: parsed.displayText,
                    imagePaths: imagePaths,
                    audioList: audioList,
                    fileNames: fileNames,
                    handoff: handoff,
                    isShortUserPill: isShortUserPill,
                    isGroup: isGroupChat
                )))
            }
        }

        return ChatFeedSnapshot(
            entries: entries,
            tailSteps: tailSteps,
            tailThinking: tailThinking,
            hasLiveStreamingText: hasLiveText,
            savedTextIds: savedTextIds,
            savedBotTextIds: savedBotTextIds
        )
    }

    private func refreshFeedSnapshot() {
        let next = buildFeedSnapshot()
        if next != feedSnapshot {
            feedSnapshot = next
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let maxBubbleWidth = max(236, proxy.size.width * 0.85 - (group != nil ? 28 : 0))
            ZStack {
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            // 顶部给悬浮液态毛玻璃三件套留出固定呼吸高度
                            Color.clear.frame(height: 58)

                            if store.hasMoreByThread[threadId] == true {
                                HStack {
                                    Spacer()
                                    Button {
                                        let anchorId = feedSnapshot.entries.first?.id
                                        Task {
                                            let added = await store.loadOlderMessages(threadId: threadId)
                                            if added > 0 {
                                                refreshFeedSnapshot()
                                                if let anchorId {
                                                    // 头部插入历史消息后立刻无动画锁回原首条位置，零瞬移
                                                    try? await Task.sleep(nanoseconds: 16_000_000)
                                                    scrollProxy.scrollTo(anchorId, anchor: .top)
                                                }
                                            }
                                        }
                                    } label: {
                                        if store.loadingOlderThreads.contains(threadId) {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Text("加载更早消息")
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                                        }
                                    }
                                    .buttonStyle(.grokLiquid(cornerRadius: 999))
                                    .padding(.vertical, 6)
                                    Spacer()
                                }
                            }

                            if feedSnapshot.entries.isEmpty && !shouldShowWorkingStatusRow {
                                emptyPlaceholder
                            }

                            ForEach(feedSnapshot.entries) { entry in
                                switch entry {
                                case .activityRun(_, let steps, let thinking, _):
                                    CollapsedActivityRunView(
                                        steps: steps,
                                        thinkingNotes: thinking,
                                        leadingPadding: group != nil ? 28 : 2
                                    )
                                    .id(entry.id)

                                case .message(let item):
                                    ChatMessageRowView(
                                        item: item,
                                        threadId: threadId,
                                        maxBubbleWidth: maxBubbleWidth,
                                        showRaw: rawMessageIds.contains(item.message.id),
                                        isSpeaking: store.speakingMessageId == item.message.id,
                                        inlineScreenImage: (item.message.kind == "screen" && !(item.message.png?.isEmpty ?? true))
                                            ? store.cachedOrDecodeBase64Image(cacheKey: item.message.id, raw: item.message.png ?? "")
                                            : nil,
                                        remoteScreenPath: item.message.kind == "screen"
                                            ? store.screenMessageImagePath(threadId: threadId, messageId: item.message.id)
                                            : "",
                                        onReply: { msg in
                                            replyToMessage = msg
                                            composerFocused = true
                                        },
                                        onPreviewImagePath: { path in previewImagePath = path },
                                        onPreviewInlineImage: { img in previewInlineImage = img },
                                        onToggleSpeak: { msgId, text, botId, voiceId in
                                            Task { await store.toggleSpeak(messageId: msgId, text: text, botId: botId, voiceId: voiceId) }
                                        },
                                        onPlayAudio: { path, msgId in
                                            Task { await store.playAttachmentAudio(path: path, messageId: msgId) }
                                        },
                                        onToggleRaw: { msgId in
                                            if rawMessageIds.contains(msgId) {
                                                rawMessageIds.remove(msgId)
                                            } else {
                                                rawMessageIds.insert(msgId)
                                            }
                                        },
                                        onToggleReaction: { msgId, emoji in
                                            Task { await store.toggleReaction(threadId: threadId, messageId: msgId, emoji: emoji) }
                                        }
                                    )
                                    .equatable()
                                    .id(item.message.id)
                                }
                            }

                            if shouldShowWorkingStatusRow {
                                LiveWorkingActivityView(
                                    group: group,
                                    bot: bot,
                                    groupMembers: groupMembers,
                                    workers: concurrentWorkers,
                                    liveSteps: feedSnapshot.tailSteps,
                                    liveThinking: feedSnapshot.tailThinking,
                                    hasLiveStreamingText: feedSnapshot.hasLiveStreamingText,
                                    leadingPadding: group != nil ? 28 : 2
                                )
                                .id("live-working-box")
                            }

                            if !failedSends.isEmpty {
                                ForEach(failedSends) { failed in
                                    failedSendBubbleRow(failed, maxBubbleWidth: maxBubbleWidth)
                                        .id("failed-\(failed.id)")
                                }
                            }

                            // 轻量底部哨兵：仅在进出屏幕边界瞬间触发一次，滚动全程零 GeometryReader/PreferenceKey 重绘开销
                            Color.clear
                                .frame(height: 2)
                                .onAppear {
                                    isPinnedToBottom = true
                                    if unreadBelowCount != 0 { unreadBelowCount = 0 }
                                }
                                .onDisappear {
                                    if Date() >= suppressUnpinUntil {
                                        isPinnedToBottom = false
                                    }
                                }
                                .id("bottom-anchor")

                            // 固定底部呼吸空间（替代动态 safeAreaInset，彻底消灭悬浮钮显隐引发的滚动区跳动瞬移）
                            Color.clear.frame(height: 86)
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, 14)
                    }
                    .defaultScrollAnchor(.bottom)
                    .scrollDismissesKeyboard(.interactively)
                    .background(GrokTheme.appBackground(scheme).ignoresSafeArea())
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 6)
                            .onChanged { value in
                                // 手指主动上翻看历史长文时毫秒级解除贴底，绝不抢拉
                                if value.translation.height > 10 {
                                    suppressUnpinUntil = .distantPast
                                    if isPinnedToBottom {
                                        isPinnedToBottom = false
                                    }
                                }
                            }
                    )
                    .onChange(of: feedBuildKey) { _, _ in
                        refreshFeedSnapshot()
                    }
                    .onChange(of: feedSnapshot.savedTextIds) { _, newIds in
                        let currentIdSet = Set(newIds)
                        if !seenTextMessageIds.isEmpty {
                            let newlyArrivedBotCount = feedSnapshot.savedBotTextIds.subtracting(seenTextMessageIds).count
                            if newlyArrivedBotCount > 0 && !isPinnedToBottom {
                                unreadBelowCount += newlyArrivedBotCount
                            }
                        }
                        seenTextMessageIds = currentIdSet

                        if isPinnedToBottom {
                            scrollToBottomThrottled(scrollProxy, animated: true)
                        }
                    }
                    .onChange(of: shouldShowWorkingStatusRow) { _, working in
                        if working && isPinnedToBottom {
                            scrollToBottomThrottled(scrollProxy, animated: true)
                        }
                    }
                    .onChange(of: currentThreadRevision) { _, _ in
                        // 仅监听当前会话修订号 + 120ms 节流贴底，后台其他群发言零干扰
                        if isPinnedToBottom && feedSnapshot.hasLiveStreamingText {
                            scrollToBottomThrottled(scrollProxy, animated: false)
                        }
                    }
                    .onChange(of: forceScrollToken) { _, _ in
                        isPinnedToBottom = true
                        unreadBelowCount = 0
                        suppressUnpinUntil = Date().addingTimeInterval(0.45)
                        withAnimation(.easeOut(duration: 0.24)) {
                            scrollProxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                    }
                    .onAppear {
                        refreshFeedSnapshot()
                        seenTextMessageIds = Set(feedSnapshot.savedTextIds)
                        suppressUnpinUntil = Date().addingTimeInterval(0.45)
                    }
                }

                // 顶/底独立悬浮层（不参与 ScrollView 自身 frame 与 safeAreaInset 高度计算，绝不引发滚屏抖动）
                VStack(spacing: 0) {
                    VStack(spacing: 6) {
                        topFloatingHeaderBar
                        if let err = store.bannerError, !err.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.orange)
                                Text(err)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                                    .lineLimit(2)
                                Spacer()
                                Button {
                                    store.bannerError = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 15))
                                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                                }
                                .buttonStyle(.grokLiquid(cornerRadius: 999))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .grokFloatingGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous), shadowRadius: 8, shadowY: 2)
                            .padding(.horizontal, 16)
                        }
                    }

                    Spacer(minLength: 0)

                    VStack(spacing: 10) {
                        if !isPinnedToBottom {
                            HStack {
                                Spacer()
                                scrollToBottomButton
                            }
                            .padding(.horizontal, 16)
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                        }
                        bottomFloatingComposerArea
                    }
                    .animation(.spring(duration: 0.22), value: isPinnedToBottom)
                    .animation(.spring(duration: 0.22), value: unreadBelowCount)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(InteractivePopGestureEnabler())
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
        .sheet(isPresented: $showingBotComputer) {
            if let bot {
                BotComputerSheet(botId: bot.id, initialTab: .screen)
            } else {
                BotComputerSheet(botId: groupMembers.first?.id, initialTab: .fleet)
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
        .fullScreenCover(
            isPresented: Binding(
                get: { previewInlineImage != nil },
                set: { if !$0 { previewInlineImage = nil } }
            )
        ) {
            if let img = previewInlineImage {
                LocalImageFullscreenViewer(image: img, title: "屏幕快照")
            }
        }
        .task(id: threadId) {
            guard !threadId.isEmpty else { return }
            isPinnedToBottom = true
            unreadBelowCount = 0
            seenTextMessageIds = []
            suppressUnpinUntil = Date().addingTimeInterval(0.6)
            refreshFeedSnapshot()
            await store.ensureThreadLoaded(threadId: threadId)
            refreshFeedSnapshot()
            await store.markRead(for: target)
        }
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await handlePickedPhotos(items) }
        }
        .onDisappear {
            if dictation.isRecording {
                dictation.stop()
            }
        }
    }

    private func scrollToBottomThrottled(_ scrollProxy: ScrollViewProxy, animated: Bool) {
        let now = Date()
        if !animated && now.timeIntervalSince(lastAutoScrollTime) < 0.12 {
            return
        }
        lastAutoScrollTime = now
        if animated {
            withAnimation(.easeOut(duration: 0.18)) {
                scrollProxy.scrollTo("bottom-anchor", anchor: .bottom)
            }
        } else {
            scrollProxy.scrollTo("bottom-anchor", anchor: .bottom)
        }
    }

    // MARK: - 顶部悬浮液态毛玻璃三件套

    private var topFloatingHeaderBar: some View {
        ZStack {
            HStack(spacing: 8) {
                backFloatingButton
                Spacer()
                computerFloatingButton
                trailingFloatingButton
            }

            centerHeaderCapsule
                .padding(.horizontal, max(otherUnreadCount > 0 ? 92 : 56, 98))
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 12)
        .background(
            LinearGradient(
                colors: [
                    GrokTheme.appBackground(scheme).opacity(0.94),
                    GrokTheme.appBackground(scheme).opacity(0.62),
                    GrokTheme.appBackground(scheme).opacity(0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        )
    }

    private var backFloatingButton: some View {
        GrokLiquidButton(pressScale: 1.08, maxStretch: 0.30, maxShift: 11) {
            dismiss()
        } label: {
            if otherUnreadCount > 0 {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                    Text(otherUnreadCount > 99 ? "99+" : "\(otherUnreadCount)")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(scheme == .dark ? Color(hex: 0x111318) : Color.white)
                        .padding(.horizontal, otherUnreadCount >= 10 ? 6 : 0)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(scheme == .dark ? Color.white : Color(hex: 0x111318))
                        .clipShape(Capsule())
                }
                .padding(.leading, 12)
                .padding(.trailing, 10)
                .frame(height: 44)
                .grokFloatingGlass(in: Capsule(), variant: .clear, shadowRadius: 10, shadowY: 3)
            } else {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17.5, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .frame(width: 44, height: 44)
                    .grokFloatingGlass(in: Circle(), variant: .clear, shadowRadius: 10, shadowY: 3)
            }
        }
        .accessibilityLabel("返回")
    }

    private var centerHeaderCapsule: some View {
        GrokLiquidButton(pressScale: 1.06, maxStretch: 0.24, maxShift: 9) {
            if group != nil {
                showingRoomSettings = true
            } else if bot != nil {
                showingBotModel = true
            }
        } label: {
            HStack(spacing: 7) {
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
                                    size: 24,
                                    working: activeSet.contains(member.id)
                                )
                            }
                        }
                        if groupMembers.count > 3 {
                            Text("+\(groupMembers.count - 3)")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                                .padding(.leading, -2)
                        }
                    }
                    Text(group.name)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                        .lineLimit(1)
                } else if let bot {
                    BotMascotView(
                        bot: bot,
                        localShapeId: store.localMascotShape(for: bot.id),
                        size: 25,
                        working: bot.isWorking
                    )
                    VStack(alignment: .leading, spacing: 0.5) {
                        Text(bot.name)
                            .font(.system(size: 14.5, weight: .semibold))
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
            .padding(.horizontal, 14)
            .frame(height: 44)
            .grokFloatingGlass(in: Capsule(), shadowRadius: 10, shadowY: 3)
        }
    }

    private var computerFloatingButton: some View {
        GrokLiquidButton(pressScale: 1.09, maxStretch: 0.30, maxShift: 11) {
            showingBotComputer = true
        } label: {
            Image(systemName: "desktopcomputer")
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(GrokTheme.primaryInk(scheme))
                .frame(width: 40, height: 40)
                .grokFloatingGlass(in: Circle(), variant: .clear, shadowRadius: 10, shadowY: 3)
        }
        .accessibilityLabel(group != nil ? "云电脑与工作位置总览" : "Bot 屏幕与工作位置")
    }

    private var trailingFloatingButton: some View {
        GrokLiquidButton(pressScale: 1.09, maxStretch: 0.30, maxShift: 11) {
            if group != nil {
                showingRoomSettings = true
            } else if bot != nil {
                showingBotModel = true
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16.5, weight: .semibold))
                .foregroundStyle(GrokTheme.primaryInk(scheme))
                .frame(width: 40, height: 40)
                .grokFloatingGlass(in: Circle(), variant: .clear, shadowRadius: 10, shadowY: 3)
        }
        .accessibilityLabel(group != nil ? "群聊设置" : "切换模型与速度")
    }

    // MARK: - 居中时间分隔行

    private func shouldShowTimestampDivider(prevAt: Double?, current: WireMessage) -> Bool {
        guard current.at > 0 else { return false }
        guard current.kind == "text" || current.kind == "options" || current.kind == "screen" else { return false }
        guard let prevAt, prevAt > 0 else { return true }
        let prevSec = prevAt > 10_000_000_000 ? prevAt / 1000.0 : prevAt
        let currSec = current.at > 10_000_000_000 ? current.at / 1000.0 : current.at
        if currSec - prevSec >= 300 { return true }
        let prevDate = Date(timeIntervalSince1970: prevSec)
        let currDate = Date(timeIntervalSince1970: currSec)
        return !Calendar.current.isDate(prevDate, inSameDayAs: currDate)
    }

    // MARK: - 空态提示

    private var emptyPlaceholder: some View {
        VStack(spacing: 12) {
            if let group {
                RoomAvatarView(group: group, members: groupMembers, size: 72)
                Text(group.name)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Text(groupEmptyHint(group))
                    .font(.system(size: 14))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            } else if let bot {
                BotMascotView(
                    bot: bot,
                    localShapeId: store.localMascotShape(for: bot.id),
                    size: 70
                )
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

    // MARK: - 失败消息补发气泡行

    private func failedSendBubbleRow(_ item: FailedSendItem, maxBubbleWidth: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 5) {
            HStack(alignment: .center, spacing: 8) {
                Spacer(minLength: 32)
                Button {
                    Task { await store.retryFailedSend(threadId: item.threadId, sendId: item.sendId) }
                } label: {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.grokLiquid(cornerRadius: 999))
                .accessibilityLabel("重新发送")

                Text(item.text.isEmpty ? "（附件消息）" : item.text)
                    .font(.system(size: 15.5))
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 15)
                    .padding(.vertical, 10)
                    .background(GrokTheme.userBubble(scheme).opacity(0.75))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.red.opacity(0.55), lineWidth: 1)
                    )
                    .frame(maxWidth: maxBubbleWidth, alignment: .trailing)
            }

            HStack(spacing: 10) {
                Text("未送达：\(item.errorMessage)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red.opacity(0.9))
                    .lineLimit(2)
                Button("重发") {
                    Task { await store.retryFailedSend(threadId: item.threadId, sendId: item.sendId) }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(GrokTheme.accent)
                .buttonStyle(.grokLiquid(cornerRadius: 999))

                Button("编辑") {
                    if !item.text.isEmpty {
                        draftText = draftText.isEmpty ? item.text : "\(item.text)\n\(draftText)"
                    }
                    if !item.attachments.isEmpty {
                        pendingAttachments.append(contentsOf: item.attachments)
                    }
                    composerFocused = true
                    store.dismissFailedSend(threadId: item.threadId, sendId: item.sendId)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                .buttonStyle(.grokLiquid(cornerRadius: 999))

                Button("删除") {
                    store.dismissFailedSend(threadId: item.threadId, sendId: item.sendId)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                .buttonStyle(.grokLiquid(cornerRadius: 999))
            }
            .padding(.trailing, 4)
        }
    }

    // MARK: - 一键回到底部液态毛玻璃悬浮钮

    private var scrollToBottomButton: some View {
        GrokLiquidButton(pressScale: 1.09, maxStretch: 0.30, maxShift: 11) {
            forceScrollToken += 1
        } label: {
            if unreadBelowCount > 0 {
                let badge = unreadBelowCount > 99 ? "99+" : "\(unreadBelowCount)"
                HStack(spacing: 5) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(GrokTheme.accent)
                    Text("\(badge) 条新消息")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                }
                .padding(.horizontal, 13)
                .frame(height: 36)
                .grokFloatingGlass(in: Capsule(), variant: .clear, shadowRadius: 10, shadowY: 3)
            } else {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .frame(width: 38, height: 38)
                    .grokFloatingGlass(in: Circle(), variant: .clear, shadowRadius: 10, shadowY: 3)
            }
        }
        .accessibilityLabel("回到底部")
    }

    // MARK: - 底部悬浮区（无分割线渐隐托底 + 补充排队条 + 一体化大圆角胶囊输入栏）

    private var bottomFloatingComposerArea: some View {
        VStack(spacing: 8) {
            if !pendingQueued.isEmpty {
                pendingQueuedStrip
            }

            if !mentionSuggestions.isEmpty {
                mentionPickerStrip
            }

            if dictation.isRecording {
                HStack(spacing: 7) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)
                    Text("正在聆听语音，说完轻点右侧停止…")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    Spacer()
                }
                .padding(.horizontal, 18)
            } else if let speechErr = dictation.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "mic.slash")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.orange)
                    Text(speechErr)
                        .font(.system(size: 12.5))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .lineLimit(2)
                    Spacer()
                    Button {
                        dictation.errorMessage = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                    }
                    .buttonStyle(.grokLiquid(cornerRadius: 999))
                }
                .padding(.horizontal, 18)
            }

            composerCapsuleBar
        }
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(
            LinearGradient(
                colors: [
                    GrokTheme.appBackground(scheme).opacity(0),
                    GrokTheme.appBackground(scheme).opacity(0.88),
                    GrokTheme.appBackground(scheme),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        )
    }

    // MARK: - 补充消息待发队列条（Bot 发言时自动展示，支持一键插话 / 打断立刻发 / 撤回编辑）

    private var pendingQueuedStrip: some View {
        VStack(spacing: 6) {
            ForEach(Array(pendingQueued.enumerated()), id: \.element.id) { index, item in
                let isHead = index == 0
                let preview = AttachmentMarkup.split(item.text).displayText
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .center, spacing: 8) {
                        if item.steering {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(GrokTheme.accent)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.steering ? "正在插入当前对话…" : (isHead ? "已收到补充 · 待发送" : "排队第 \(index + 1) 条"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                            Text(preview.isEmpty ? "（附件消息）" : preview)
                                .font(.system(size: 13))
                                .foregroundStyle(GrokTheme.primaryInk(scheme))
                                .lineLimit(2)
                        }

                        Spacer(minLength: 4)

                        if isHead && !item.steering {
                            GrokLiquidButton(pressScale: 1.07, maxStretch: 0.24, maxShift: 7) {
                                Task { await store.steerPendingQueued(target: target, queueId: item.queueId, quiet: false) }
                            } label: {
                                Text("插话")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(GrokTheme.accent)
                                    .clipShape(Capsule())
                            }

                            if isWorking {
                                GrokLiquidButton(pressScale: 1.07, maxStretch: 0.24, maxShift: 7) {
                                    Haptics.medium()
                                    Task { await store.interruptAndSendPendingQueued(for: target) }
                                } label: {
                                    Text("打断发送")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(GrokTheme.raisedSurface(scheme))
                                        .clipShape(Capsule())
                                }
                            }
                        }

                        GrokLiquidButton(pressScale: 1.09, maxStretch: 0.26, maxShift: 6) {
                            Task {
                                if let cancelledText = await store.cancelPendingQueued(target: target, queueId: item.queueId) {
                                    let clean = AttachmentMarkup.split(cancelledText).displayText
                                    if !clean.isEmpty {
                                        draftText = draftText.isEmpty ? clean : "\(clean)\n\(draftText)"
                                        composerFocused = true
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        }
                        .accessibilityLabel("撤回并编辑")
                    }

                    if let hint = item.hint, !hint.isEmpty {
                        Text(hint)
                            .font(.system(size: 11))
                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                            .padding(.leading, 20)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .grokFloatingGlass(
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous),
                    shadowRadius: 8,
                    shadowY: 2
                )
            }
        }
        .padding(.horizontal, 16)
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
                            BotMascotView(
                                bot: member,
                                localShapeId: store.localMascotShape(for: member.id),
                                size: 18
                            )
                            Text(member.name)
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(GrokTheme.primaryInk(scheme))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .grokFloatingGlass(in: Capsule(), shadowRadius: 6, shadowY: 2)
                    }
                    .buttonStyle(.grokLiquid(cornerRadius: 999))
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - 一体化大圆角悬浮胶囊输入栏（+ 选图 / 通透输入框 / 麦克风·发送·停止三态圆钮）

    private var composerCapsuleBar: some View {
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
                    .buttonStyle(.grokLiquid(cornerRadius: 999))
                }
                .padding(.horizontal, 18)
            }

            if !pendingAttachments.isEmpty {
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
                                .buttonStyle(.grokLiquid(cornerRadius: 999))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(GrokTheme.raisedSurface(scheme))
                            .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            let canSend = !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingAttachments.isEmpty

            HStack(alignment: .bottom, spacing: 10) {
                // 内嵌左侧：34×34 圆形浅灰 `+` 选图按钮（液态按压拉成椭圆）
                PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 4, matching: .images) {
                    ZStack {
                        Circle()
                            .fill(GrokTheme.raisedSurface(scheme))
                            .frame(width: 34, height: 34)
                        if uploadingImage {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "plus")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        }
                    }
                }
                .buttonStyle(.plain)
                .grokLiquidTouch(pressScale: 1.09, maxStretch: 0.30, maxShift: 10)
                .disabled(uploadingImage)
                .accessibilityLabel("添加图片")

                // 中间：通透无框多行输入框
                TextField(
                    group.map { "给 \($0.name) 发消息" } ?? bot.map { "给 \($0.name) 发消息" } ?? "输入消息",
                    text: $draftText,
                    axis: .vertical
                )
                .focused($composerFocused)
                .lineLimit(1...5)
                .font(.system(size: 16))
                .foregroundStyle(GrokTheme.primaryInk(scheme))
                .padding(.vertical, 7)

                // 内嵌右侧：34×34 三态智能液态圆钮（录音停止 / 发送 / 停止生成 / 原生语音听写麦克风）
                if dictation.isRecording {
                    GrokLiquidButton(pressScale: 1.10, maxStretch: 0.32, maxShift: 11) {
                        dictation.stop()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 34, height: 34)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Color.white)
                                .frame(width: 11, height: 11)
                        }
                    }
                    .accessibilityLabel("停止语音输入")
                } else if canSend {
                    GrokLiquidButton(pressScale: 1.10, maxStretch: 0.32, maxShift: 11) {
                        Task { await sendCurrentDraft() }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(scheme == .dark ? Color.white : Color(hex: 0x111318))
                                .frame(width: 34, height: 34)
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(scheme == .dark ? Color(hex: 0x111318) : Color.white)
                        }
                    }
                    .disabled(uploadingImage)
                    .accessibilityLabel("发送消息")
                } else if isWorking {
                    GrokLiquidButton(pressScale: 1.10, maxStretch: 0.32, maxShift: 11) {
                        Haptics.medium()
                        Task { await store.stopWorking(for: target) }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color.red.opacity(0.14))
                                .frame(width: 34, height: 34)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Color.red)
                                .frame(width: 11, height: 11)
                        }
                    }
                    .accessibilityLabel("停止生成")
                } else {
                    GrokLiquidButton(pressScale: 1.10, maxStretch: 0.32, maxShift: 11) {
                        composerFocused = false
                        dictation.toggle(existingDraft: draftText) { spoken in
                            draftText = spoken
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(GrokTheme.raisedSurface(scheme))
                                .frame(width: 34, height: 34)
                            Image(systemName: "mic.fill")
                                .font(.system(size: 15.5, weight: .medium))
                                .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        }
                    }
                    .accessibilityLabel("语音输入")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(minHeight: 50)
            .grokFloatingGlass(
                in: RoundedRectangle(cornerRadius: 25, style: .continuous),
                variant: .regular,
                cornerRadiusHint: 25,
                shadowRadius: 14,
                shadowY: 5
            )
            .padding(.horizontal, 16)
        }
    }

    // MARK: - 发送与附件上传

    private func sendCurrentDraft() async {
        if dictation.isRecording {
            dictation.stop()
        }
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
        forceScrollToken += 1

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

/// 独立可跳过 Diff 的单条聊天消息视图（`Equatable` 隔离历史消息，滚屏与流式打字零重复重绘，图片与快照定高防跳）。
private struct ChatMessageRowView: View, Equatable {
    @Environment(\.colorScheme) private var scheme

    let item: PrecomputedMessageItem
    let threadId: String
    let maxBubbleWidth: CGFloat
    let showRaw: Bool
    let isSpeaking: Bool
    let inlineScreenImage: UIImage?
    let remoteScreenPath: String

    let onReply: (WireMessage) -> Void
    let onPreviewImagePath: (String) -> Void
    let onPreviewInlineImage: (UIImage) -> Void
    let onToggleSpeak: (String, String, String?, String?) -> Void
    let onPlayAudio: (String, String) -> Void
    let onToggleRaw: (String) -> Void
    let onToggleReaction: (String, String) -> Void

    static func == (lhs: ChatMessageRowView, rhs: ChatMessageRowView) -> Bool {
        lhs.item == rhs.item
            && lhs.threadId == rhs.threadId
            && abs(lhs.maxBubbleWidth - rhs.maxBubbleWidth) < 0.5
            && lhs.showRaw == rhs.showRaw
            && lhs.isSpeaking == rhs.isSpeaking
            && lhs.inlineScreenImage === rhs.inlineScreenImage
            && lhs.remoteScreenPath == rhs.remoteScreenPath
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if item.showTimeDivider, let dividerText = item.timeDividerText {
                Text(dividerText)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 8)
                    .padding(.bottom, 2)
            }
            contentView
        }
    }

    @ViewBuilder
    private var contentView: some View {
        let message = item.message
        if message.kind == "options", let card = message.card {
            ApprovalCardView(threadId: threadId, message: message, card: card)
                .frame(maxWidth: maxBubbleWidth, alignment: .leading)
        } else if message.kind == "screen" {
            screenSnapshotContent
        } else if message.kind == "activity",
                  let tool = message.tool,
                  let handoff = item.handoff {
            HandoffActivityRowView(message: message, tool: tool, handoff: handoff)
        } else {
            bubbleContent
        }
    }

    private var bubbleContent: some View {
        let message = item.message
        return VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
            if item.showSpeakerName, let name = message.from?.name {
                Text(name)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                    .padding(.leading, 30)
                    .padding(.top, 2)
            }

            HStack(alignment: .bottom, spacing: 8) {
                if message.isUser {
                    Spacer(minLength: 40)
                } else if item.isGroup {
                    if item.showSpeakerAvatar {
                        if let speakerBot = item.speakerBot {
                            BotMascotView(
                                bot: speakerBot,
                                localShapeId: item.speakerLocalShape,
                                size: 20
                            )
                            .padding(.bottom, 2)
                        } else if let from = message.from {
                            BotMascotView(name: from.name, colorName: from.color, size: 20)
                                .padding(.bottom, 2)
                        } else {
                            Color.clear.frame(width: 20, height: 1)
                        }
                    } else {
                        Color.clear.frame(width: 20, height: 1)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    if let quotedSender = item.quotedSender {
                        quoteBannerView(
                            sender: quotedSender,
                            snippet: item.quotedSnippet ?? "",
                            insideUserBubble: message.isUser
                        )
                    }

                    if !item.imagePaths.isEmpty {
                        let imgWidth = min(maxBubbleWidth - 30, 220)
                        VStack(spacing: 6) {
                            ForEach(item.imagePaths, id: \.self) { path in
                                Button {
                                    onPreviewImagePath(path)
                                } label: {
                                    AuthenticatedImageView(path: path, contentMode: .fill) {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(GrokTheme.raisedSurface(scheme))
                                            .overlay(ProgressView())
                                    }
                                    .frame(width: imgWidth, height: 165)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.grokLiquid(pressScale: 1.03, maxStretch: 0.10, maxShift: 5, cornerRadius: 12))
                            }
                        }
                    }

                    if !item.audioList.isEmpty {
                        ForEach(item.audioList) { note in
                            Button {
                                onPlayAudio(note.path, message.id)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: isSpeaking ? "stop.circle.fill" : "play.circle.fill")
                                        .font(.system(size: 20))
                                    Text(isSpeaking ? "正在播放语音…" : "播放语音条")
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
                            .buttonStyle(.grokLiquid(cornerRadius: 999))
                        }
                    }

                    if !item.fileNames.isEmpty {
                        ForEach(item.fileNames, id: \.self) { fileName in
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

                    if !item.displayText.isEmpty {
                        if showRaw {
                            Text(item.displayText)
                                .font(.system(size: 13.5, design: .monospaced))
                                .foregroundStyle(message.isUser ? Color.white : GrokTheme.primaryInk(scheme))
                                .textSelection(.enabled)
                        } else {
                            MarkdownContentView(text: item.displayText, isUser: message.isUser)
                                .equatable()
                        }
                    }
                }
                .padding(.horizontal, item.isShortUserPill ? 16 : 15)
                .padding(.vertical, item.isShortUserPill ? 10 : 11)
                .background(message.isUser ? GrokTheme.userBubble(scheme) : GrokTheme.cardSurface(scheme))
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: item.isShortUserPill ? 22 : 20,
                        style: .continuous
                    )
                )
                .frame(maxWidth: maxBubbleWidth, alignment: message.isUser ? .trailing : .leading)
                .contextMenu {
                    if !message.isLivePlaceholder && !message.isOptimistic {
                        Button {
                            onReply(message)
                        } label: {
                            Label("回复", systemImage: "arrowshape.turn.up.left")
                        }

                        if !item.displayText.isEmpty {
                            Button {
                                UIPasteboard.general.string = item.displayText
                                Haptics.light()
                            } label: {
                                Label("复制全文", systemImage: "doc.on.doc")
                            }
                        }

                        if !message.isUser && !item.displayText.isEmpty {
                            Button {
                                onToggleSpeak(message.id, item.displayText, item.speakerBot?.id, item.speakerBot?.voice)
                            } label: {
                                Label(
                                    isSpeaking ? "停止朗读" : "朗读回复",
                                    systemImage: isSpeaking ? "stop.circle" : "speaker.wave.2"
                                )
                            }

                            Button {
                                onToggleRaw(message.id)
                            } label: {
                                Label(showRaw ? "恢复排版" : "查看原文", systemImage: "chevron.left.forwardslash.chevron.right")
                            }
                        }

                        Menu("快捷表态") {
                            ForEach(["👍", "👎", "❤️", "😂", "🎉", "👀"], id: \.self) { emoji in
                                Button(emoji) {
                                    onToggleReaction(message.id, emoji)
                                }
                            }
                        }
                    }
                }

                if !message.isUser {
                    Spacer(minLength: 10)
                }
            }

            if message.isUser && message.steered == true {
                Text("已中途插入")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                    .padding(.trailing, 6)
            }

            if let reactions = message.reactions, !reactions.isEmpty {
                let grouped = Dictionary(grouping: reactions, by: \.emoji)
                HStack(spacing: 6) {
                    ForEach(grouped.keys.sorted(), id: \.self) { emoji in
                        Button {
                            onToggleReaction(message.id, emoji)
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
                        .buttonStyle(.grokLiquid(cornerRadius: 999))
                    }
                }
                .padding(.leading, (!message.isUser && item.isGroup) ? 28 : 4)
            }
        }
    }

    private var screenSnapshotContent: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if item.isGroup {
                Color.clear.frame(width: 20, height: 1)
            }
            Button {
                if let inlineScreenImage {
                    onPreviewInlineImage(inlineScreenImage)
                } else {
                    onPreviewImagePath(remoteScreenPath)
                }
            } label: {
                ZStack(alignment: .topLeading) {
                    Group {
                        if let inlineScreenImage {
                            Image(uiImage: inlineScreenImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            AuthenticatedImageView(path: remoteScreenPath, contentMode: .fill) {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(GrokTheme.cardSurface(scheme))
                                    .overlay(ProgressView())
                            }
                        }
                    }
                    .frame(width: min(maxBubbleWidth, 260), height: 162)
                    .clipped()

                    HStack(spacing: 4) {
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 10, weight: .semibold))
                        Text("屏幕快照")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.58))
                    .clipShape(Capsule())
                    .padding(8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(GrokTheme.hairline(scheme), lineWidth: 0.7)
                )
            }
            .buttonStyle(.grokLiquid(pressScale: 1.03, maxStretch: 0.10, maxShift: 5, cornerRadius: 15))
            Spacer(minLength: 10)
        }
    }

    private func quoteBannerView(sender: String, snippet: String, insideUserBubble: Bool) -> some View {
        HStack(spacing: 6) {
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
}

/// 原版 Grok Bot 中文聊天时间分隔行格式器（`今天 上午11:24` / `昨天 下午3:15` / `11月28日 上午9:05`）。
private enum ChatTimestampFormatter {
    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "ah:mm"
        return f
    }()

    private static let monthDayFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 ah:mm"
        return f
    }()

    private static let fullYearFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日 ah:mm"
        return f
    }()

    static func format(epochMs: Double) -> String {
        let seconds = epochMs > 10_000_000_000 ? epochMs / 1000.0 : epochMs
        let date = Date(timeIntervalSince1970: seconds)
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            return "今天 \(timeFmt.string(from: date))"
        }
        if cal.isDateInYesterday(date) {
            return "昨天 \(timeFmt.string(from: date))"
        }
        if cal.component(.year, from: date) == cal.component(.year, from: Date()) {
            return monthDayFmt.string(from: date)
        }
        return fullYearFmt.string(from: date)
    }
}
