import SwiftUI
import OpenMausBotCore

struct ConversationListView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    @State private var searchText = ""
    @State private var selectedTarget: ChatTarget?
    @State private var showingNewGroup = false
    @State private var showingSettings = false

    private var userGroups: [WireGroup] {
        let base = store.groups.filter { $0.dm != true }
        guard !searchText.isEmpty else { return base }
        return base.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    private var filteredBots: [WireBot] {
        guard !searchText.isEmpty else { return store.bots }
        return store.bots.filter {
            $0.name.localizedCaseInsensitiveContains(searchText) ||
            ($0.title?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let banner = store.bannerError {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(banner)
                                .font(.system(size: 13))
                                .foregroundStyle(GrokTheme.primaryInk(scheme))
                            Spacer()
                            Button("关闭") { store.bannerError = nil }
                                .font(.system(size: 12.5, weight: .medium))
                        }
                    }
                }

                if !userGroups.isEmpty {
                    Section("群组聊天") {
                        ForEach(userGroups) { group in
                            NavigationLink(value: ChatTarget.group(group.id)) {
                                GroupListRow(group: group, members: members(for: group))
                            }
                            .swipeActions(edge: .trailing) {
                                if group.unread {
                                    Button("标为已读") {
                                        Task { await store.markRead(for: .group(group.id)) }
                                    }
                                    .tint(GrokTheme.accent)
                                }
                            }
                        }
                    }
                }

                Section("机器人") {
                    ForEach(filteredBots) { bot in
                        NavigationLink(value: ChatTarget.bot(bot.id)) {
                            BotListRow(bot: bot)
                        }
                        .swipeActions(edge: .trailing) {
                            if bot.unread {
                                Button("标为已读") {
                                    Task { await store.markRead(for: .bot(bot.id)) }
                                }
                                .tint(GrokTheme.accent)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(GrokTheme.panelBackground(scheme))
            .searchable(text: $searchText, prompt: "搜索群聊或机器人")
            .refreshable {
                try? await store.refreshSnapshot()
            }
            .navigationTitle("对话")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: ChatTarget.self) { target in
                ChatConversationView(target: target)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    connectionBadge
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        showingNewGroup = true
                    } label: {
                        Image(systemName: "person.2.badge.plus")
                    }
                    .accessibilityLabel("新建群聊")

                    Button {
                        Haptics.light()
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
            .sheet(isPresented: $showingNewGroup) {
                NewGroupSheet()
            }
            .sheet(isPresented: $showingSettings) {
                SettingsSheetView()
            }
        }
    }

    private var connectionBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            Text(statusText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GrokTheme.secondaryInk(scheme))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(GrokTheme.raisedSurface(scheme))
        .clipShape(Capsule())
    }

    private var statusColor: Color {
        switch store.connectionState {
        case .connected: return .green
        case .connecting, .reconnecting: return .orange
        case .disconnected: return .red
        }
    }

    private var statusText: String {
        switch store.connectionState {
        case .connected: return store.activeProfile?.name ?? "已连接"
        case .connecting: return "连接中…"
        case .reconnecting: return "重连中…"
        case .disconnected: return "未连接"
        }
    }

    private func members(for group: WireGroup) -> [WireBot] {
        let map = Dictionary(uniqueKeysWithValues: store.bots.map { ($0.id, $0) })
        return group.memberIds.compactMap { map[$0] }
    }
}

private struct GroupListRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let group: WireGroup
    let members: [WireBot]

    private var subtitle: String {
        let activeIds = group.activeThreadSpeakerIds
        if activeIds.count >= 2 {
            let names = activeIds.prefix(2).compactMap { id in members.first(where: { $0.id == id })?.name }
            if activeIds.count == 2 {
                return "\(names.joined(separator: "、")) 正在并发工作…"
            }
            return "\(names.joined(separator: "、")) 等 \(activeIds.count) 个成员正在工作…"
        }
        if let first = activeIds.first, let bot = members.first(where: { $0.id == first }) {
            return "\(bot.name) 正在工作…"
        }
        if group.isCurrentlyWorking {
            return "团队正在工作…"
        }
        if let last = store.messagesByThread[group.threadId]?.last(where: { $0.kind == "text" && !($0.text?.isEmpty ?? true) }) {
            let clean = AttachmentMarkup.split(last.text ?? "").displayText
            if let sender = last.from?.name {
                return "\(sender): \(clean)"
            }
            return clean
        }
        return "\(members.count) 位成员"
    }

    var body: some View {
        HStack(spacing: 12) {
            RoomAvatarView(group: group, members: members, size: 46, working: group.isCurrentlyWorking)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(group.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if group.unread {
                        Circle()
                            .fill(GrokTheme.accent)
                            .frame(width: 9, height: 9)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(group.isCurrentlyWorking ? GrokTheme.accent : GrokTheme.secondaryInk(scheme))
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}

private struct BotListRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let bot: WireBot

    private var subtitle: String {
        if bot.activity == .waitingOnYou { return "等待你的确认…" }
        if bot.isWorking { return "正在思考…" }
        if let last = store.messagesByThread[bot.threadId]?.last(where: { $0.kind == "text" && !($0.text?.isEmpty ?? true) }) {
            return AttachmentMarkup.split(last.text ?? "").displayText
        }
        return bot.title?.isEmpty == false ? bot.title! : "点击开始对话"
    }

    var body: some View {
        HStack(spacing: 12) {
            BotMascotView(bot: bot, size: 44, working: bot.isWorking)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(bot.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if bot.unread {
                        Circle()
                            .fill(GrokTheme.accent)
                            .frame(width: 9, height: 9)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(bot.isWorking ? GrokTheme.accent : GrokTheme.secondaryInk(scheme))
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}
