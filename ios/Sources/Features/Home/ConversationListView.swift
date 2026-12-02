import SwiftUI
import OpenMausBotCore

/// 主页面（1:1 复刻极简纯原生视觉：顶部浮层圆按钮 + 居中置顶主角 Bot + 统一混排对话流 + 未读浮标 + 左下角关联应用键与悬浮搜索栏）。
struct ConversationListView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    @State private var searchText = ""
    @State private var navigationPath: [ChatTarget] = []
    @State private var showingCreateBot = false
    @State private var showingNewGroup = false
    @State private var showingConnectedApps = false
    @State private var showingSettings = false
    @State private var settingsGroupId: String?
    @State private var modelSheetBotId: String?
    @State private var computerSheetBotId: String?

    private enum FeedItem: Identifiable {
        case group(WireGroup, lastAt: Double)
        case bot(WireBot, lastAt: Double)

        var id: String { target.id }

        var target: ChatTarget {
            switch self {
            case .group(let g, _): return .group(g.id)
            case .bot(let b, _): return .bot(b.id)
            }
        }

        var lastAt: Double {
            switch self {
            case .group(_, let t): return t
            case .bot(_, let t): return t
            }
        }

        var isUnread: Bool {
            switch self {
            case .group(let g, _): return g.unread
            case .bot(let b, _): return b.unread
            }
        }

        var isWorking: Bool {
            switch self {
            case .group(let g, _): return g.isCurrentlyWorking
            case .bot(let b, _): return b.isWorking
            }
        }
    }

    private var heroBot: WireBot? {
        store.heroBot
    }

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var feedItems: [FeedItem] {
        let query = trimmedSearch
        let heroId = heroBot?.id

        var items: [FeedItem] = []
        for group in store.groups where group.dm != true {
            if !query.isEmpty {
                let matchName = group.name.localizedCaseInsensitiveContains(query)
                let matchMember = members(for: group).contains { $0.name.localizedCaseInsensitiveContains(query) }
                if !matchName && !matchMember { continue }
            }
            items.append(.group(group, lastAt: store.lastActivityTimestamp(for: .group(group.id))))
        }

        for bot in store.bots {
            // 搜索为空时，居中主角 Bot 不在下方列表重复出现；搜索时纳入结果
            if query.isEmpty && bot.id == heroId { continue }
            if !query.isEmpty {
                let matchName = bot.name.localizedCaseInsensitiveContains(query)
                let matchTitle = bot.title?.localizedCaseInsensitiveContains(query) ?? false
                if !matchName && !matchTitle { continue }
            }
            items.append(.bot(bot, lastAt: store.lastActivityTimestamp(for: .bot(bot.id))))
        }

        return items.sorted { lhs, rhs in
            if lhs.lastAt != rhs.lastAt {
                return lhs.lastAt > rhs.lastAt
            }
            if lhs.isWorking != rhs.isWorking {
                return lhs.isWorking
            }
            return lhs.id < rhs.id
        }
    }

    private var unreadFeedItems: [FeedItem] {
        feedItems.filter(\.isUnread)
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ScrollViewReader { scrollProxy in
                ZStack(alignment: .bottom) {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            // 顶部浮层导航栏占位，避免被左右圆形浮钮遮挡
                            Color.clear.frame(height: 54)

                            if let banner = store.bannerError {
                                errorBanner(banner)
                                    .padding(.horizontal, 18)
                                    .padding(.bottom, 12)
                            }

                            // 居中置顶主角 Bot 区域（搜索态自动收起，聚焦结果列表）
                            if trimmedSearch.isEmpty, let hero = heroBot {
                                heroBotSection(hero)
                                    .padding(.top, 4)
                                    .padding(.bottom, 22)
                            }

                            if feedItems.isEmpty && (heroBot == nil || !trimmedSearch.isEmpty) {
                                emptyFeedPlaceholder
                                    .padding(.top, 48)
                            } else {
                                ForEach(feedItems) { item in
                                    Button {
                                        Haptics.light()
                                        navigationPath.append(item.target)
                                    } label: {
                                        feedRow(item)
                                    }
                                    .buttonStyle(.grokLiquid(pressScale: 1.02, maxStretch: 0.10, maxShift: 4, cornerRadius: 16, haptics: false))
                                    .id(item.id)
                                    .contextMenu {
                                        feedContextMenu(for: item)
                                    }
                                }
                            }

                            // 底部给悬浮未读胶囊 + 搜索栏留出舒适滚动余量
                            Color.clear.frame(height: 118)
                        }
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .refreshable {
                        try? await store.refreshSnapshot()
                    }
                    .background(GrokTheme.appBackground(scheme).ignoresSafeArea())

                    // 顶部左右悬浮圆按钮（液态毛玻璃 + 柔和顶部渐隐，滚动列表丝滑穿过）
                    VStack(spacing: 0) {
                        topFloatingBar
                            .background(
                                LinearGradient(
                                    colors: [
                                        GrokTheme.appBackground(scheme).opacity(0.92),
                                        GrokTheme.appBackground(scheme).opacity(0.55),
                                        GrokTheme.appBackground(scheme).opacity(0),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .ignoresSafeArea(edges: .top)
                                .allowsHitTesting(false)
                            )
                        Spacer()
                    }
                    .allowsHitTesting(true)

                    // 底部悬浮未读胶囊 + 左下角关联应用键 + 右侧胶囊搜索栏
                    VStack(spacing: 12) {
                        if !unreadFeedItems.isEmpty && trimmedSearch.isEmpty {
                            GrokLiquidButton(pressScale: 1.08, maxStretch: 0.28, maxShift: 11) {
                                Haptics.light()
                                if let firstUnread = unreadFeedItems.first {
                                    withAnimation(.spring(duration: 0.35)) {
                                        scrollProxy.scrollTo(firstUnread.id, anchor: .center)
                                    }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Text("\(unreadFeedItems.count) 个未读")
                                        .font(.system(size: 14, weight: .semibold))
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 11.5, weight: .bold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(GrokTheme.accent)
                                .clipShape(Capsule())
                                .shadow(color: GrokTheme.accent.opacity(0.32), radius: 10, y: 4)
                            }
                            .transition(.scale.combined(with: .opacity))
                        }

                        bottomFloatingDock
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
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
                .toolbar(.hidden, for: .navigationBar)
            }
            .navigationDestination(for: ChatTarget.self) { target in
                ChatConversationView(target: target)
            }
            .sheet(isPresented: $showingCreateBot) {
                CreateBotSheet(
                    onCreated: { newBot in
                        navigationPath.append(.bot(newBot.id))
                    },
                    onSwitchToNewGroup: {
                        showingCreateBot = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            showingNewGroup = true
                        }
                    }
                )
            }
            .sheet(isPresented: $showingNewGroup) {
                NewGroupSheet()
            }
            .sheet(isPresented: $showingConnectedApps) {
                ConnectedAppsSheet()
            }
            .sheet(isPresented: $showingSettings) {
                SettingsSheetView()
            }
            .sheet(
                isPresented: Binding(
                    get: { settingsGroupId != nil },
                    set: { if !$0 { settingsGroupId = nil } }
                )
            ) {
                if let gid = settingsGroupId {
                    RoomSettingsView(groupId: gid)
                }
            }
            .sheet(
                isPresented: Binding(
                    get: { modelSheetBotId != nil },
                    set: { if !$0 { modelSheetBotId = nil } }
                )
            ) {
                if let bid = modelSheetBotId {
                    BotModelSheet(botId: bid)
                }
            }
            .sheet(
                isPresented: Binding(
                    get: { computerSheetBotId != nil },
                    set: { if !$0 { computerSheetBotId = nil } }
                )
            ) {
                if let bid = computerSheetBotId {
                    BotComputerSheet(botId: bid, initialTab: .screen)
                }
            }
            .task {
                if store.connectorCatalog.isEmpty && store.isPaired {
                    await store.loadConnectors()
                }
            }
        }
    }

    // MARK: - 顶部左右悬浮圆形操作钮

    private var topFloatingBar: some View {
        HStack {
            GrokLiquidButton(pressScale: 1.09, maxStretch: 0.32, maxShift: 12) {
                Haptics.light()
                showingSettings = true
            } label: {
                ZStack {
                    Color.clear
                        .frame(width: 44, height: 44)
                        .grokFloatingGlass(in: Circle(), shadowRadius: 10, shadowY: 3)

                    Circle()
                        .fill(scheme == .dark ? Color.white.opacity(0.14) : Color(hex: 0xE6E7EB))
                        .frame(width: 34, height: 34)

                    if store.connectionState != .connected {
                        Circle()
                            .fill(connectionDotColor)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(GrokTheme.appBackground(scheme), lineWidth: 1.5))
                            .offset(x: 13, y: 13)
                    }
                }
            }
            .accessibilityLabel("服务器与外观设置")

            Spacer()

            Button {
                Haptics.light()
                showingCreateBot = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .frame(width: 44, height: 44)
                    .grokFloatingGlass(in: Circle(), shadowRadius: 10, shadowY: 3)
            }
            .buttonStyle(.plain)
            .grokLiquidTouch(pressScale: 1.09, maxStretch: 0.32, maxShift: 12, cornerRadius: 999)
            .contextMenu {
                Button {
                    showingCreateBot = true
                } label: {
                    Label("创建新 Bot", systemImage: "sparkles")
                }
                Button {
                    showingNewGroup = true
                } label: {
                    Label("新建群聊", systemImage: "person.2.badge.plus")
                }
            }
            .accessibilityLabel("创建新 Bot")
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    // MARK: - 居中置顶主角 Bot 展示区

    private func heroBotSection(_ bot: WireBot) -> some View {
        Button {
            Haptics.light()
            navigationPath.append(.bot(bot.id))
        } label: {
            VStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    BotMascotView(
                        bot: bot,
                        localShapeId: store.localMascotShape(for: bot.id),
                        size: 96,
                        working: bot.isWorking
                    )
                    .shadow(color: Color.black.opacity(scheme == .dark ? 0.35 : 0.08), radius: 14, y: 5)

                    // 橙金色圆角星标置顶章
                    ZStack {
                        Circle()
                            .fill(Color(hex: 0xF59E0B))
                            .frame(width: 29, height: 29)
                            .overlay(
                                Circle()
                                    .stroke(GrokTheme.appBackground(scheme), lineWidth: 2.6)
                            )
                        Image(systemName: "star.fill")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .offset(x: 2, y: 2)
                }

                HStack(spacing: 6) {
                    Text(bot.name)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                    if bot.unread {
                        Circle()
                            .fill(GrokTheme.accent)
                            .frame(width: 8, height: 8)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.grokLiquid(pressScale: 1.045, maxStretch: 0.16, maxShift: 6, cornerRadius: 24, haptics: false))
        .contextMenu {
            if bot.unread {
                Button {
                    Task { await store.markRead(for: .bot(bot.id)) }
                } label: {
                    Label("标为已读", systemImage: "checkmark.circle")
                }
            }
            Button {
                computerSheetBotId = bot.id
            } label: {
                Label("屏幕与云电脑", systemImage: "desktopcomputer")
            }
            Button {
                modelSheetBotId = bot.id
            } label: {
                Label("切换模型与速度", systemImage: "slider.horizontal.3")
            }
        }
    }

    // MARK: - 统一混排对话行

    @ViewBuilder
    private func feedRow(_ item: FeedItem) -> some View {
        switch item {
        case .group(let group, let lastAt):
            let roomMembers = members(for: group)
            HStack(spacing: 14) {
                RoomAvatarView(group: group, members: roomMembers, size: 50, working: group.isCurrentlyWorking)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(group.name)
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                            .lineLimit(1)
                        if group.unread {
                            Circle()
                                .fill(GrokTheme.accent)
                                .frame(width: 8, height: 8)
                        }
                        Spacer(minLength: 6)
                        if lastAt > 0 {
                            Text(RelativeDateFormatter.format(epochMs: lastAt))
                                .font(.system(size: 13))
                                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        }
                    }

                    Text(groupSubtitle(group, members: roomMembers))
                        .font(.system(size: 14.5))
                        .foregroundStyle(group.isCurrentlyWorking ? GrokTheme.accent : GrokTheme.secondaryInk(scheme))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .contentShape(Rectangle())

        case .bot(let bot, let lastAt):
            HStack(spacing: 14) {
                BotMascotView(
                    bot: bot,
                    localShapeId: store.localMascotShape(for: bot.id),
                    size: 50,
                    working: bot.isWorking
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(bot.name)
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                            .lineLimit(1)
                        if bot.unread {
                            Circle()
                                .fill(GrokTheme.accent)
                                .frame(width: 8, height: 8)
                        }
                        Spacer(minLength: 6)
                        if lastAt > 0 {
                            Text(RelativeDateFormatter.format(epochMs: lastAt))
                                .font(.system(size: 13))
                                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                        }
                    }

                    Text(botSubtitle(bot))
                        .font(.system(size: 14.5))
                        .foregroundStyle(bot.isWorking ? GrokTheme.accent : GrokTheme.secondaryInk(scheme))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private func feedContextMenu(for item: FeedItem) -> some View {
        switch item {
        case .group(let group, _):
            if group.unread {
                Button {
                    Task { await store.markRead(for: .group(group.id)) }
                } label: {
                    Label("标为已读", systemImage: "checkmark.circle")
                }
            }
            Button {
                settingsGroupId = group.id
            } label: {
                Label("群聊设置", systemImage: "slider.horizontal.3")
            }
        case .bot(let bot, _):
            if bot.unread {
                Button {
                    Task { await store.markRead(for: .bot(bot.id)) }
                } label: {
                    Label("标为已读", systemImage: "checkmark.circle")
                }
            }
            Button {
                computerSheetBotId = bot.id
            } label: {
                Label("屏幕与云电脑", systemImage: "desktopcomputer")
            }
            Button {
                modelSheetBotId = bot.id
            } label: {
                Label("切换模型与速度", systemImage: "slider.horizontal.3")
            }
            Button {
                Task { await store.setHeroBot(bot.id) }
            } label: {
                Label("设为置顶主角", systemImage: "star.fill")
            }
        }
    }

    // MARK: - 底部悬浮工具栏（左下角关联应用键 + 右侧胶囊搜索框）

    private var bottomFloatingDock: some View {
        HStack(spacing: 12) {
            // 左下角：关联应用按钮（三方格 + 右下角加号，液态毛玻璃随指拉成椭圆）
            GrokLiquidButton(pressScale: 1.09, maxStretch: 0.32, maxShift: 12) {
                Haptics.light()
                showingConnectedApps = true
            } label: {
                AppsGridPlusIcon()
                    .frame(width: 22, height: 22)
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .frame(width: 50, height: 50)
                    .grokFloatingGlass(in: Circle(), shadowRadius: 12, shadowY: 4)
            }
            .accessibilityLabel("连接应用")

            // 右侧：圆角胶囊液态毛玻璃搜索栏
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))

                TextField("搜索", text: $searchText)
                    .font(.system(size: 16))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .submitLabel(.search)

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                    }
                    .buttonStyle(.grokLiquid(cornerRadius: 999))
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            .grokFloatingGlass(in: Capsule(), shadowRadius: 12, shadowY: 4)
        }
    }

    // MARK: - 辅助视图与摘要计算

    private var connectionDotColor: Color {
        switch store.connectionState {
        case .connected: return .green
        case .connecting, .reconnecting: return .orange
        case .disconnected: return .red
        }
    }

    private func errorBanner(_ banner: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(banner)
                .font(.system(size: 13))
                .foregroundStyle(GrokTheme.primaryInk(scheme))
                .lineLimit(2)
            Spacer()
            Button("关闭") { store.bannerError = nil }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(GrokTheme.accent)
                .buttonStyle(.grokLiquid(cornerRadius: 8))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(GrokTheme.cardSurface(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var emptyFeedPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: trimmedSearch.isEmpty ? "bubble.left.and.bubble.right" : "magnifyingglass")
                .font(.system(size: 32))
                .foregroundStyle(GrokTheme.tertiaryInk(scheme))
            Text(trimmedSearch.isEmpty ? "还没有对话，点右上角 + 创建你的第一个 Bot" : "没有找到匹配「\(trimmedSearch)」的对话")
                .font(.system(size: 14.5))
                .foregroundStyle(GrokTheme.secondaryInk(scheme))
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 28)
    }

    private func members(for group: WireGroup) -> [WireBot] {
        let map = Dictionary(uniqueKeysWithValues: store.bots.map { ($0.id, $0) })
        return group.memberIds.compactMap { map[$0] }
    }

    private func groupSubtitle(_ group: WireGroup, members: [WireBot]) -> String {
        let activeIds = group.activeThreadSpeakerIds
        if activeIds.count >= 2 {
            let names = activeIds.prefix(2).compactMap { id in members.first(where: { $0.id == id })?.name }
            if activeIds.count == 2 {
                return "\(names.joined(separator: "、")) 正在并发工作…"
            }
            return "\(names.joined(separator: "、")) 等 \(activeIds.count) 个成员正在并发工作…"
        }
        if let first = activeIds.first, let bot = members.first(where: { $0.id == first }) {
            return "\(bot.name) 正在工作…"
        }
        if group.isCurrentlyWorking {
            return "团队正在工作…"
        }
        if let last = store.messagesByThread[group.threadId]?.last(where: { $0.kind == "text" && !($0.text?.isEmpty ?? true) }) {
            let clean = AttachmentMarkup.split(last.text ?? "").displayText.replacingOccurrences(of: "\n", with: " ")
            if let sender = last.from?.name, !sender.isEmpty {
                return "@\(sender) \(clean)"
            }
            return clean
        }
        return "\(members.count) 位成员"
    }

    private func botSubtitle(_ bot: WireBot) -> String {
        if bot.activity == .waitingOnYou { return "等待你的确认…" }
        if bot.isWorking { return "正在思考…" }
        if let last = store.messagesByThread[bot.threadId]?.last(where: { $0.kind == "text" && !($0.text?.isEmpty ?? true) }) {
            let clean = AttachmentMarkup.split(last.text ?? "").displayText.replacingOccurrences(of: "\n", with: " ")
            if !clean.isEmpty { return clean }
        }
        return bot.title?.isEmpty == false ? bot.title! : "点击开始对话"
    }
}

/// 左下角关联应用专属矢量图标（3 个圆角小方块 + 右下角加号，精确匹配参考设计）。
private struct AppsGridPlusIcon: View {
    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            let box = s * 0.38
            let gap = s * 0.14
            let stroke = max(1.6, s * 0.085)
            let r = box * 0.28

            VStack(spacing: gap) {
                HStack(spacing: gap) {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(lineWidth: stroke)
                        .frame(width: box, height: box)
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(lineWidth: stroke)
                        .frame(width: box, height: box)
                }
                HStack(spacing: gap) {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(lineWidth: stroke)
                        .frame(width: box, height: box)
                    ZStack {
                        Capsule()
                            .frame(width: box * 0.92, height: stroke)
                        Capsule()
                            .frame(width: stroke, height: box * 0.92)
                    }
                    .frame(width: box, height: box)
                }
            }
            .frame(width: s, height: s)
        }
    }
}

/// 简洁中文相对时间格式器（刚刚 / 19:26 / 昨天 / 星期日 / 11/28）。
private enum RelativeDateFormatter {
    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let weekdayFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f
    }()

    private static let mdFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M/d"
        return f
    }()

    static func format(epochMs: Double) -> String {
        let seconds = epochMs > 10_000_000_000 ? epochMs / 1000.0 : epochMs
        let date = Date(timeIntervalSince1970: seconds)
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            return timeFmt.string(from: date)
        }
        if cal.isDateInYesterday(date) {
            return "昨天"
        }
        if let days = cal.dateComponents([.day], from: date, to: Date()).day, days >= 0 && days < 7 {
            return weekdayFmt.string(from: date)
        }
        return mdFmt.string(from: date)
    }
}
