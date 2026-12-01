import SafariServices
import SwiftUI
import OpenMausBotCore

/// 「连接应用」原生 Sheet（1:1 复刻极简分类胶囊 + 为你推荐 + 精选插件 + 底部悬浮搜索框 + App 内无缝 OAuth 授权）。
struct ConnectedAppsSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    enum AppCategory: String, CaseIterable, Identifiable {
        case all = "全部"
        case productivity = "效率"
        case communication = "通信"
        case passwordManager = "密码管理器"
        case developer = "开发与代码"
        case designMedia = "设计与媒体"
        case connected = "已连接"

        var id: String { rawValue }
    }

    @State private var selectedCategory: AppCategory = .all
    @State private var searchText = ""
    @State private var authorizingSlug: String?
    @State private var activeAuthURL: URL?
    @State private var managingCard: ToolkitCard?
    @State private var actionError: String?

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 优先使用服务端真实返回目录；若服务端未配置连接器或尚未返回，则回退展示精选应用列表避免空屏。
    private var allCards: [ToolkitCard] {
        if !store.connectorCatalog.isEmpty {
            return store.connectorCatalog
        }
        return Self.fallbackCatalog
    }

    private func isConnected(_ slug: String) -> Bool {
        store.connectorStates[slug]?.connected == true ||
        store.connectorStates[slug.lowercased()]?.connected == true
    }

    private var filteredCards: [ToolkitCard] {
        allCards.filter { card in
            if selectedCategory == .connected && !isConnected(card.slug) {
                return false
            }
            if selectedCategory != .all && selectedCategory != .connected {
                if Self.category(for: card) != selectedCategory {
                    return false
                }
            }
            if !trimmedSearch.isEmpty {
                let q = trimmedSearch
                return card.label.localizedCaseInsensitiveContains(q)
                    || card.slug.localizedCaseInsensitiveContains(q)
                    || card.blurb.localizedCaseInsensitiveContains(q)
            }
            return true
        }
    }

    private var recommendedCards: [ToolkitCard] {
        guard selectedCategory == .all && trimmedSearch.isEmpty else { return [] }
        if !store.connectorSuggestions.isEmpty {
            return Array(store.connectorSuggestions.filter { !isConnected($0.slug) }.prefix(4))
        }
        let preferredSlugs = ["outlook", "notion", "slack", "jira", "atlassian", "linear", "github"]
        var picked: [ToolkitCard] = []
        for slug in preferredSlugs {
            if let match = allCards.first(where: { $0.slug.lowercased() == slug && !isConnected($0.slug) }) {
                picked.append(match)
            }
            if picked.count >= 4 { break }
        }
        return picked
    }

    private var featuredCards: [ToolkitCard] {
        guard selectedCategory == .all && trimmedSearch.isEmpty else { return [] }
        let featuredSlugs = ["gmail", "googledrive", "googlecalendar", "notion", "slack", "github", "linear", "figma"]
        var result: [ToolkitCard] = []
        var seen = Set<String>()
        // 先放已连接的精选应用，再补齐高频插件
        for card in allCards where isConnected(card.slug) {
            if seen.insert(card.slug).inserted {
                result.append(card)
            }
            if result.count >= 6 { break }
        }
        for slug in featuredSlugs {
            if let match = allCards.first(where: { $0.slug.lowercased() == slug }), seen.insert(match.slug).inserted {
                result.append(match)
            }
            if result.count >= 8 { break }
        }
        return result
    }

    private var remainingByCategory: [(AppCategory, [ToolkitCard])] {
        let excluded = Set(recommendedCards.map(\.slug) + featuredCards.map(\.slug))
        if selectedCategory != .all || !trimmedSearch.isEmpty {
            return [(selectedCategory, filteredCards)]
        }
        let order: [AppCategory] = [.passwordManager, .productivity, .communication, .developer, .designMedia]
        var groups: [(AppCategory, [ToolkitCard])] = []
        for cat in order {
            let items = allCards.filter { !excluded.contains($0.slug) && Self.category(for: $0) == cat }
            if !items.isEmpty {
                groups.append((cat, Array(items.prefix(20))))
            }
        }
        return groups
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                // 顶部栏：关闭按钮 + 标题 + 「已连接 N 个」胶囊
                headerBar
                    .padding(.horizontal, 18)
                    .padding(.top, 16)
                    .padding(.bottom, 14)

                // 横向分类胶囊栏
                categoryStrip
                    .padding(.bottom, 10)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        if let actionError {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundStyle(.orange)
                                Text(actionError)
                                    .font(.system(size: 13))
                                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                                Spacer()
                                Button("关闭") { self.actionError = nil }
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(GrokTheme.accent)
                            }
                            .padding(12)
                            .background(GrokTheme.cardSurface(scheme))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        if store.loadingConnectors && store.connectorCatalog.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("正在同步服务器上的应用与插件…")
                                    .font(.system(size: 14))
                                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                        }

                        if !recommendedCards.isEmpty {
                            sectionBlock(title: "为你推荐", showChevron: true) {
                                ForEach(recommendedCards) { card in
                                    appRow(card, reasonOverride: recommendationReason(for: card))
                                }
                            }
                        }

                        if !featuredCards.isEmpty {
                            sectionBlock(title: "精选插件", showChevron: true) {
                                ForEach(featuredCards) { card in
                                    appRow(card, reasonOverride: nil)
                                }
                            }
                        }

                        ForEach(remainingByCategory, id: \.0.id) { cat, items in
                            if !items.isEmpty {
                                sectionBlock(
                                    title: trimmedSearch.isEmpty ? cat.rawValue : "搜索结果（\(items.count)）",
                                    showChevron: false
                                ) {
                                    ForEach(items) { card in
                                        appRow(card, reasonOverride: nil)
                                    }
                                }
                            }
                        }

                        // 服务端已接入的 MCP 服务器列表
                        if !store.mcpServers.isEmpty && (selectedCategory == .all || selectedCategory == .connected || selectedCategory == .developer) {
                            let matchedMCP = store.mcpServers.filter {
                                trimmedSearch.isEmpty || $0.name.localizedCaseInsensitiveContains(trimmedSearch)
                            }
                            if !matchedMCP.isEmpty {
                                sectionBlock(title: "MCP 服务", showChevron: false) {
                                    ForEach(matchedMCP) { server in
                                        mcpRow(server)
                                    }
                                }
                            }
                        }

                        if filteredCards.isEmpty && !trimmedSearch.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 28))
                                    .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                                Text("没有找到与「\(trimmedSearch)」匹配的应用")
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                        }

                        Color.clear.frame(height: 86)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable {
                    await store.loadConnectors(fresh: true)
                }
            }
            .background(GrokTheme.appBackground(scheme).ignoresSafeArea())

            // 底部悬浮搜索框：「搜索应用和技能」
            bottomSearchBar
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .background(
                    LinearGradient(
                        colors: [
                            GrokTheme.appBackground(scheme).opacity(0),
                            GrokTheme.appBackground(scheme).opacity(0.92),
                            GrokTheme.appBackground(scheme),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                )
        }
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(32)
        .task {
            await store.loadConnectors(fresh: true)
        }
        .sheet(
            isPresented: Binding(
                get: { activeAuthURL != nil },
                set: { if !$0 { activeAuthURL = nil } }
            ),
            onDismiss: {
                Task { await store.loadConnectors(fresh: true) }
            }
        ) {
            if let url = activeAuthURL {
                InAppSafariView(url: url)
                    .ignoresSafeArea()
            }
        }
        .confirmationDialog(
            managingCard?.label ?? "已连接应用",
            isPresented: Binding(
                get: { managingCard != nil },
                set: { if !$0 { managingCard = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let card = managingCard {
                Button("重新授权 / 添加账号") {
                    Task { await triggerAuthorize(card) }
                }
                Button("断开连接", role: .destructive) {
                    Task { await triggerDisconnect(card) }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            if let card = managingCard, let accounts = store.connectorStates[card.slug]?.accounts, !accounts.isEmpty {
                Text("当前已连接 \(accounts.count) 个账号。")
            }
        }
    }

    // MARK: - 顶部栏与分类条

    private var headerBar: some View {
        ZStack {
            Text("连接应用")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(GrokTheme.primaryInk(scheme))

            HStack {
                Button {
                    Haptics.light()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                        .frame(width: 38, height: 38)
                        .background(GrokTheme.raisedSurface(scheme))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    Haptics.light()
                    withAnimation(.easeInOut(duration: 0.18)) {
                        selectedCategory = (selectedCategory == .connected) ? .all : .connected
                    }
                } label: {
                    Text("已连接 \(store.connectedAppsCount) 个")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(selectedCategory == .connected ? (scheme == .dark ? Color.black : Color.white) : GrokTheme.primaryInk(scheme))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            selectedCategory == .connected
                                ? GrokTheme.primaryInk(scheme)
                                : (scheme == .dark ? Color(hex: 0x1E2028) : Color.white)
                        )
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(GrokTheme.hairline(scheme), lineWidth: 0.75)
                        )
                        .shadow(color: Color.black.opacity(scheme == .dark ? 0.25 : 0.06), radius: 8, y: 2)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AppCategory.allCases) { cat in
                    let active = selectedCategory == cat
                    Button {
                        Haptics.light()
                        withAnimation(.easeInOut(duration: 0.16)) {
                            selectedCategory = cat
                        }
                    } label: {
                        Text(cat.rawValue)
                            .font(.system(size: 14, weight: active ? .semibold : .medium))
                            .foregroundStyle(
                                active
                                    ? (scheme == .dark ? Color.black : Color.white)
                                    : GrokTheme.primaryInk(scheme)
                            )
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(active ? GrokTheme.primaryInk(scheme) : GrokTheme.raisedSurface(scheme))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
        }
    }

    // MARK: - 分区与应用行

    private func sectionBlock<Content: View>(title: String, showChevron: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                }
            }

            VStack(spacing: 16) {
                content()
            }
        }
    }

    private func appRow(_ card: ToolkitCard, reasonOverride: String?) -> some View {
        let connected = isConnected(card.slug)
        let busy = authorizingSlug == card.slug

        return HStack(spacing: 14) {
            AppBrandIconView(card: card)
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text(card.label)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .lineLimit(1)
                Text(reasonOverride ?? card.blurb)
                    .font(.system(size: 13.5))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            Button {
                Haptics.light()
                if connected {
                    managingCard = card
                } else {
                    Task { await triggerAuthorize(card) }
                }
            } label: {
                Group {
                    if busy {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 58, height: 32)
                    } else {
                        Text(connected ? "已连接" : "连接")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(connected ? GrokTheme.tertiaryInk(scheme) : GrokTheme.primaryInk(scheme))
                            .padding(.horizontal, 16)
                            .frame(height: 32)
                    }
                }
                .background(connected ? GrokTheme.cardSurface(scheme).opacity(0.85) : GrokTheme.raisedSurface(scheme))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(busy)
        }
    }

    private func mcpRow(_ server: MCPServerSummary) -> some View {
        let online = server.connected == true || server.status?.lowercased() == "connected"
        return HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color(hex: 0x1084FE).opacity(0.14))
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(GrokTheme.accent)
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text(server.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                    .lineLimit(1)
                Text(server.url ?? server.command ?? "MCP 扩展服务")
                    .font(.system(size: 13))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(online ? "已连接" : "已配置")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(online ? Color.green : GrokTheme.secondaryInk(scheme))
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(GrokTheme.cardSurface(scheme))
                .clipShape(Capsule())
        }
    }

    private var bottomSearchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(GrokTheme.secondaryInk(scheme))
            TextField("搜索应用和技能", text: $searchText)
                .font(.system(size: 15.5))
                .foregroundStyle(GrokTheme.primaryInk(scheme))
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(scheme == .dark ? Color(hex: 0x1B1D24).opacity(0.95) : Color.white.opacity(0.96))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(GrokTheme.hairline(scheme), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(scheme == .dark ? 0.35 : 0.08), radius: 12, y: 4)
    }

    // MARK: - 动作与分类辅助

    private func triggerAuthorize(_ card: ToolkitCard) async {
        authorizingSlug = card.slug
        actionError = nil
        defer { authorizingSlug = nil }
        do {
            if let url = try await store.startAuthorizeConnector(slug: card.slug) {
                activeAuthURL = url
            } else {
                await store.loadConnectors(fresh: true)
            }
        } catch {
            actionError = "\(card.label) 连接失败：\(error.localizedDescription)"
            Haptics.warning()
        }
    }

    private func triggerDisconnect(_ card: ToolkitCard) async {
        actionError = nil
        let firstAccount = store.connectorStates[card.slug]?.accounts?.first?.id
        do {
            try await store.disconnectConnector(slug: card.slug, accountId: firstAccount)
        } catch {
            actionError = "断开 \(card.label) 失败：\(error.localizedDescription)"
            Haptics.warning()
        }
    }

    private func recommendationReason(for card: ToolkitCard) -> String? {
        if isConnected("gmail") && ["outlook", "slack", "notion"].contains(card.slug.lowercased()) {
            return "因为你在使用 Gmail"
        }
        if isConnected("googlecalendar") && ["notion", "atlassian", "jira", "zoom"].contains(card.slug.lowercased()) {
            return "因为你在使用 Google Calendar"
        }
        return card.blurb
    }

    private static func category(for card: ToolkitCard) -> AppCategory {
        let slug = card.slug.lowercased()
        let cats = (card.categories ?? []).map { $0.lowercased() }.joined(separator: " ")

        if slug.contains("1password") || slug.contains("bitwarden") || slug.contains("lastpass") || cats.contains("security") || cats.contains("password") {
            return .passwordManager
        }
        if ["gmail", "outlook", "slack", "discord", "telegram", "whatsapp", "teams", "zoom", "twitter", "x"].contains(where: { slug.contains($0) }) || cats.contains("communication") || cats.contains("email") || cats.contains("messaging") {
            return .communication
        }
        if ["github", "gitlab", "linear", "jira", "atlassian", "vercel", "supabase", "cloudflare", "sentry", "docker"].contains(where: { slug.contains($0) }) || cats.contains("developer") || cats.contains("code") {
            return .developer
        }
        if ["figma", "canva", "youtube", "spotify", "unsplash", "dribbble", "loom"].contains(where: { slug.contains($0) }) || cats.contains("design") || cats.contains("media") || cats.contains("video") {
            return .designMedia
        }
        return .productivity
    }

    private static let fallbackCatalog: [ToolkitCard] = [
        ToolkitCard(slug: "gmail", label: "Gmail", blurb: "搜索、阅读、起草与管理邮件。", domain: "gmail.com", categories: ["communication"]),
        ToolkitCard(slug: "googledrive", label: "Google Drive", blurb: "搜索、阅读、创建与分享云端文件。", domain: "drive.google.com", categories: ["productivity"]),
        ToolkitCard(slug: "googlecalendar", label: "Google Calendar", blurb: "检索日程安排并创建会议邀请。", domain: "calendar.google.com", categories: ["productivity"]),
        ToolkitCard(slug: "outlook", label: "Outlook", blurb: "管理微软邮箱、联系人与会议日程。", domain: "outlook.com", categories: ["communication"]),
        ToolkitCard(slug: "notion", label: "Notion", blurb: "搜索页面与数据库，创建和更新文档记录。", domain: "notion.so", categories: ["productivity"]),
        ToolkitCard(slug: "slack", label: "Slack", blurb: "浏览频道动态、搜索记录并发送团队消息。", domain: "slack.com", categories: ["communication"]),
        ToolkitCard(slug: "atlassian", label: "Atlassian", blurb: "连接 Jira 与 Confluence 管理项目与文档。", domain: "atlassian.com", categories: ["developer"]),
        ToolkitCard(slug: "github", label: "GitHub", blurb: "管理代码仓库、Issue 与 Pull Request。", domain: "github.com", categories: ["developer"]),
        ToolkitCard(slug: "figma", label: "Figma", blurb: "读取设计稿组件、评论与切图资源。", domain: "figma.com", categories: ["design"]),
        ToolkitCard(slug: "1password", label: "1Password", blurb: "让助手安全调用已授权的账号凭据。", domain: "1password.com", categories: ["password"]),
    ]
}

