import SwiftUI
import UIKit
import OpenMausBotCore

/// 自动带 Bearer 鉴权的原生异步图片视图（优先同步命中内存缓存，滚屏零闪屏、零高度跳变）。
struct AuthenticatedImageView<Placeholder: View>: View {
    @Environment(AppStore.self) private var store
    let path: String
    let contentMode: ContentMode
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var uiImage: UIImage?

    var body: some View {
        let resolved = uiImage ?? store.cachedImage(for: path)
        Group {
            if let resolved {
                Image(uiImage: resolved)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: path) {
            if let hit = store.cachedImage(for: path) {
                if uiImage == nil { uiImage = hit }
                return
            }
            uiImage = await store.loadImage(path: path)
        }
    }
}

/// 13 款圆润有机几何吉祥物轮廓（完整对应创建新 Bot 5+5+3 造型矩阵与服务端 mascotBody 枚举）。
enum MascotSilhouette: String, CaseIterable, Identifiable {
    // 第一排（5 个）
    case circle      // 圆球
    case cloud       // 软萌云朵
    case squircle    // 斜角菱方
    case fourPoint   // 四叶菱星
    case clover      // 四叶花云
    // 第二排（5 个）
    case heart       // 歪头爱心
    case flower      // 六瓣小花
    case drop        // 圆润水滴
    case capsule     // 斜躺胶囊
    case triangle    // 圆角三角 / 游标
    // 第三排（3 个）
    case shield      // 小屋五边形
    case star        // 圆润六角星
    case hexagon     // 圆角六边形

    var id: String { rawValue }

    /// 映射至服务端 `MASCOT_BODY_IDS` 合法值，保证 100% 跨端兼容不报错。
    var serverBodyId: String {
        switch self {
        case .circle: return "circle"
        case .cloud, .clover, .flower: return "blob"
        case .squircle: return "squircle"
        case .fourPoint: return "diamond"
        case .heart, .drop: return "drop"
        case .capsule: return "capsule"
        case .triangle: return "cursor"
        case .shield: return "shield"
        case .star: return "star"
        case .hexagon: return "hexagon"
        }
    }

    static func resolve(localShape: String?, serverBody: String?, seed: String) -> MascotSilhouette {
        if let localShape, let match = MascotSilhouette(rawValue: localShape) {
            return match
        }
        if let serverBody {
            switch serverBody.lowercased() {
            case "circle": return .circle
            case "blob": return .cloud
            case "squircle": return .squircle
            case "diamond": return .fourPoint
            case "drop": return .drop
            case "capsule": return .capsule
            case "cursor": return .triangle
            case "shield": return .shield
            case "star": return .star
            case "hexagon": return .hexagon
            default: break
            }
        }
        // 没有指定造型时按 bot 名称/ID 稳定分配到精选基础造型，让对话列表自然灵动
        let defaults: [MascotSilhouette] = [.circle, .drop, .triangle, .cloud, .squircle, .clover, .hexagon, .capsule]
        let hash = seed.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        return defaults[abs(hash) % defaults.count]
    }
}

/// 创建新 Bot 页 12 款色盘（6 × 2），每项同时提供合法 `#rrggbb` 与兼容的 `MausColor`。
struct BotPaletteSwatch: Identifiable, Equatable {
    let id: String
    let hex: String
    let mausColor: MausColor
    let faceIsDark: Bool

    var color: Color { Color(hexString: hex) ?? .blue }

