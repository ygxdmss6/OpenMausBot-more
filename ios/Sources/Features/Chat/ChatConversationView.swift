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
private enum ChatRenderEntry: Identifiable {
    case message(WireMessage)
    case activityRun(id: String, steps: [WireMessage], thinking: [String], at: Double)

    var id: String {
        switch self {
        case .message(let msg): return msg.id
        case .activityRun(let id, _, _, _): return id
        }
    }

    var at: Double {
        switch self {
        case .message(let msg): return msg.at
        case .activityRun(_, _, _, let at): return at
        }
    }

    var wireMessage: WireMessage? {
        if case .message(let msg) = self { return msg }
        return nil
    }
}

private struct ChatFeedSnapshot {
    let entries: [ChatRenderEntry]
    let tailSteps: [WireMessage]
    let tailThinking: [String]
}

private struct BottomAnchorMaxYKey: PreferenceKey {
    static let defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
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
    @FocusState private var composerFocused: Bool

    private var pendingQueued: [PendingQueuedMessage] {
        store.pendingQueuedByThread[threadId] ?? []
    }

    private var failedSends: [FailedSendItem] {
        store.failedSendsByThread[threadId] ?? []
    }

    private var savedTextMessageIds: [String] {
        messages.filter { $0.kind == "text" && !$0.isLivePlaceholder }.map(\.id)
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

    private var messages: [WireMessage] {
        store.displayedMessages(for: target).filter { message in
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
    }

    /// 按桌面端规则把连续工具命令与思考碎片归拢折叠；尾端进行中的步骤直接交给旋转小 Bot 工作框展示。
    private var renderedFeed: ChatFeedSnapshot {
        var entries: [ChatRenderEntry] = []
        var runSteps: [WireMessage] = []
        var runThinking: [String] = []
        var runStartAt: Double = 0
        var runAnchorId = ""

        func flushBufferedRun() {
            let visibleSteps = runSteps.filter { msg in
                guard let tool = msg.tool else { return false }
                return !ActivityHelpers.isSystemNoise(tool)
            }
            let nonEmptyThinking = runThinking.filter { !$0.isEmpty }
            if !visibleSteps.isEmpty || !nonEmptyThinking.isEmpty {
                entries.append(.activityRun(
                    id: "run-\(runAnchorId)",
                    steps: runSteps,
                    thinking: nonEmptyThinking,
                    at: runStartAt
                ))
            }
            runSteps.removeAll()
            runThinking.removeAll()
            runStartAt = 0
            runAnchorId = ""
        }

        for msg in messages {
            if msg.kind == "activity", let tool = msg.tool {
                if ActivityHelpers.resolveHandoff(message: msg, tool: tool, bots: store.bots) != nil {
                    flushBufferedRun()
                    entries.append(.message(msg))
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
                entries.append(.message(msg))
            }
        }

        if shouldShowWorkingStatusRow {
            let tailSteps = runSteps
            let tailThinking = runThinking.filter { !$0.isEmpty }
            return ChatFeedSnapshot(entries: entries, tailSteps: tailSteps, tailThinking: tailThinking)
        } else {
            flushBufferedRun()
            return ChatFeedSnapshot(entries: entries, tailSteps: [], tailThinking: [])
        }
    }

    private var isWorking: Bool {
        if let group { return group.isCurrentlyWorking }
        if let bot { return bot.isWorking }
        return false
    }

    private var hasLiveStreamingText: Bool {
        messages.contains { $0.isLivePlaceholder && !($0.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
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

    var body: some View {
        GeometryReader { proxy in
            let maxBubbleWidth = max(236, proxy.size.width * 0.85 - (group != nil ? 28 : 0))
            ZStack(alignment: .top) {
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            // 顶部给悬浮液态毛玻璃三件套留出舒适呼吸高度
                            Color.clear.frame(height: 58)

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
                                                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                                        }
                                    }
                                    .buttonStyle(.grokLiquid(cornerRadius: 999))
                                    .padding(.vertical, 6)
                                    Spacer()
                                }
                            }

                            let feed = renderedFeed

                            if feed.entries.isEmpty && !shouldShowWorkingStatusRow {
                                emptyPlaceholder
                            }

                            ForEach(Array(feed.entries.enumerated()), id: \.element.id) { index, entry in
                                switch entry {
                                case .activityRun(_, let steps, let thinking, _):
                                    CollapsedActivityRunView(
                                        steps: steps,
                                        thinkingNotes: thinking,
                                        leadingPadding: group != nil ? 28 : 2
                                    )
                                    .id(entry.id)

                                case .message(let message):
                                    let prevEntry = index > 0 ? feed.entries[index - 1] : nil
                                    let nextEntry = index + 1 < feed.entries.count ? feed.entries[index + 1] : nil
                                    let prevMsg = prevEntry?.wireMessage
                                    let nextMsg = nextEntry?.wireMessage
                                    let showTimeDivider = shouldShowTimestampDivider(prevAt: prevEntry?.at, current: message)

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

                                    let showClusterName = group != nil
                                        && !message.isUser
                                        && message.kind == "text"
                                        && !isSamePrevSpeaker

                                    let showClusterAvatar = group != nil
                                        && !message.isUser
                                        && message.kind == "text"
                                        && !isSameNextSpeaker

                                    if showTimeDivider {
                                        timestampDividerRow(epochMs: message.at)
                                    }

                                    messageRow(
                                        message,
                                        showSpeakerName: showClusterName,
                                        showSpeakerAvatar: showClusterAvatar,
                                        maxBubbleWidth: maxBubbleWidth
                                    )
                                    .id(message.id)
                                }
                            }

                            if shouldShowWorkingStatusRow {
                                LiveWorkingActivityView(
                                    group: group,
                                    bot: bot,
                                    groupMembers: groupMembers,
                                    workers: concurrentWorkers,
                                    liveSteps: feed.tailSteps,
                                    liveThinking: feed.tailThinking,
                                    hasLiveStreamingText: hasLiveStreamingText,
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

                            Color.clear
                                .frame(height: 10)
                                .background(
                                    GeometryReader { anchorGeo in
                                        Color.clear.preference(
                                            key: BottomAnchorMaxYKey.self,
                                            value: anchorGeo.frame(in: .named("chat-scroll-space")).maxY
                                        )
                                    }
                                )
                                .onDisappear {
                                    if Date() >= suppressUnpinUntil && isPinnedToBottom {
                                        isPinnedToBottom = false
                                    }
                                }
                                .id("bottom-anchor")
                        }
                        .padding(.horizontal, 14)
                    }
                    .coordinateSpace(name: "chat-scroll-space")
                    .scrollDismissesKeyboard(.interactively)
                    .background(GrokTheme.appBackground(scheme).ignoresSafeArea())
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 8)
                            .onChanged { value in
                                // 手指主动下滑翻看历史长文时，毫秒级切断自动滚底，绝不抢拉
                                if value.translation.height > 14 {
                                    suppressUnpinUntil = .distantPast
                                    if isPinnedToBottom {
                                        isPinnedToBottom = false
                                    }
                                }
                            }
                    )
                    .onPreferenceChange(BottomAnchorMaxYKey.self) { bottomMaxY in
                        let viewportH = proxy.size.height
                        guard viewportH > 0 else { return }
                        if !bottomMaxY.isFinite || bottomMaxY > viewportH + 12 {
                            if Date() >= suppressUnpinUntil && isPinnedToBottom {
                                isPinnedToBottom = false
                            }
                        } else if bottomMaxY <= viewportH - 28 {
                            if !isPinnedToBottom {
                                isPinnedToBottom = true
                            }
                            if unreadBelowCount != 0 {
                                unreadBelowCount = 0
                            }
                        }
                    }
                    .onChange(of: savedTextMessageIds) { _, newIds in
                        let currentIdSet = Set(newIds)
                        if !seenTextMessageIds.isEmpty {
                            let newlyArrivedBotCount = messages.filter {
                                $0.kind == "text" && !$0.isLivePlaceholder && !$0.isUser && !seenTextMessageIds.contains($0.id)
                            }.count
                            if newlyArrivedBotCount > 0 && !isPinnedToBottom {
                                unreadBelowCount += newlyArrivedBotCount
                            }
                        }
                        seenTextMessageIds = currentIdSet

                        if isPinnedToBottom {
                            withAnimation(.easeOut(duration: 0.2)) {
                                scrollProxy.scrollTo("bottom-anchor", anchor: .bottom)
                            }
                        }
                    }
                    .onChange(of: messages.count) { _, _ in
                        if isPinnedToBottom {
                            withAnimation(.easeOut(duration: 0.2)) {
                                scrollProxy.scrollTo("bottom-anchor", anchor: .bottom)
                            }
                        }
                    }
                    .onChange(of: shouldShowWorkingStatusRow) { _, working in
                        if working && isPinnedToBottom {
                            withAnimation(.easeOut(duration: 0.2)) {
                                scrollProxy.scrollTo("bottom-anchor", anchor: .bottom)
                            }
                        }
                    }
                    .onChange(of: store.liveRevision) { _, _ in
                        if isPinnedToBottom {
                            scrollProxy.scrollTo("bottom-anchor", anchor: .bottom)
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
                        seenTextMessageIds = Set(messages.filter { $0.kind == "text" && !$0.isLivePlaceholder }.map(\.id))
                        suppressUnpinUntil = Date().addingTimeInterval(0.5)
                        scrollProxy.scrollTo("bottom-anchor", anchor: .bottom)
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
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
                        .animation(.spring(duration: 0.24), value: isPinnedToBottom)
                        .animation(.spring(duration: 0.24), value: unreadBelowCount)
                    }
                }

                // 顶部悬浮液态毛玻璃三件套 + 聊天页内轻盈错误横幅（绝不静默吞错）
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
            await store.ensureThreadLoaded(threadId: threadId)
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
                .grokFloatingGlass(in: Capsule(), shadowRadius: 10, shadowY: 3)
            } else {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17.5, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .frame(width: 44, height: 44)
                    .grokFloatingGlass(in: Circle(), shadowRadius: 10, shadowY: 3)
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
                .grokFloatingGlass(in: Circle(), shadowRadius: 10, shadowY: 3)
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
                .grokFloatingGlass(in: Circle(), shadowRadius: 10, shadowY: 3)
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

    private func timestampDividerRow(epochMs: Double) -> some View {
        Text(ChatTimestampFormatter.format(epochMs: epochMs))
            .font(.system(size: 12, weight: .regular))
            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 8)
            .padding(.bottom, 4)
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

    // MARK: - 消息行渲染（无描边 Grok 极净气泡 + 纯黑胶囊用户消息）

    @ViewBuilder
    private func messageRow(
        _ message: WireMessage,
        showSpeakerName: Bool,
        showSpeakerAvatar: Bool,
        maxBubbleWidth: CGFloat
    ) -> some View {
        if message.kind == "options", let card = message.card {
            ApprovalCardView(threadId: threadId, message: message, card: card)
                .frame(maxWidth: maxBubbleWidth, alignment: .leading)
        } else if message.kind == "screen" {
            screenSnapshotRow(message, maxBubbleWidth: maxBubbleWidth)
        } else if message.kind == "activity",
                  let tool = message.tool,
                  let handoff = ActivityHelpers.resolveHandoff(message: message, tool: tool, bots: store.bots) {
            HandoffActivityRowView(message: message, tool: tool, handoff: handoff)
        } else {
            let parsed = AttachmentMarkup.split(message.text ?? "")
            let showRaw = rawMessageIds.contains(message.id)
            let quoted = message.replyToId.flatMap { rid in messages.first(where: { $0.id == rid }) }
            let speakerBot = message.from.flatMap { speaker in store.bots.first(where: { $0.id == speaker.botId }) }
            let imagePaths = parsed.images.map(\.path) + (message.attachments?.filter { $0.kind == "image" }.map(\.path) ?? [])
            let audioList = message.attachments?.filter { $0.kind == "audio" } ?? []
            let fileNames = parsed.files.map(\.name) + (message.attachments?.filter { $0.kind == "file" }.compactMap(\.name) ?? [])

            let isShortUserPill = message.isUser
                && quoted == nil
                && imagePaths.isEmpty
                && audioList.isEmpty
                && fileNames.isEmpty
                && !parsed.displayText.contains("\n")
                && parsed.displayText.count <= 18

            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                if showSpeakerName, let name = message.from?.name {
                    Text(name)
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        .padding(.leading, 30)
                        .padding(.top, 2)
                }

                HStack(alignment: .bottom, spacing: 8) {
                    if message.isUser {
                        Spacer(minLength: 40)
                    } else if group != nil {
                        if showSpeakerAvatar {
                            if let speakerBot {
                                BotMascotView(
                                    bot: speakerBot,
                                    localShapeId: store.localMascotShape(for: speakerBot.id),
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
                        if let quoted {
                            quoteBanner(quoted, insideUserBubble: message.isUser)
                        }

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
                                    .buttonStyle(.grokLiquid(pressScale: 1.03, maxStretch: 0.10, maxShift: 5, cornerRadius: 12))
                                }
                            }
                        }

                        if !audioList.isEmpty {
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
                                .buttonStyle(.grokLiquid(cornerRadius: 999))
                            }
                        }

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
                    .padding(.horizontal, isShortUserPill ? 16 : 15)
                    .padding(.vertical, isShortUserPill ? 10 : 11)
                    .background(message.isUser ? GrokTheme.userBubble(scheme) : GrokTheme.cardSurface(scheme))
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: isShortUserPill ? 22 : 20,
                            style: .continuous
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
                        Spacer(minLength: 10)
                    }
                }

                if message.isUser && message.steered == true {
                    Text("已中途插入")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        .padding(.trailing, 6)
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
                            .buttonStyle(.grokLiquid(cornerRadius: 999))
                        }
                    }
                    .padding(.leading, (!message.isUser && group != nil) ? 28 : 4)
                }
            }
        }
    }

    /// 聊天流内联屏幕快照卡片（`kind == "screen"`）：支持内联 base64 与带鉴权快照拉取，轻点全屏双指缩放。
    private func screenSnapshotRow(_ message: WireMessage, maxBubbleWidth: CGFloat) -> some View {
        let inlineImg = message.png.flatMap { $0.isEmpty ? nil : store.decodeBase64Image($0) }
        let remotePath = store.screenMessageImagePath(threadId: threadId, messageId: message.id)
        return HStack(alignment: .bottom, spacing: 8) {
            if group != nil {
                Color.clear.frame(width: 20, height: 1)
            }
            Button {
                if let inlineImg {
                    previewInlineImage = inlineImg
                } else {
                    previewImagePath = remotePath
                }
            } label: {
                ZStack(alignment: .topLeading) {
                    Group {
                        if let inlineImg {
                            Image(uiImage: inlineImg)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            AuthenticatedImageView(path: remotePath, contentMode: .fill) {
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
                .grokFloatingGlass(in: Capsule(), shadowRadius: 10, shadowY: 3)
            } else {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .frame(width: 38, height: 38)
                    .grokFloatingGlass(in: Circle(), shadowRadius: 10, shadowY: 3)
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
                shadowRadius: 12,
                shadowY: 4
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
