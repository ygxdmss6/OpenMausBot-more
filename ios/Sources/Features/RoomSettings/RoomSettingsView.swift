import PhotosUI
import SwiftUI
import UIKit
import OpenMausBotCore

/// 群聊设置页：编辑群头像（系统相册上传或恢复成员拼贴）、切换默认回复模式、群公告、成员暂停与多话题切换。
struct RoomSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let groupId: String

    @State private var nameInput = ""
    @State private var descriptionInput = ""
    @State private var bulletinInput = ""
    @State private var responderKind = "everyone"
    @State private var responderBotId = ""
    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var saving = false
    @State private var statusMessage: String?
    @State private var editingModelBotId: String?
    @State private var editingComputerBotId: String?

    private var group: WireGroup? {
        store.groups.first(where: { $0.id == groupId })
    }

    private var members: [WireBot] {
        guard let group else { return [] }
        let map = Dictionary(uniqueKeysWithValues: store.bots.map { ($0.id, $0) })
        return group.memberIds.compactMap { map[$0] }
    }

    var body: some View {
        NavigationStack {
            if let group {
                Form {
                    Section {
                        HStack(spacing: 16) {
                            RoomAvatarView(group: group, members: members, size: 64)
                            VStack(alignment: .leading, spacing: 8) {
                                PhotosPicker(selection: $avatarPickerItem, matching: .images) {
                                    Label(group.avatarUrl != nil ? "更换群头像" : "上传自定义群头像", systemImage: "photo.badge.plus")
                                        .font(.system(size: 14.5, weight: .semibold))
                                }
                                if group.avatarUrl != nil {
                                    Button("恢复默认成员头像集合", role: .destructive) {
                                        Task { await clearAvatar() }
                                    }
                                    .font(.system(size: 13.5))
                                } else {
                                    Text("未上传时自动拼接前 6 位成员头像")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text("群聊头像")
                    }

                    Section("基本资料") {
                        TextField("群聊名称", text: $nameInput)
                        TextField("一句话简介（可选）", text: $descriptionInput)
                        TextField("群公告 / 共享指令", text: $bulletinInput, axis: .vertical)
                            .lineLimit(2...6)
                    }

                    Section {
                        Picker("回复方式", selection: $responderKind) {
                            Text("所有人看到，各自决定是否回复（并发）").tag("everyone")
                            Text("指定默认回复成员").tag("member")
                            Text("仅在被 @ 提及时回复").tag("mentions")
                        }
                        if responderKind == "member" {
                            Picker("默认回复人", selection: $responderBotId) {
                                ForEach(members) { member in
                                    Text(member.name).tag(member.id)
                                }
                            }
                        }
                    } header: {
                        Text("群聊响应模式")
                    } footer: {
                        Text("选择「所有人看到，各自决定是否回复」时，所有成员会真正并发读取消息，相关成员同时回复，无关成员自动静默。")
                    }

                    if let tasks = group.tasks, tasks.count > 1 {
                        Section("话题列表（点击切换）") {
                            ForEach(tasks.filter { $0.archivedAt == nil }) { task in
                                Button {
                                    Task {
                                        await store.switchGroupTask(groupId: group.id, threadId: task.threadId)
                                        dismiss()
                                    }
                                } label: {
                                    HStack {
                                        Text(task.title)
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if task.threadId == group.threadId {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(GrokTheme.accent)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Section {
                        ForEach(members) { member in
                            let held = group.holds?[member.id] != nil
                            HStack(spacing: 10) {
                                Button {
                                    Haptics.light()
                                    editingModelBotId = member.id
                                } label: {
                                    HStack(spacing: 10) {
                                        BotMascotView(
                                            bot: member,
                                            localShapeId: store.localMascotShape(for: member.id),
                                            size: 30,
                                            working: group.activeThreadSpeakerIds.contains(member.id)
                                        )
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(member.name)
                                                .font(.system(size: 15, weight: .medium))
                                                .foregroundStyle(.primary)
                                            Text(store.displayModelBadge(for: member))
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .buttonStyle(.grokLiquid(pressScale: 1.03, maxStretch: 0.14, maxShift: 5, cornerRadius: 10))
                                Spacer()
                                Button {
                                    Haptics.light()
                                    editingComputerBotId = member.id
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "desktopcomputer")
                                            .font(.system(size: 11.5, weight: .semibold))
                                        Text(store.computerPlaceShortLabel(for: member))
                                            .font(.system(size: 11.5, weight: .medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(GrokTheme.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(GrokTheme.accent.opacity(0.12))
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.grokLiquid(cornerRadius: 999))

                                GlisseLiquidSwitch(
                                    isOn: Binding(
                                        get: { !held },
                                        set: { active in
                                            Task { await store.setGroupHold(groupId: group.id, botId: member.id, held: !active) }
                                        }
                                    )
                                )
                            }
                        }
                    } header: {
                        Text("群成员（\(members.count)）")
                    } footer: {
                        Text("轻点任意成员可切换它的模型与回复速度；右侧开关可临时暂停该成员发言。")
                    }

                    if let statusMessage {
                        Section {
                            Text(statusMessage)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .navigationTitle("群聊设置")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(saving ? "保存中…" : "保存") {
                            Task { await saveChanges() }
                        }
                        .disabled(saving)
                    }
                }
                .onAppear {
                    nameInput = group.name
                    descriptionInput = group.description ?? ""
                    bulletinInput = group.bulletin ?? ""
                    responderKind = group.defaultResponder.kind
                    responderBotId = group.defaultResponder.botId ?? members.first?.id ?? ""
                }
                .onChange(of: avatarPickerItem) { _, item in
                    guard let item else { return }
                    Task { await uploadAvatar(item) }
                }
                .sheet(
                    isPresented: Binding(
                        get: { editingModelBotId != nil },
                        set: { if !$0 { editingModelBotId = nil } }
                    )
                ) {
                    if let bid = editingModelBotId {
                        BotModelSheet(botId: bid)
                    }
                }
                .sheet(
                    isPresented: Binding(
                        get: { editingComputerBotId != nil },
                        set: { if !$0 { editingComputerBotId = nil } }
                    )
                ) {
                    if let bid = editingComputerBotId {
                        BotComputerSheet(botId: bid, initialTab: .screen)
                    }
                }
            } else {
                Text("群聊不存在")
            }
        }
    }

    private func saveChanges() async {
        saving = true
        defer { saving = false }
        let responder: GroupDefaultResponder
        switch responderKind {
        case "member":
            responder = .member(responderBotId.isEmpty ? (members.first?.id ?? "") : responderBotId)
        case "mentions":
            responder = .mentions
        default:
            responder = .everyone
        }
        do {
            try await store.updateGroup(
                groupId: groupId,
                patch: GroupPatchPayload(
                    name: nameInput.trimmingCharacters(in: .whitespacesAndNewlines),
                    description: descriptionInput.trimmingCharacters(in: .whitespacesAndNewlines),
                    bulletin: bulletinInput,
                    defaultResponder: responder
                )
            )
            statusMessage = "已保存并同步到服务端"
            dismiss()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func uploadAvatar(_ item: PhotosPickerItem) async {
        saving = true
        defer {
            saving = false
            avatarPickerItem = nil
        }
        guard let raw = try? await item.loadTransferable(type: Data.self) else { return }
        let payload = UIImage(data: raw)?.jpegData(compressionQuality: 0.85) ?? raw
        do {
            let uploaded = try await store.uploadImageData(payload, mime: "image/jpeg")
            try await store.updateGroup(groupId: groupId, patch: GroupPatchPayload(avatarUrl: uploaded.attachmentURLPath))
            statusMessage = "群头像已更新"
        } catch {
            statusMessage = "上传失败：\(error.localizedDescription)"
        }
    }

    private func clearAvatar() async {
        saving = true
        defer { saving = false }
        do {
            try await store.updateGroup(groupId: groupId, patch: GroupPatchPayload(clearAvatarUrl: true))
            statusMessage = "已恢复默认成员头像集合"
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

/// 新建群聊弹窗（默认采用全员自主决定 + 并发回复模式）。
struct NewGroupSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var selectedBotIds: Set<String> = []
    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var uploadedAvatarUrl: String?
    @State private var creating = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("群聊名称与头像") {
                    TextField("群聊名称（留空自动生成）", text: $name)
                    PhotosPicker(selection: $avatarPickerItem, matching: .images) {
                        Label(uploadedAvatarUrl != nil ? "已选择自定义头像（点击更换）" : "上传群头像（可选）", systemImage: "photo")
                    }
                }

                Section("选择成员（至少 2 个，已选 \(selectedBotIds.count)）") {
                    ForEach(store.bots) { bot in
                        Button {
                            if selectedBotIds.contains(bot.id) {
                                selectedBotIds.remove(bot.id)
                            } else {
                                selectedBotIds.insert(bot.id)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                BotMascotView(bot: bot, size: 28)
                                Text(bot.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: selectedBotIds.contains(bot.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedBotIds.contains(bot.id) ? GrokTheme.accent : .secondary)
                            }
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("新建群聊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(creating ? "创建中…" : "创建") {
                        Task { await create() }
                    }
                    .disabled(creating || selectedBotIds.count < 2)
                }
            }
            .onChange(of: avatarPickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let raw = try? await item.loadTransferable(type: Data.self) {
                        let data = UIImage(data: raw)?.jpegData(compressionQuality: 0.85) ?? raw
                        if let uploaded = try? await store.uploadImageData(data, mime: "image/jpeg") {
                            uploadedAvatarUrl = uploaded.attachmentURLPath
                        }
                    }
                    avatarPickerItem = nil
                }
            }
        }
    }

    private func create() async {
        creating = true
        defer { creating = false }
        let orderedIds = store.bots.map(\.id).filter { selectedBotIds.contains($0) }
        do {
            _ = try await store.createGroup(
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                memberIds: orderedIds,
                avatarUrl: uploadedAvatarUrl,
                defaultResponder: .everyone
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 应用设置页：外观模式、局域网高速直连竞速、一键全员回话提速与缓存清理。
struct SettingsSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var lanEndpointInput = ""
    @State private var busyAction = false
    @State private var feedbackText: String?
    @State private var showingFleetComputers = false

    var body: some View {
        @Bindable var bindableStore = store
        NavigationStack {
            Form {
                Section {
                    Button {
                        Haptics.light()
                        showingFleetComputers = true
                    } label: {
                        HStack {
                            Label("云电脑与 Bot 工作位置", systemImage: "desktopcomputer")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                } header: {
                    Text("电脑与云端桌面")
                } footer: {
                    Text("集中查看各 Bot 当前使用的电脑（这台 Mac / 云端桌面 / 私有桌面 / 浏览器），管理运行中的云端桌面并一键休眠。")
                }

                Section {
                    GlissePlaygroundCard()
                    GlisseSegmentedControl(
                        items: AppAppearance.allCases,
                        selection: $bindableStore.appearance,
                        title: { item in
                            switch item {
                            case .system: return "自动"
                            case .daylight: return "浅色"
                            case .midnight: return "午夜"
                            }
                        },
                        horizontalPadding: 8,
                        verticalPadding: 7
                    )
                    .padding(.vertical, 4)
                } header: {
                    Text("液态玻璃与外观主题")
                } footer: {
                    Text("全应用按钮、悬浮栏、分段透镜与开关均已搭载 Glisse 风格液态玻璃折射与果冻弹簧物理效果，可在上方卡片按住拖动透镜实时体验。")
                }

                Section {
                    Button {
                        Task { await boostAll(level: "medium", label: "均衡提速（Medium + Fast）") }
                    } label: {
                        Label("全员切换为均衡提速（推荐）", systemImage: "gauge.with.needle")
                    }
                    .disabled(busyAction)

                    Button {
                        Task { await boostAll(level: "low", label: "极致秒回（Low + Fast）") }
                    } label: {
                        Label("全员切换为极致秒回（最快）", systemImage: "bolt.fill")
                    }
                    .disabled(busyAction)
                } header: {
                    Text("一键回话加速")
                } footer: {
                    Text("自动把各 Bot 的 Codex 升级为 Fast 极速通道，并将深度思考（High / Extra）降至更快挡位；之后仍可在任意单聊页顶部或群成员列表中单独微调。")
                }

                if let active = store.activeProfile {
                    Section {
                        LabeledContent("名称", value: active.name)
                        LabeledContent("当前线路", value: store.activeEndpointURL ?? active.baseURL)
                        if let rtt = store.activeEndpointRTTMs {
                            LabeledContent("当前延迟", value: "\(rtt) ms")
                        }
                        if !active.fallbackURLs.isEmpty {
                            ForEach(active.fallbackURLs, id: \.self) { url in
                                HStack {
                                    Text(url)
                                        .font(.system(size: 13, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button("移除", role: .destructive) {
                                        store.removeFallbackEndpoint(url)
                                    }
                                    .font(.system(size: 12.5))
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            TextField("局域网直连地址，如 192.168.1.10:8799", text: $lanEndpointInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                            Button("添加并测速") {
                                Task { await addLANEndpoint() }
                            }
                            .disabled(busyAction || lanEndpointInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        Button("立即竞速切换最快线路") {
                            Task {
                                busyAction = true
                                await store.reselectFastestEndpoint()
                                busyAction = false
                                if let rtt = store.activeEndpointRTTMs {
                                    feedbackText = "已切至最快线路（\(store.activeEndpointURL ?? "")，延迟 \(rtt) ms）"
                                }
                                Haptics.success()
                            }
                        }
                        .disabled(busyAction)
                    } header: {
                        Text("服务器与局域网高速直连")
                    } footer: {
                        Text("在寝室 / 家里同 Wi-Fi 下添加电脑的局域网地址后，App 会并发竞速优先走 2ms 局域网直连，出门切 5G 自动无缝切回公网域名。")
                    }
                }

                if let feedbackText {
                    Section {
                        Text(feedbackText)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }

                Section("存储与会话") {
                    Button("清空图片缓存") {
                        store.clearImageCache()
                        feedbackText = "图片缓存已清空"
                        Haptics.light()
                    }
                    Button("断开并退出当前服务器", role: .destructive) {
                        store.signOutCurrentServer()
                        dismiss()
                    }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showingFleetComputers) {
                BotComputerSheet(botId: store.heroBot?.id, initialTab: .fleet)
            }
        }
    }

    private func boostAll(level: String, label: String) async {
        busyAction = true
        defer { busyAction = false }
        let changed = await store.applyFastSpeedToAllBots(targetLevel: level)
        feedbackText = changed > 0
            ? "已将 \(changed) 个 Bot 切换为「\(label)」，马上对话即可感受提速。"
            : "当前所有 Bot 均已处于该速度挡位。"
    }

    private func addLANEndpoint() async {
        let raw = lanEndpointInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        busyAction = true
        defer { busyAction = false }
        do {
            try await store.addFallbackEndpoint(raw)
            lanEndpointInput = ""
            if let rtt = store.activeEndpointRTTMs {
                feedbackText = "已添加直连线路，当前命中 \(store.activeEndpointURL ?? raw)（延迟 \(rtt) ms）"
            } else {
                feedbackText = "已保存备用直连线路，同局域网下将自动优先使用。"
            }
            Haptics.success()
        } catch {
            feedbackText = error.localizedDescription
            Haptics.warning()
        }
    }
}