    static let all: [BotPaletteSwatch] = [
        // 第 1 排
        BotPaletteSwatch(id: "obsidian", hex: "#0b0c0f", mausColor: .chrome, faceIsDark: false),
        BotPaletteSwatch(id: "cocoa", hex: "#825634", mausColor: .orange, faceIsDark: false),
        BotPaletteSwatch(id: "crimson", hex: "#ff2647", mausColor: .red, faceIsDark: false),
        BotPaletteSwatch(id: "tangerine", hex: "#ff5a00", mausColor: .orange, faceIsDark: false),
        BotPaletteSwatch(id: "amber", hex: "#ff9900", mausColor: .yellow, faceIsDark: false),
        BotPaletteSwatch(id: "sunflower", hex: "#ffd400", mausColor: .yellow, faceIsDark: true),
        // 第 2 排
        BotPaletteSwatch(id: "emerald", hex: "#00c85b", mausColor: .green, faceIsDark: false),
        BotPaletteSwatch(id: "mint", hex: "#00b89c", mausColor: .teal, faceIsDark: false),
        BotPaletteSwatch(id: "azure", hex: "#0088ff", mausColor: .blue, faceIsDark: false),
        BotPaletteSwatch(id: "lavender", hex: "#9365ff", mausColor: .purple, faceIsDark: false),
        BotPaletteSwatch(id: "magenta", hex: "#ff2689", mausColor: .pink, faceIsDark: false),
        BotPaletteSwatch(id: "slate", hex: "#7c8087", mausColor: .silver, faceIsDark: false),
    ]
}

/// 纯矢量平滑有机几何轮廓绘制器。
struct OrganicMascotShape: Shape {
    let silhouette: MascotSilhouette

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let cx = rect.midX
        let cy = rect.midY
        let r = min(w, h) * 0.48