/// 应用品牌图标视图：优先异步加载服务端 Logo，否则自动呈现精致品牌矢量徽章。
private struct AppBrandIconView: View {
    @Environment(\.colorScheme) private var scheme
    let card: ToolkitCard

    var body: some View {
        let style = brandStyle(for: card.slug)
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(style.bg.opacity(scheme == .dark ? 0.24 : 0.13))
            if let logo = card.logo, let url = URL(string: logo) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(6)
                    default:
                        fallbackGlyph(style)
                    }
                }
            } else {
                fallbackGlyph(style)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(GrokTheme.hairline(scheme), lineWidth: 0.6)
        )
    }

    private func fallbackGlyph(_ style: (symbol: String, bg: Color)) -> some View {
        Image(systemName: style.symbol)
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(style.bg)
    }

    private func brandStyle(for slug: String) -> (symbol: String, bg: Color) {
        let s = slug.lowercased()
        if s.contains("gmail") { return ("envelope.fill", Color(hex: 0xEA4335)) }
        if s.contains("drive") { return ("externaldrive.fill.badge.icloud", Color(hex: 0x34A853)) }
        if s.contains("calendar") { return ("calendar", Color(hex: 0x4285F4)) }
        if s.contains("outlook") { return ("tray.full.fill", Color(hex: 0x0078D4)) }
        if s.contains("notion") { return ("doc.richtext.fill", Color(hex: 0x111318)) }
        if s.contains("slack") { return ("number.square.fill", Color(hex: 0xE01E5A)) }
        if s.contains("atlassian") || s.contains("jira") { return ("triangle.fill", Color(hex: 0x0052CC)) }
        if s.contains("github") { return ("chevron.left.forwardslash.chevron.right", Color(hex: 0x24292F)) }
        if s.contains("figma") { return ("paintbrush.pointed.fill", Color(hex: 0xA259FF)) }
        if s.contains("1password") || s.contains("password") { return ("key.fill", Color(hex: 0x0094F5)) }
        if s.contains("linear") { return ("bolt.circle.fill", Color(hex: 0x5E6AD2)) }
        if s.contains("youtube") { return ("play.rectangle.fill", Color(hex: 0xFF0000)) }
        return ("app.connected.to.app.below.fill", GrokTheme.accent)
    }
}

/// 原生 App 内 Safari 授权浏览器（用于完成连接器 OAuth 登录并自动返回刷新状态）。
private struct InAppSafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.preferredControlTintColor = .label
        return controller
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
