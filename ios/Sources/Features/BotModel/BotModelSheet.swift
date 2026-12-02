import SwiftUI
import OpenMausBotCore

/// Bot 模型与回复速度切换页：支持切换任意已就绪引擎、选择模型（含 ⚡ Fast 极速通道）与调整思考深度（极速/均衡/深度/超深）。
struct BotModelSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let botId: String

    @State private var selectedInstanceId: String = ""
    @State private var selectedModelId: String = ""
    @State private var selectedEffort: String?
    @State private var selectedVariant: String?
    @State private var saving = false
    @State private var errorMessage: String?

    private var bot: WireBot? {
        store.bots.first(where: { $0.id == botId })
    }

    private var instances: [WireInstance] {
        store.availableInstances
    }

    private var currentInstance: WireInstance? {
        instances.first(where: { $0.instanceId == selectedInstanceId }) ?? instances.first
    }

    private var currentOptions: [WireModelOption] {
        currentInstance?.models?.options ?? []
    }

    private var currentModelOption: WireModelOption? {
        currentOptions.first(where: { $0.id == selectedModelId }) ?? currentOptions.first
    }

    private var availableVariants: [WireModelVariant] {
        currentModelOption?.variants ?? []
    }

    private var availableEfforts: [String] {
        if !availableVariants.isEmpty { return [] }
        return currentModelOption?.effortLevels ?? currentInstance?.capabilities?.effortLevels ?? []
    }

    private var isCurrentlySlow: Bool {
        let level = (selectedVariant ?? selectedEffort ?? "").lowercased()
        let isHigh = level == "high" || level == "xhigh" || level == "max" || level == "ultra"
        let hasPriorityFast = currentOptions.contains(where: { $0.id == "\(selectedModelId)+priority" })
        return isHigh || hasPriorityFast
    }

    var body: some View {
        NavigationStack {
            Group {
                if let bot {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            // 顶部 Bot 身份卡
                            HStack(spacing: 12) {
                                BotMascotView(
                                    bot: bot,
                                    localShapeId: store.localMascotShape(for: bot.id),
                                    size: 46,
                                    working: bot.isWorking
                                )
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(bot.name)
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                                    Text("当前：\(store.displayModelBadge(for: bot))")
                                        .font(.system(size: 13))
                                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                }
                                Spacer()
                            }
                            .padding(14)
                            .background(GrokTheme.cardSurface(scheme))
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                            // 一键提速快捷卡
                            fastBoostCard(for: bot)

                            if store.loadingInstances && instances.isEmpty {
                                HStack(spacing: 10) {
                                    ProgressView()
                                    Text("正在读取服务器上的可用模型…")
                                        .font(.system(size: 14))
                                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 28)
                            } else {
                                // 1. 引擎选择
                                if instances.count > 1 {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text("AI 引擎")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(GrokTheme.secondaryInk(scheme))

                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 8) {
                                                ForEach(instances) { inst in
                                                    let active = inst.instanceId == (currentInstance?.instanceId ?? "")
                                                    Button {
                                                        Haptics.light()
                                                        selectInstance(inst)
                                                    } label: {
                                                        Text(inst.displayName)
                                                            .font(.system(size: 14, weight: active ? .semibold : .medium))
                                                            .foregroundStyle(active ? (scheme == .dark ? .black : .white) : GrokTheme.primaryInk(scheme))
                                                            .padding(.horizontal, 14)
                                                            .padding(.vertical, 8)
                                                            .background(active ? GrokTheme.primaryInk(scheme) : GrokTheme.raisedSurface(scheme))
                                                            .clipShape(Capsule())
                                                    }
                                                    .buttonStyle(.grokLiquid(cornerRadius: 999))
                                                }
                                            }
                                        }
                                    }
                                }

                                // 2. 思考深度 / 回复速度挡位（放模型列表前面方便一眼调快）
                                if !availableVariants.isEmpty {
                                    speedLevelSection(
                                        title: "思考深度与回话速度",
                                        items: availableVariants.map { ($0.id, speedOptionTitle($0.id, fallback: $0.label)) },
                                        selected: selectedVariant ?? availableVariants.first?.id ?? "",
                                        onPick: { picked in
                                            selectedVariant = picked
                                            selectedEffort = nil
                                        }
                                    )
                                } else if !availableEfforts.isEmpty {
                                    speedLevelSection(
                                        title: "推理强度与回话速度",
                                        items: availableEfforts.map { ($0, speedOptionTitle($0, fallback: $0)) },
                                        selected: selectedEffort ?? "medium",
                                        onPick: { picked in
                                            selectedEffort = picked
                                            selectedVariant = nil
                                        }
                                    )
                                }

                                // 3. 模型列表
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("选择模型")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(GrokTheme.secondaryInk(scheme))

                                    VStack(spacing: 0) {
                                        ForEach(Array(currentOptions.enumerated()), id: \.element.id) { idx, option in
                                            let active = option.id == selectedModelId
                                            Button {
                                                Haptics.light()
                                                selectModel(option)
                                            } label: {
                                                HStack(spacing: 10) {
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        HStack(spacing: 6) {
                                                            Text(option.label)
                                                                .font(.system(size: 15.5, weight: active ? .semibold : .regular))
                                                                .foregroundStyle(GrokTheme.primaryInk(scheme))
                                                            if option.isFastTier {
                                                                Label("极速通道", systemImage: "bolt.fill")
                                                                    .font(.system(size: 11, weight: .semibold))
                                                                    .foregroundStyle(.orange)
                                                                    .padding(.horizontal, 7)
                                                                    .padding(.vertical, 2)
                                                                    .background(Color.orange.opacity(0.14))
                                                                    .clipShape(Capsule())
                                                            }
                                                        }
                                                        Text(option.id)
                                                            .font(.system(size: 12, design: .monospaced))
                                                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                                                    }
                                                    Spacer()
                                                    if active {
                                                        Image(systemName: "checkmark.circle.fill")
                                                            .font(.system(size: 20))
                                                            .foregroundStyle(GrokTheme.accent)
                                                    }
                                                }
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 12)
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.grokLiquid(pressScale: 1.03, maxStretch: 0.14, maxShift: 5, cornerRadius: 12))

                                            if idx < currentOptions.count - 1 {
                                                Divider()
                                                    .overlay(GrokTheme.hairline(scheme))
                                                    .padding(.leading, 14)
                                            }
                                        }
                                    }
                                    .background(GrokTheme.cardSurface(scheme))
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                            }

                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.red)
                            }
                        }
                        .padding(18)
                    }
                    .background(GrokTheme.appBackground(scheme).ignoresSafeArea())
                    .navigationTitle("模型与回话速度")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { dismiss() }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button(saving ? "保存中…" : "应用") {
                                Task { await saveSelection() }
                            }
                            .fontWeight(.semibold)
                            .disabled(saving || selectedInstanceId.isEmpty || selectedModelId.isEmpty)
                        }
                    }
                    .task {
                        if store.instances.isEmpty {
                            await store.loadInstances()
                        }
                        syncFromBot(bot)
                    }
                } else {
                    Text("未找到该 Bot")
                }
            }
        }
        .presentationCornerRadius(28)
    }

    // MARK: - 一键提速卡片

    private func fastBoostCard(for bot: WireBot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.orange)
                Text("回话提速建议")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Spacer()
                if isCurrentlySlow {
                    Text("可明显提速")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.orange)
                }
            }

            Text("深度（High / Extra）思考会先在后台推演 15~40 秒再吐字；日常对话切为「均衡」或「极速」+ Fast 通道，响应可快 3~5 倍。")
                .font(.system(size: 12.5))
                .foregroundStyle(GrokTheme.secondaryInk(scheme))

            HStack(spacing: 10) {
                Button {
                    Task { await quickApplySpeed(bot: bot, level: "medium") }
                } label: {
                    Label("均衡提速", systemImage: "gauge.with.needle")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(GrokTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.grokLiquid(pressScale: 1.06, maxStretch: 0.24, maxShift: 8, cornerRadius: 999))
                .disabled(saving)

                Button {
                    Task { await quickApplySpeed(bot: bot, level: "low") }
                } label: {
                    Label("极致秒回", systemImage: "bolt.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(GrokTheme.raisedSurface(scheme))
                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                        .clipShape(Capsule())
                }
                .buttonStyle(.grokLiquid(pressScale: 1.06, maxStretch: 0.24, maxShift: 8, cornerRadius: 999))
                .disabled(saving)
            }
        }
        .padding(14)
        .background(GrokTheme.cardSurface(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.orange.opacity(isCurrentlySlow ? 0.35 : 0.14), lineWidth: 1)
        )
    }

    private func speedLevelSection(
        title: String,
        items: [(id: String, label: String)],
        selected: String,
        onPick: @escaping (String) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(GrokTheme.secondaryInk(scheme))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items, id: \.id) { item in
                        let active = selected == item.id
                        Button {
                            Haptics.light()
                            onPick(item.id)
                        } label: {
                            Text(item.label)
                                .font(.system(size: 13.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? .white : GrokTheme.primaryInk(scheme))
                                .padding(.horizontal, 13)
                                .padding(.vertical, 8)
                                .background(active ? GrokTheme.accent : GrokTheme.raisedSurface(scheme))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.grokLiquid(cornerRadius: 999))
                    }
                }
            }
        }
    }

    private func speedOptionTitle(_ id: String, fallback: String) -> String {
        switch id.lowercased() {
        case "low": return "⚡ 极速 (Low)"
        case "medium": return "均衡 (Medium)"
        case "high": return "深度 (High)"
        case "xhigh": return "超深 (Extra)"
        case "max": return "极限 (Max)"
        case "ultra": return "满血 (Ultra)"
        default: return fallback
        }
    }

    // MARK: - 状态同步与提交

    private func syncFromBot(_ bot: WireBot) {
        if let sel = bot.modelSelection {
            selectedInstanceId = sel.instanceId
            selectedModelId = sel.model
            selectedEffort = sel.effort
            selectedVariant = sel.variant
        } else if let firstInst = instances.first {
            selectInstance(firstInst)
        }
    }

    private func selectInstance(_ inst: WireInstance) {
        selectedInstanceId = inst.instanceId
        let defaultId = inst.models?.default ?? inst.models?.options.first?.id ?? ""
        if let opt = inst.models?.options.first(where: { $0.id == defaultId }) ?? inst.models?.options.first {
            selectModel(opt)
        } else {
            selectedModelId = defaultId
            selectedEffort = nil
            selectedVariant = nil
        }
    }

    private func selectModel(_ opt: WireModelOption) {
        selectedModelId = opt.id
        if let variants = opt.variants, !variants.isEmpty {
            if let cur = selectedVariant, variants.contains(where: { $0.id == cur }) {
                selectedVariant = cur
            } else {
                selectedVariant = variants.first(where: { $0.id == "medium" })?.id ?? variants.first?.id
            }
            selectedEffort = nil
        } else if let efforts = opt.effortLevels ?? currentInstance?.capabilities?.effortLevels, !efforts.isEmpty {
            if let cur = selectedEffort, efforts.contains(cur) {
                selectedEffort = cur
            } else {
                selectedEffort = efforts.contains("medium") ? "medium" : efforts.first
            }
            selectedVariant = nil
        } else {
            selectedEffort = nil
            selectedVariant = nil
        }
    }

    private func quickApplySpeed(bot: WireBot, level: String) async {
        guard let fast = store.recommendedFastSelection(for: bot, targetLevel: level) else { return }
        selectedInstanceId = fast.instanceId
        selectedModelId = fast.model
        selectedEffort = fast.effort
        selectedVariant = fast.variant
        await saveSelection()
    }

    private func saveSelection() async {
        saving = true
        errorMessage = nil
        defer { saving = false }
        let selection = ModelSelection(
            instanceId: selectedInstanceId,
            model: selectedModelId,
            effort: selectedEffort,
            variant: selectedVariant
        )
        do {
            try await store.updateBotModel(botId: botId, selection: selection)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }
}