        switch silhouette {
        case .circle:
            return Path(ellipseIn: rect.insetBy(dx: w * 0.04, dy: h * 0.04))

        case .cloud:
            var path = Path()
            let lobes: [(CGFloat, CGFloat, CGFloat)] = [
                (0.32, 0.44, 0.25),
                (0.54, 0.34, 0.27),
                (0.71, 0.50, 0.23),
                (0.56, 0.66, 0.24),
                (0.35, 0.64, 0.22),
            ]
            for (x, y, rad) in lobes {
                let d = min(w, h) * rad * 2
                path.addEllipse(in: CGRect(x: rect.minX + w * x - d / 2, y: rect.minY + h * y - d / 2, width: d, height: d))
            }
            return path

        case .squircle:
            let inset = rect.insetBy(dx: w * 0.10, dy: h * 0.10)
            let base = Path(roundedRect: inset, cornerRadius: min(w, h) * 0.22, style: .continuous)
            return rotated(base, by: .degrees(-12), around: CGPoint(x: cx, y: cy))

        case .fourPoint:
            return smoothStarPath(center: CGPoint(x: cx, y: cy), points: 4, outerRadius: r * 1.04, innerRadius: r * 0.60, rotation: -.pi / 2)

        case .clover:
            var path = Path()
            let offset = r * 0.36
            let lobeR = r * 0.54
            for angle in [Double.pi * 0.25, Double.pi * 0.75, Double.pi * 1.25, Double.pi * 1.75] {
                let px = cx + CGFloat(cos(angle)) * offset
                let py = cy + CGFloat(sin(angle)) * offset
                path.addEllipse(in: CGRect(x: px - lobeR, y: py - lobeR, width: lobeR * 2, height: lobeR * 2))
            }
            path.addEllipse(in: CGRect(x: cx - lobeR * 0.85, y: cy - lobeR * 0.85, width: lobeR * 1.7, height: lobeR * 1.7))
            return rotated(path, by: .degrees(-14), around: CGPoint(x: cx, y: cy))

        case .heart:
            var p = Path()
            p.move(to: CGPoint(x: cx, y: rect.minY + h * 0.88))
            p.addCurve(
                to: CGPoint(x: rect.minX + w * 0.08, y: rect.minY + h * 0.38),
                control1: CGPoint(x: rect.minX + w * 0.18, y: rect.minY + h * 0.74),
                control2: CGPoint(x: rect.minX + w * 0.04, y: rect.minY + h * 0.56)
            )
            p.addCurve(
                to: CGPoint(x: cx, y: rect.minY + h * 0.26),
                control1: CGPoint(x: rect.minX + w * 0.12, y: rect.minY + h * 0.14),
                control2: CGPoint(x: rect.minX + w * 0.40, y: rect.minY + h * 0.10)
            )
            p.addCurve(
                to: CGPoint(x: rect.minX + w * 0.92, y: rect.minY + h * 0.38),
                control1: CGPoint(x: rect.minX + w * 0.60, y: rect.minY + h * 0.10),
                control2: CGPoint(x: rect.minX + w * 0.88, y: rect.minY + h * 0.14)
            )
            p.addCurve(
                to: CGPoint(x: cx, y: rect.minY + h * 0.88),
                control1: CGPoint(x: rect.minX + w * 0.96, y: rect.minY + h * 0.56),
                control2: CGPoint(x: rect.minX + w * 0.82, y: rect.minY + h * 0.74)
            )
            p.closeSubpath()
            return rotated(p, by: .degrees(-10), around: CGPoint(x: cx, y: cy))

        case .flower:
            var path = Path()
            let count = 6
            let offset = r * 0.42
            let lobeR = r * 0.44
            for i in 0..<count {
                let angle = Double(i) * (2 * Double.pi / Double(count)) - Double.pi / 2
                let px = cx + CGFloat(cos(angle)) * offset
                let py = cy + CGFloat(sin(angle)) * offset
                path.addEllipse(in: CGRect(x: px - lobeR, y: py - lobeR, width: lobeR * 2, height: lobeR * 2))
            }
            path.addEllipse(in: CGRect(x: cx - r * 0.62, y: cy - r * 0.62, width: r * 1.24, height: r * 1.24))
            return path

        case .drop:
            var p = Path()
            p.move(to: CGPoint(x: cx, y: rect.minY + h * 0.04))
            p.addCurve(
                to: CGPoint(x: rect.minX + w * 0.92, y: rect.minY + h * 0.62),
                control1: CGPoint(x: rect.minX + w * 0.78, y: rect.minY + h * 0.24),
                control2: CGPoint(x: rect.minX + w * 0.92, y: rect.minY + h * 0.44)
            )
            p.addCurve(
                to: CGPoint(x: cx, y: rect.minY + h * 0.96),
                control1: CGPoint(x: rect.minX + w * 0.92, y: rect.minY + h * 0.82),
                control2: CGPoint(x: rect.minX + w * 0.74, y: rect.minY + h * 0.96)
            )
            p.addCurve(
                to: CGPoint(x: rect.minX + w * 0.08, y: rect.minY + h * 0.62),
                control1: CGPoint(x: rect.minX + w * 0.26, y: rect.minY + h * 0.96),
                control2: CGPoint(x: rect.minX + w * 0.08, y: rect.minY + h * 0.82)
            )
            p.addCurve(
                to: CGPoint(x: cx, y: rect.minY + h * 0.04),
                control1: CGPoint(x: rect.minX + w * 0.08, y: rect.minY + h * 0.44),
                control2: CGPoint(x: rect.minX + w * 0.22, y: rect.minY + h * 0.24)
            )
            p.closeSubpath()
            return rotated(p, by: .degrees(-12), around: CGPoint(x: cx, y: cy))

        case .capsule:
            let pill = CGRect(x: cx - r * 0.95, y: cy - r * 0.64, width: r * 1.90, height: r * 1.28)
            let base = Path(roundedRect: pill, cornerRadius: r * 0.64, style: .continuous)
            return rotated(base, by: .degrees(-18), around: CGPoint(x: cx, y: cy))

        case .triangle:
            let base = smoothPolygonPath(center: CGPoint(x: cx, y: cy + r * 0.06), sides: 3, radius: r * 1.02, cornerRoundness: 0.34, rotation: -.pi / 2)
            return rotated(base, by: .degrees(-14), around: CGPoint(x: cx, y: cy))

        case .shield:
            let base = smoothPolygonPath(center: CGPoint(x: cx, y: cy + r * 0.02), sides: 5, radius: r * 0.98, cornerRoundness: 0.26, rotation: -.pi / 2)
            return rotated(base, by: .degrees(-8), around: CGPoint(x: cx, y: cy))

        case .star:
            return smoothStarPath(center: CGPoint(x: cx, y: cy), points: 6, outerRadius: r * 1.04, innerRadius: r * 0.68, rotation: -.pi / 2)

        case .hexagon:
            let base = smoothPolygonPath(center: CGPoint(x: cx, y: cy), sides: 6, radius: r * 0.98, cornerRoundness: 0.24, rotation: -.pi / 2)
            return rotated(base, by: .degrees(-10), around: CGPoint(x: cx, y: cy))
        }
    }

