package dev.openmausbot.android.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.QrCodeScanner
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.openmausbot.android.core.pairing.PairingInvite
import dev.openmausbot.android.state.AppStore
import dev.openmausbot.android.ui.components.BotMascotPreview
import dev.openmausbot.android.ui.components.BotPaletteSwatch
import dev.openmausbot.android.ui.components.MascotSilhouette
import dev.openmausbot.android.ui.theme.LocalGrokColors
import dev.openmausbot.android.ui.theme.grokLiquidInteractive
import kotlinx.coroutines.launch

@Composable
fun PairingFlowScreen(store: AppStore) {
    val c = LocalGrokColors.current
    val scope = rememberCoroutineScope()

    var addressInput by remember { mutableStateOf("") }
    var codeInput by remember { mutableStateOf("") }
    var pairing by remember { mutableStateOf(false) }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var showScanner by remember { mutableStateOf(false) }

    // 收到深度链接 openmausbot://pair?... 自动配对
    LaunchedEffect(store.pendingInvite) {
        val invite = store.pendingInvite ?: return@LaunchedEffect
        addressInput = invite.primaryBaseUrl
        codeInput = invite.code ?: invite.token
        pairing = true
        errorMessage = null
        try {
            store.pair(invite.primaryBaseUrl, invite.fallbackBaseUrls, invite.token, invite.name)
        } catch (e: Throwable) {
            errorMessage = e.localizedMessage ?: "配对失败，请重试"
        } finally {
            pairing = false
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(c.appBackground),
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp, vertical = 28.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Spacer(modifier = Modifier.height(22.dp))

            BotMascotPreview(
                silhouette = MascotSilhouette.SQUIRCLE,
                swatch = BotPaletteSwatch.ALL.first { it.id == "azure" },
                size = 76.dp,
            )

            Spacer(modifier = Modifier.height(18.dp))

            Text(
                text = "连接你的 OpenMausBot",
                fontSize = 23.sp,
                fontWeight = FontWeight.Bold,
                color = c.primaryInk,
            )

            Spacer(modifier = Modifier.height(8.dp))

            Text(
                text = "扫描电脑端「设置 → 设备 → 添加设备」中的二维码，或输入服务器地址与 12 位配对码即可同步全部 Bot 与群聊。",
                fontSize = 14.sp,
                lineHeight = 20.sp,
                color = c.secondaryInk,
                textAlign = TextAlign.Center,
            )

            Spacer(modifier = Modifier.height(24.dp))

            // 主按钮：扫码一键配对（液态随指形变）
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(52.dp)
                    .grokLiquidInteractive(enabled = !pairing, freeDrag = false, pressScale = 1.045f, maxStretch = 0.20f, maxShiftDp = 8f) {
                        errorMessage = null
                        showScanner = true
                    }
                    .clip(RoundedCornerShape(16.dp))
                    .background(if (c.isDark) Color.White else Color(0xFF111318)),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.QrCodeScanner,
                    contentDescription = null,
                    tint = if (c.isDark) Color(0xFF111318) else Color.White,
                    modifier = Modifier.size(20.dp),
                )
                Spacer(modifier = Modifier.size(8.dp))
                Text(
                    text = "扫码一键配对",
                    fontSize = 16.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (c.isDark) Color(0xFF111318) else Color.White,
                )
            }

            Spacer(modifier = Modifier.height(22.dp))

            // 手动输入卡片
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(20.dp))
                    .background(c.panelBackground)
                    .border(0.75.dp, c.hairline, RoundedCornerShape(20.dp))
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    text = "手动连接（公网域名 / 局域网 IP / 配对链接）",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = c.secondaryInk,
                )

                PairingTextField(
                    value = addressInput,
                    onValueChange = { addressInput = it },
                    placeholder = "例如：https://your-host.example.com 或 192.168.x.x:8799",
                )

                PairingTextField(
                    value = codeInput,
                    onValueChange = { codeInput = it },
                    placeholder = "12 位配对码（如 7KQ2-M9XD-H4TP）",
                )

                if (!errorMessage.isNullOrEmpty()) {
                    Text(
                        text = errorMessage!!,
                        fontSize = 13.sp,
                        color = c.danger,
                        lineHeight = 18.sp,
                    )
                }

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(48.dp)
                        .grokLiquidInteractive(enabled = !pairing && addressInput.isNotBlank(), freeDrag = false, pressScale = 1.045f, maxStretch = 0.20f, maxShiftDp = 8f) {
                            scope.launch {
                                pairing = true
                                errorMessage = null
                                try {
                                    // 支持用户直接把完整配对链接贴进地址栏
                                    val parsedInvite = PairingInvite.parse(addressInput)
                                    if (parsedInvite != null) {
                                        store.pair(
                                            parsedInvite.primaryBaseUrl,
                                            parsedInvite.fallbackBaseUrls,
                                            parsedInvite.token,
                                            parsedInvite.name,
                                        )
                                    } else {
                                        val base = PairingInvite.normalizeServerUrl(addressInput)
                                            ?: throw IllegalArgumentException("请输入有效的服务器地址")
                                        val trimmedCode = codeInput.trim()
                                        if (trimmedCode.isEmpty()) {
                                            throw IllegalArgumentException("请输入 12 位配对码")
                                        }
                                        store.pair(base, emptyList(), trimmedCode, null)
                                    }
                                } catch (e: Throwable) {
                                    errorMessage = e.localizedMessage ?: "连接失败，请检查地址与配对码"
                                } finally {
                                    pairing = false
                                }
                            }
                        }
                        .clip(RoundedCornerShape(14.dp))
                        .background(c.accent.copy(alpha = if (pairing || addressInput.isBlank()) 0.5f else 1f)),
                    contentAlignment = Alignment.Center,
                ) {
                    if (pairing) {
                        CircularProgressIndicator(
                            color = Color.White,
                            strokeWidth = 2.2.dp,
                            modifier = Modifier.size(20.dp),
                        )
                    } else {
                        Text(
                            text = "连接并同步",
                            fontSize = 15.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = Color.White,
                        )
                    }
                }
            }
        }

        if (showScanner) {
            QRScannerOverlay(
                onScanned = { raw ->
                    showScanner = false
                    val invite = PairingInvite.parse(raw)
                    if (invite != null) {
                        scope.launch {
                            pairing = true
                            errorMessage = null
                            try {
                                store.pair(invite.primaryBaseUrl, invite.fallbackBaseUrls, invite.token, invite.name)
                            } catch (e: Throwable) {
                                errorMessage = e.localizedMessage ?: "扫码配对失败"
                            } finally {
                                pairing = false
                            }
                        }
                    } else {
                        errorMessage = "未识别到有效的 OpenMausBot 配对二维码"
                    }
                },
                onDismiss = { showScanner = false },
            )
        }
    }
}

@Composable
private fun PairingTextField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
) {
    val c = LocalGrokColors.current
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(c.cardSurface)
            .padding(horizontal = 14.dp, vertical = 13.dp),
    ) {
        if (value.isEmpty()) {
            Text(
                text = placeholder,
                fontSize = 14.5.sp,
                color = c.tertiaryInk,
                maxLines = 1,
            )
        }
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            singleLine = true,
            textStyle = TextStyle(
                color = c.primaryInk,
                fontSize = 15.sp,
            ),
            cursorBrush = SolidColor(c.accent),
            modifier = Modifier.fillMaxWidth(),
        )
    }
}
