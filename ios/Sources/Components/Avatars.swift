import SwiftUI
import UIKit
import OpenMausBotCore

/// 自动带 Bearer 鉴权的原生异步图片视图。
struct AuthenticatedImageView<Placeholder: View>: View {
    @Environment(AppStore.self) private var store
    let path: String
    let contentMode: ContentMode
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var uiImage: UIImage?

    var body: some View {
        Group {
            if let uiImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: path) {
            uiImage = await store.loadImage(path: path)
        }
    }
}

/// 纯矢量几何吉祥物头像（与桌面端风格一致，支持自定义图片头像及思考呼吸光环）。
struct BotMascotView: View {
    let name: String
    let color: MausColor
    let customBodyHex: String?
    let avatarUrl: String?
    let size: CGFloat
    var working: Bool = false

    @State private var pulse = false

    init(
        bot: WireBot,
        size: CGFloat = 36,
        working: Bool = false
    ) {
        self.name = bot.name
        self.color = bot.color
        self.customBodyHex = bot.mascotBodyColor
        self.avatarUrl = bot.avatarUrl
        self.size = size
        self.working = working
    }

    init(
        name: String,
        colorName: String?,
        avatarUrl: String? = nil,
        size: CGFloat = 24,
        working: Bool = false
    ) {
        self.name = name
        self.color = MausColor(rawValue: colorName ?? "") ?? .blue
        self.customBodyHex = nil
        self.avatarUrl = avatarUrl
        self.size = size
        self.working = working
    }

    private var tint: Color {
        GrokTheme.color(for: color, customHex: customBodyHex)
    }

    var body: some View {
        ZStack {
            if working {
                Circle()
                    .stroke(tint.opacity(pulse ? 0.25 : 0.72), lineWidth: max(1.5, size * 0.08))
                    .frame(width: size + 5, height: size + 5)
                    .scaleEffect(pulse ? 1.07 : 0.98)
                    .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: pulse)
            }

            if let avatarUrl, !avatarUrl.isEmpty {
                AuthenticatedImageView(path: avatarUrl, contentMode: .fill) {
                    vectorMascot
                }
                .frame(width: size, height: size)
                .clipShape(Circle())
            } else {
                vectorMascot
            }
        }
        .frame(width: size, height: size)
        .onAppear {
            if working { pulse = true }
        }
        .onChange(of: working) { _, nowWorking in
            pulse = nowWorking
        }
    }

    private var vectorMascot: some View {
        ZStack {
            // 柔和云朵/圆润方圆体底色
            RoundedRectangle(cornerRadius: size * 0.36, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(0.92), tint],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.36, style: .continuous)
                        .stroke(Color.white.opacity(0.28), lineWidth: 0.75)
                )

            // 灵动极简双眸与笑弧
            VStack(spacing: size * 0.08) {
                HStack(spacing: size * 0.20) {
                    Circle()
                        .fill(Color.white.opacity(0.96))
                        .frame(width: max(2.2, size * 0.14), height: max(2.2, size * 0.14))
                    Circle()
                        .fill(Color.white.opacity(0.96))
                        .frame(width: max(2.2, size * 0.14), height: max(2.2, size * 0.14))
                }
                Capsule()
                    .fill(Color.white.opacity(0.88))
                    .frame(width: max(3.5, size * 0.24), height: max(1.4, size * 0.075))
            }
            .offset(y: working ? (pulse ? -size * 0.04 : size * 0.02) : 0)
            .animation(working ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default, value: pulse)
        }
        .frame(width: size, height: size)
    }
}

/// 群聊头像：支持自定义上传头像，否则按 1~6 宫格拼接群成员头像（超出 6 人部分不显示）。
struct RoomAvatarView: View {
    @Environment(\.colorScheme) private var scheme
    let group: WireGroup
    let members: [WireBot]
    let size: CGFloat
    var working: Bool = false

    private var activeSpeakerSet: Set<String> {
        Set(group.activeThreadSpeakerIds)
    }

    var body: some View {
        let radius = size * 0.28
        Group {
            if let avatarUrl = group.avatarUrl, !avatarUrl.isEmpty {
                AuthenticatedImageView(path: avatarUrl, contentMode: .fill) {
                    collageView
                }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            } else {
                collageView
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(working ? GrokTheme.accent.opacity(0.65) : GrokTheme.hairline(scheme), lineWidth: working ? 1.5 : 0.75)
        )
    }

    private var collageView: some View {
        let visible = Array(members.prefix(RoomAvatarGridPlan.maxVisibleMembers))
        let plan = RoomAvatarGridPlan.plan(memberCount: visible.count)
        let pad = max(2.5, size * 0.09)
        let gap = max(1.5, size * 0.05)
        let cellW = (size - pad * 2 - gap * CGFloat(max(0, plan.columns - 1))) / CGFloat(max(1, plan.columns))
        let cellH = (size - pad * 2 - gap * CGFloat(max(0, plan.rowCount - 1))) / CGFloat(max(1, plan.rowCount))
        let tileSize = max(8, min(cellW, cellH))

        return ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(GrokTheme.raisedSurface(scheme))

            if visible.isEmpty {
                Image(systemName: "person.3.fill")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
            } else {
                VStack(spacing: gap) {
                    ForEach(Array(plan.rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: gap) {
                            ForEach(row, id: \.self) { index in
                                let bot = visible[index]
                                BotMascotView(
                                    bot: bot,
                                    size: tileSize,
                                    working: activeSpeakerSet.contains(bot.id)
                                )
                            }
                        }
                    }
                }
                .padding(pad)
            }
        }
        .frame(width: size, height: size)
    }
}
