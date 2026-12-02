import SwiftUI
import OpenMausBotCore

struct PairingFlowView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    @State private var serverInput = ""
    @State private var codeInput = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var showingScanner = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        BotMascotView(name: "OpenMausBot", colorName: "blue", size: 72, working: isSubmitting)
                        Text("连接你的 OpenMausBot")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(GrokTheme.primaryInk(scheme))
                        Text("扫描电脑端「设置 → 设备 → 添加设备」中的二维码，或输入服务器地址与 12 位配对码即可同步全部 Bot 与群聊。")
                            .font(.system(size: 14.5))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                    }
                    .padding(.top, 24)

                    // 扫码直连主按钮
                    Button {
                        Haptics.light()
                        showingScanner = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.system(size: 18, weight: .semibold))
                            Text("扫码一键配对")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(GrokTheme.userBubble(scheme))
                        .foregroundStyle(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.grokLiquid(pressScale: 1.045, maxStretch: 0.20, maxShift: 8, cornerRadius: 16))
                    .disabled(isSubmitting)

                    // 手动输入表单
                    VStack(alignment: .leading, spacing: 14) {
                        Text("手动连接（公网域名 / Tailscale / 局域网）")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(GrokTheme.secondaryInk(scheme))

                        VStack(spacing: 12) {
                            TextField("服务器地址，如 bot.example.com 或 192.168.x.x:8799", text: $serverInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(GrokTheme.cardSurface(scheme))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                            TextField("12 位配对码（如 7KQ2-M9XD-H4TP）或配对链接", text: $codeInput)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(GrokTheme.cardSurface(scheme))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 13))
                                .foregroundStyle(Color.red)
                        }

                        Button {
                            Task { await submitManual() }
                        } label: {
                            HStack(spacing: 8) {
                                if isSubmitting {
                                    ProgressView().tint(.white)
                                }
                                Text(isSubmitting ? "正在配对…" : "连接并同步")
                                    .font(.system(size: 15.5, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(GrokTheme.accent)
                            .foregroundStyle(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.grokLiquid(pressScale: 1.045, maxStretch: 0.20, maxShift: 8, cornerRadius: 14))
                        .disabled(isSubmitting || (codeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    }
                    .padding(18)
                    .background(GrokTheme.panelBackground(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(GrokTheme.hairline(scheme), lineWidth: 0.75)
                    )
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(GrokTheme.appBackground(scheme).ignoresSafeArea())
            .sheet(isPresented: $showingScanner) {
                NavigationStack {
                    ZStack {
                        QRScannerView { raw in
                            showingScanner = false
                            handleScannedCode(raw)
                        }
                        .ignoresSafeArea()

                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(0.85), lineWidth: 2.5)
                            .frame(width: 240, height: 240)
                    }
                    .navigationTitle("扫描配对二维码")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showingScanner = false }
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
            .onChange(of: store.pendingInvite) { _, invite in
                guard let invite else { return }
                Task { await submitInvite(invite) }
            }
        }
    }

    private func handleScannedCode(_ raw: String) {
        if let invite = PairingInvite.parse(raw) {
            Task { await submitInvite(invite) }
        } else {
            codeInput = raw
            errorMessage = "未识别为标准配对二维码，已填入输入框，请补充服务器地址后连接。"
        }
    }

    private func submitInvite(_ invite: PairingInvite) async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await store.pair(
                baseURL: invite.primaryBaseURL,
                fallbackURLs: invite.fallbackBaseURLs,
                code: invite.token,
                name: invite.name
            )
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }

    private func submitManual() async {
        let trimmedServer = serverInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCode = codeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if let invite = PairingInvite.parse(trimmedCode) ?? PairingInvite.parse(trimmedServer) {
            await submitInvite(invite)
            return
        }
        guard let url = PairingInvite.normalizeServerURL(trimmedServer) else {
            errorMessage = "请输入合法的服务器地址（如 bot.example.com 或 192.168.1.10:8799）"
            return
        }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await store.pair(baseURL: url, code: trimmedCode)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.warning()
        }
    }
}