    private func rotated(_ path: Path, by angle: Angle, around center: CGPoint) -> Path {
        let t1 = CGAffineTransform(translationX: -center.x, y: -center.y)
        let rot = CGAffineTransform(rotationAngle: CGFloat(angle.radians))
        let t2 = CGAffineTransform(translationX: center.x, y: center.y)
        return path.applying(t1.concatenating(rot).concatenating(t2))
    }

    private func smoothPolygonPath(center: CGPoint, sides: Int, radius: CGFloat, cornerRoundness: CGFloat, rotation: Double) -> Path {
        let pts: [CGPoint] = (0..<sides).map { i in
            let a = rotation + Double(i) * (2 * Double.pi / Double(sides))
            return CGPoint(x: center.x + CGFloat(cos(a)) * radius, y: center.y + CGFloat(sin(a)) * radius)
        }
        var p = Path()
        for i in 0..<sides {
            let prev = pts[(i - 1 + sides) % sides]
            let curr = pts[i]
            let next = pts[(i + 1) % sides]
            let start = CGPoint(
                x: curr.x + (prev.x - curr.x) * cornerRoundness,
                y: curr.y + (prev.y - curr.y) * cornerRoundness
            )
            let end = CGPoint(
                x: curr.x + (next.x - curr.x) * cornerRoundness,
                y: curr.y + (next.y - curr.y) * cornerRoundness
            )
            if i == 0 {
                p.move(to: start)
            } else {
                p.addLine(to: start)
            }
            p.addQuadCurve(to: end, control: curr)
        }
        p.closeSubpath()
        return p
    }

    private func smoothStarPath(center: CGPoint, points: Int, outerRadius: CGFloat, innerRadius: CGFloat, rotation: Double) -> Path {
        let total = points * 2
        let pts: [CGPoint] = (0..<total).map { i in
            let r = i.isMultiple(of: 2) ? outerRadius : innerRadius
            let a = rotation + Double(i) * (Double.pi / Double(points))
            return CGPoint(x: center.x + CGFloat(cos(a)) * r, y: center.y + CGFloat(sin(a)) * r)
        }
        var p = Path()
        let firstMid = CGPoint(x: (pts[total - 1].x + pts[0].x) / 2, y: (pts[total - 1].y + pts[0].y) / 2)
        p.move(to: firstMid)
        for i in 0..<total {
            let curr = pts[i]
            let next = pts[(i + 1) % total]
            let mid = CGPoint(x: (curr.x + next.x) / 2, y: (curr.y + next.y) / 2)
            p.addQuadCurve(to: mid, control: curr)
        }
        p.closeSubpath()
        return p
    }
}

/// 纯矢量有机几何吉祥物头像（支持 13 款轮廓、自定义头像图片、歪斜灵动双眸与思考呼吸光环）。
struct BotMascotView: View {
    let name: String
    let color: MausColor
    let customBodyHex: String?
    let serverBody: String?
    let localShapeId: String?
    let faceIsDark: Bool
    let avatarUrl: String?
    let size: CGFloat
    var working: Bool = false

    @State private var pulse = false

    init(
        bot: WireBot,
        localShapeId: String? = nil,
        size: CGFloat = 36,
        working: Bool = false
    ) {
        self.name = bot.name
        self.color = bot.color
        self.customBodyHex = bot.mascotBodyColor
        self.serverBody = bot.mascotBody
        self.localShapeId = localShapeId
        self.faceIsDark = bot.mascotFaceColor?.lowercased() == "black"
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
        self.serverBody = nil
        self.localShapeId = nil
        self.faceIsDark = false
        self.avatarUrl = avatarUrl
        self.size = size
        self.working = working
    }

    init(
        silhouette: MascotSilhouette,
        swatch: BotPaletteSwatch,
        size: CGFloat,
        working: Bool = false
    ) {
        self.name = silhouette.rawValue
        self.color = swatch.mausColor
        self.customBodyHex = swatch.hex
        self.serverBody = silhouette.serverBodyId
        self.localShapeId = silhouette.rawValue
        self.faceIsDark = swatch.faceIsDark
        self.avatarUrl = nil
        self.size = size
        self.working = working
    }

