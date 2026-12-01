import SwiftUI
import UIKit
import OpenMausBotCore

/// 原生审批 / 提问交互卡片：支持允许一次、本次会话允许、拒绝以及选项点击或自由回答。
struct ApprovalCardView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    let threadId: String
    let message: WireMessage
    let card: OptionCardData

    @State private var answerInput = ""
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: card.isPermission ? "checkmark.shield.fill" : "questionmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(card.isPending ? GrokTheme.accent : GrokTheme.secondaryInk(scheme))
                Text(card.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                Spacer()
                if !card.isPending {
                    statusTag
                }
            }

            if !card.subtitle.isEmpty {
                Text(card.subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    .textSelection(.enabled)
            }

            if let tool = card.tool, !tool.isEmpty {
                Text(tool)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(GrokTheme.raisedSurface(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
            }

            if card.isPending, let requestId = card.requestId {
                if card.isPermission {
                    HStack(spacing: 8) {
                        Button {
                            submit(requestId: requestId, behavior: "allow", always: false)
                        } label: {
                            Text("允许")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(GrokTheme.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }

                        if card.allowSession == true {
                            Button {
                                submit(requestId: requestId, behavior: "allow", always: true)
                            } label: {
                                Text("本次会话允许")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(GrokTheme.raisedSurface(scheme))
                                    .foregroundStyle(GrokTheme.primaryInk(scheme))
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                        }

                        Button {
                            submit(requestId: requestId, behavior: "deny", always: false)
                        } label: {
                            Text("拒绝")
                                .font(.system(size: 14, weight: .medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(Color.red.opacity(0.12))
                                .foregroundStyle(.red)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                    }
                    .disabled(busy)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(card.options, id: \.self) { option in
                            Button {
                                submit(requestId: requestId, behavior: "answer", message: option)
                            } label: {
                                HStack {
                                    Text(option)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(GrokTheme.primaryInk(scheme))
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 12))
                                        .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(GrokTheme.raisedSurface(scheme))
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .disabled(busy)
                        }

                        if card.fixedOptions != true {
                            HStack(spacing: 8) {
                                TextField("输入自定义回复…", text: $answerInput)
                                    .font(.system(size: 14))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(GrokTheme.raisedSurface(scheme))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                Button("发送") {
                                    let trimmed = answerInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !trimmed.isEmpty else { return }
                                    submit(requestId: requestId, behavior: "answer", message: trimmed)
                                }
                                .font(.system(size: 13.5, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(GrokTheme.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .disabled(busy || answerInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                    }
                }
            } else if let answeredText = card.answeredText, !answeredText.isEmpty {
                Text("已回复：\(answeredText)")
                    .font(.system(size: 13))
                    .foregroundStyle(GrokTheme.secondaryInk(scheme))
            }
        }
        .padding(14)
        .background(GrokTheme.cardSurface(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(card.isPending ? GrokTheme.accent.opacity(0.45) : GrokTheme.hairline(scheme), lineWidth: card.isPending ? 1.2 : 0.75)
        )
    }

    private var statusTag: some View {
        let label: String
        let tint: Color
        if card.answered == "allow" || card.answered == "allowed-once" || card.answered == "answered" {
            label = "已处理"
            tint = .green
        } else if card.answered == "deny" {
            label = "已拒绝"
            tint = .red
        } else if card.stopped == true {
            label = "已停止"
            tint = .secondary
        } else {
            label = "已失效"
            tint = .secondary
        }
        return Text(label)
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14))
            .foregroundStyle(tint)
            .clipShape(Capsule())
    }

    private func submit(requestId: String, behavior: String, message: String? = nil, always: Bool = false) {
        busy = true
        Task {
            await store.respondToCard(threadId: threadId, requestId: requestId, behavior: behavior, message: message, always: always)
            busy = false
        }
    }
}

/// 折叠式工具调用步骤条（默认轻量单行，点击展开入参与输出）。
struct ToolActivityRowView: View {
    @Environment(\.colorScheme) private var scheme
    let message: WireMessage
    let tool: WireTool

    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    if tool.ok == nil {
                        ProgressView()
                            .scaleEffect(0.7)
                            .frame(width: 14, height: 14)
                    } else if tool.ok == true {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.green)
                    } else {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.orange)
                    }
                    if let name = message.from?.name {
                        Text(name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    }
                    Text(tool.displayTitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(GrokTheme.secondaryInk(scheme))
                        .lineLimit(1)
                    if tool.input != nil || tool.output != nil || tool.summary != nil {
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(GrokTheme.tertiaryInk(scheme))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(GrokTheme.raisedSurface(scheme).opacity(0.75))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    if let summary = tool.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                    }
                    if let input = tool.input, !input.isEmpty {
                        Text("入参：\(input)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    }
                    if let output = tool.output, !output.isEmpty {
                        Text("输出：\(output.prefix(600))")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GrokTheme.cardSurface(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}

/// 全屏图片查看器（支持双指缩放、一键保存到相册与下滑关闭）。
struct FullscreenImageView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let path: String

    @State private var uiImage: UIImage?
    @State private var scale: CGFloat = 1.0
    @State private var savedToast = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let uiImage {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .scaleEffect(scale)
                        .gesture(
                            MagnifyGesture()
                                .onChanged { value in
                                    scale = max(1, min(value.magnification, 4))
                                }
                                .onEnded { _ in
                                    withAnimation(.spring(duration: 0.25)) {
                                        if scale < 1.05 { scale = 1 }
                                    }
                                }
                        )
                } else {
                    ProgressView().tint(.white)
                }

                if savedToast {
                    VStack {
                        Spacer()
                        Text("已保存到相册")
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                            .padding(.bottom, 32)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(.white)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if let uiImage {
                        Button {
                            UIImageWriteToSavedPhotosAlbum(uiImage, nil, nil, nil)
                            Haptics.success()
                            savedToast = true
                            Task {
                                try? await Task.sleep(nanoseconds: 1_500_000_000)
                                savedToast = false
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.down")
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
            .task {
                uiImage = await store.loadImage(path: path)
            }
        }
    }
}