    private var tint: Color {
        GrokTheme.color(for: color, customHex: customBodyHex)
    }

    private var silhouette: MascotSilhouette {
        MascotSilhouette.resolve(localShape: localShapeId, serverBody: serverBody, seed: name)
    }

    var body: some View {
        ZStack {
            if working && size >= 28 {
                Circle()
                    .stroke(tint.opacity(pulse ? 0.18 : 0.56), lineWidth: max(1.5, size * 0.055))
                    .frame(width: size + 6, height: size + 6)
                    .scaleEffect(pulse ? 1.08 : 0.98)
                    .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: pulse)
            }

            if working {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let angle = (context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4) * 360.0
                    mascotVisual
                        .rotationEffect(.degrees(angle))
                }
            } else {
                mascotVisual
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

    @ViewBuilder
    private var mascotVisual: some View {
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

    private var vectorMascot: some View {
        let eyeW = max(1.9, size * 0.105)
        let eyeH = max(3.8, size * 0.235)
        let eyeSpacing = max(2.2, size * 0.115)
        let eyeColor: Color = faceIsDark ? Color(hex: 0x111318).opacity(0.92) : Color.white.opacity(0.97)

        return ZStack {
            // 原版 Grok Bot 极简纯色扁平饱满质感
            OrganicMascotShape(silhouette: silhouette)
                .fill(tint)

            // 俏皮微倾双胶囊眼神（神似原版吉祥物生命感）
            HStack(spacing: eyeSpacing) {
                Capsule()
                    .fill(eyeColor)
                    .frame(width: eyeW, height: eyeH)
                Capsule()
                    .fill(eyeColor)
                    .frame(width: eyeW, height: eyeH * 0.90)
            }
            .rotationEffect(.degrees(-14))
            .offset(
                x: size * 0.11,
                y: -size * 0.08 + (working ? (pulse ? -size * 0.04 : size * 0.03) : 0)
            )
            .animation(working ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default, value: pulse)
        }
        .frame(width: size, height: size)
    }
}

/// 群聊头像：支持自定义上传头像，否则按 1~6 宫格通透聚拢展示群成员有机头像（超过 6 个的部分不显示）。
struct RoomAvatarView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    let group: WireGroup
    let members: [WireBot]
    let size: CGFloat
    var working: Bool = false

    private var activeSpeakerSet: Set<String> {
        Set(group.activeThreadSpeakerIds)
    }

    var body: some View {
        let radius = size * 0.30
        Group {
            if let avatarUrl = group.avatarUrl, !avatarUrl.isEmpty {
                AuthenticatedImageView(path: avatarUrl, contentMode: .fill) {
                    collageView
                }
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(working ? GrokTheme.accent.opacity(0.65) : GrokTheme.hairline(scheme), lineWidth: working ? 1.5 : 0.6)
                )
            } else {
                collageView
            }
        }
    }

    private var collageView: some View {
        let visible = Array(members.prefix(RoomAvatarGridPlan.maxVisibleMembers))
        let plan = RoomAvatarGridPlan.plan(memberCount: visible.count)
        let pad = max(1, size * 0.03)
        let gap = max(1.0, size * 0.035)
        let cellW = (size - pad * 2 - gap * CGFloat(max(0, plan.columns - 1))) / CGFloat(max(1, plan.columns))
        let cellH = (size - pad * 2 - gap * CGFloat(max(0, plan.rowCount - 1))) / CGFloat(max(1, plan.rowCount))
        let tileSize = max(11, min(cellW, cellH))

        return ZStack {
            if visible.isEmpty {
                RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                    .fill(GrokTheme.raisedSurface(scheme))
                    .overlay(
                        Image(systemName: "person.3.fill")
                            .font(.system(size: size * 0.38, weight: .semibold))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    )
            } else {
                VStack(spacing: gap) {
                    ForEach(Array(plan.rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: gap) {
                            ForEach(row, id: \.self) { index in
                                let bot = visible[index]
                                BotMascotView(
                                    bot: bot,
                                    localShapeId: store.localMascotShape(for: bot.id),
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
