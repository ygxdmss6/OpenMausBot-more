package dev.openmausbot.android

import dev.openmausbot.android.core.models.*
import dev.openmausbot.android.core.network.SSEByteStreamDecoder
import dev.openmausbot.android.core.pairing.PairingInvite
import dev.openmausbot.android.core.state.ConcurrentLiveReplyEngine
import dev.openmausbot.android.core.state.RoomAvatarGridPlan
import dev.openmausbot.android.core.text.AttachmentMarkup
import dev.openmausbot.android.core.text.MarkdownBlock
import dev.openmausbot.android.core.text.MarkdownBlockParser
import dev.openmausbot.android.core.text.ParsedInlineAttachment
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.charset.StandardCharsets
import java.util.Base64

class OpenMausBotCoreTest {

    @Test
    fun pairingInviteParsesDeepLinkAndHttpsFragment() {
        val endpointsJson = """[{"url":"https://bot.example.com","kind":"hosted","priority":10},{"url":"http://192.168.1.20:8799","kind":"lan","priority":5}]"""
        val b64 = Base64.getUrlEncoder().withoutPadding().encodeToString(endpointsJson.toByteArray(StandardCharsets.UTF_8))
        val token = "omb_pair_" + "a".repeat(43)
        val raw = "openmausbot://pair?address=https%3A%2F%2Fbot.example.com&token=$token&code=123456&endpoints=$b64&name=Studio"
        val invite = PairingInvite.parse(raw)
        assertNotNull(invite)
        assertEquals("https://bot.example.com", invite!!.primaryBaseUrl)
        assertEquals(token, invite.token)
        assertEquals("123456", invite.code)
        assertEquals("http://192.168.1.20:8799", invite.fallbackBaseUrls.firstOrNull())

        val httpsInvite = PairingInvite.parse("https://bot.example.com/pair#code=7KQ2-M9XD-H4TP")
        assertNotNull(httpsInvite)
        assertEquals("https://bot.example.com", httpsInvite!!.primaryBaseUrl)
        assertEquals("7KQ2-M9XD-H4TP", httpsInvite.token)
    }

    @Test
    fun sseByteDecoderHandlesEmptyLinesChunkingAndChineseUtf8() {
        val decoder = SSEByteStreamDecoder()
        val payload = "id: 101\ndata: {\"kind\":\"hello\",\"cursor\":\"abc:1\",\"resumed\":false}\n\n" +
            ": heartbeat\n\n" +
            "data: {\"kind\":\"message\",\"threadId\":\"t1\",\"message\":{\"id\":\"m9\",\"role\":\"bot\",\"kind\":\"text\",\"text\":\"在的，马上处理\",\"at\":1796138000000}}\r\n\r\n"
        val bytes = payload.toByteArray(StandardCharsets.UTF_8)
        val received = mutableListOf<String>()
        var firstId: String? = null
        // 逐字节喂入，严测拆包与空行分隔
        for (b in bytes) {
            val ev = decoder.feedByte(b.toInt() and 0xFF)
            if (ev != null) {
                if (firstId == null) firstId = ev.id
                received.add(ev.data)
            }
        }
        assertEquals(2, received.size)
        assertEquals("101", firstId)

        val f0 = ServerFrame.decode(received[0])
        assertTrue(f0 is ServerFrame.Hello)
        assertEquals("abc:1", (f0 as ServerFrame.Hello).cursor)

        val f1 = ServerFrame.decode(received[1])
        assertTrue(f1 is ServerFrame.Message)
        val msg = (f1 as ServerFrame.Message).message
        assertEquals("在的，马上处理", msg.text)
    }

    @Test
    fun concurrentLiveReplyEngineKeepsMultipleBotsAndReasoningTransitions() {
        val engine = ConcurrentLiveReplyEngine()
        engine.apply(
            RuntimeEvent(
                eventId = "e1", threadId = "room-1", turnId = "u1", itemId = "i-a", botId = "bot-a",
                type = "content.delta", streamKind = "assistant_text", delta = "研究结论一",
            )
        )
        engine.apply(
            RuntimeEvent(
                eventId = "e2", threadId = "room-1", turnId = "u2", itemId = "i-b", botId = "bot-b",
                type = "content.delta", streamKind = "assistant_text", delta = "审稿意见二",
            )
        )
        val live = engine.liveMessages("room-1", emptyList()) { id ->
            MessageSpeaker(id ?: "x", id ?: "x", "blue")
        }
        assertEquals(2, live.size)

        // bot-a 结束不影响并发中的 bot-b
        engine.apply(RuntimeEvent(eventId = "e3", threadId = "room-1", turnId = "u1", botId = "bot-a", type = "turn.completed"))
        val afterA = engine.liveMessages("room-1", emptyList()) { id -> MessageSpeaker(id ?: "x", id ?: "x", "blue") }
        assertEquals(1, afterA.size)
        assertEquals("bot-b", afterA[0].from?.botId)

        // reasoning_text 无缝转正文
        engine.apply(
            RuntimeEvent(
                eventId = "r1", threadId = "dm-1", turnId = "t1", botId = "b1",
                type = "content.delta", streamKind = "reasoning_text", delta = "正在查阅记录",
            )
        )
        val thinkingRows = engine.liveMessages("dm-1", emptyList()) { MessageSpeaker("b1", "助手", "blue") }
        assertEquals("thinking", thinkingRows.firstOrNull()?.kind)

        engine.apply(
            RuntimeEvent(
                eventId = "r2", threadId = "dm-1", turnId = "t1", itemId = "m1", botId = "b1",
                type = "content.delta", streamKind = "assistant_text", delta = "结果如下",
            )
        )
        val textRows = engine.liveMessages("dm-1", emptyList()) { MessageSpeaker("b1", "助手", "blue") }
        assertEquals("text", textRows.firstOrNull()?.kind)
        assertEquals("结果如下", textRows.firstOrNull()?.text)
    }

    @Test
    fun roomAvatarGridPlanCapsAtSixMembers() {
        assertEquals(0, RoomAvatarGridPlan.plan(0).visibleCount)
        assertEquals(listOf(listOf(0), listOf(1, 2)), RoomAvatarGridPlan.plan(3).rows)
        assertEquals(listOf(listOf(0, 1), listOf(2, 3, 4)), RoomAvatarGridPlan.plan(5).rows)
        assertEquals(6, RoomAvatarGridPlan.plan(6).visibleCount)
        assertEquals(6, RoomAvatarGridPlan.plan(12).visibleCount)
    }

    @Test
    fun attachmentMarkupAndMentionHelpersWork() {
        val composed = AttachmentMarkup.compose("看图", listOf(ParsedInlineAttachment("image", "/api/attachments/a.jpg", "a.jpg")))
        val split = AttachmentMarkup.split(composed)
        assertEquals("看图", split.displayText)
        assertEquals(1, split.images.size)
        assertEquals("/api/attachments/a.jpg", split.images[0].path)

        assertEquals("科研", AttachmentMarkup.activeMentionQuery("请 @科研"))
        assertNull(AttachmentMarkup.activeMentionQuery("mail@example.com"))
        assertEquals("请 @科研写作 ", AttachmentMarkup.replaceActiveMention("请 @科研", "科研写作"))
    }

    @Test
    fun markdownBlockParserAndWireDecodersWork() {
        val blocks = MarkdownBlockParser.parse("## 标题\n\n正文\n\n```kotlin\nval a = 1\n```\n\n| A | B |\n| - | - |\n| 1 | 2 |")
        assertEquals(4, blocks.size)
        assertTrue(blocks[0] is MarkdownBlock.Heading)
        assertTrue(blocks[1] is MarkdownBlock.Paragraph)
        assertTrue(blocks[2] is MarkdownBlock.CodeBlock)
        assertTrue(blocks[3] is MarkdownBlock.Table)

        val handoffJson = """{"id":"m-comm","role":"bot","kind":"activity","at":1796120000000,"tool":{"name":"已发送给 视频监制","ok":true},"comm":{"groupId":"g1","withBotId":"b-video","withName":"视频监制","withColor":"orange"},"threadRef":{"botId":"b-video","threadId":"t-video","title":"配音任务"}}"""
        val msg = WireJson.decodeFromString<WireMessage>(handoffJson)
        assertEquals("b-video", msg.comm?.withBotId)
        assertEquals("视频监制", msg.comm?.withName)
        assertEquals("b-video", msg.threadRef?.botId)

        assertEquals("/api/attachments/abc.jpg", UploadedAttachment.httpPath("/var/data/attachments/abc.jpg"))
        assertEquals("/api/attachments/abc.png", UploadedAttachment.httpPath("""C:\data\attachments\abc.png"""))
    }

    @Test
    fun liveScreenAndBrowserEventsDecodeProperly() {
        val screenFrame = ServerFrame.decode(
            """{"kind":"screen","botId":"b-mac","threadId":"t-mac","surface":"local","png":"iVBORw0KGgo=","mime":"image/jpeg"}"""
        )
        assertTrue(screenFrame is ServerFrame.Screen)
        val sf = screenFrame as ServerFrame.Screen
        assertEquals("b-mac", sf.botId)
        assertEquals("local", sf.surface)
        assertEquals("iVBORw0KGgo=", sf.png)

        val ready = BrowserLiveEvent.decode("ready", """{"viewerId":"v-42"}""")
        assertTrue(ready is BrowserLiveEvent.Ready)
        assertEquals("v-42", (ready as BrowserLiveEvent.Ready).viewerId)

        val frame = BrowserLiveEvent.decode(
            "frame",
            """{"seq":7,"data":"/9j/4AAQ","format":"jpeg","metadata":{"deviceWidth":1440,"deviceHeight":900}}"""
        )
        assertTrue(frame is BrowserLiveEvent.Frame)
        val bf = frame as BrowserLiveEvent.Frame
        assertEquals(7, bf.seq)
        assertEquals(1440, bf.deviceWidth)
        assertEquals(900, bf.deviceHeight)

        val control = BrowserLiveEvent.decode("control", """{"held":true,"owned":true,"controlling":true}""")
        assertEquals(BrowserLiveEvent.Control(held = true, owned = true, controlling = true), control)

        val tabs = BrowserLiveEvent.decode(
            "tabs",
            """{"tabs":[{"tabId":"tab-1","title":"Colab","url":"https://colab.research.google.com","active":true}]}"""
        )
        assertTrue(tabs is BrowserLiveEvent.Tabs)
        assertEquals(1, (tabs as BrowserLiveEvent.Tabs).tabs.size)
        assertEquals("tab-1", tabs.tabs[0].tabId)

        val hostScreen = WireJson.decodeFromString<HostScreenResponse>(
            """{"png":"/9j/test","mime":"image/jpeg","at":1796178000000,"host":"My-Mac"}"""
        )
        assertEquals("/9j/test", hostScreen.png)
        assertEquals("image/jpeg", hostScreen.mime)
        assertEquals("My-Mac", hostScreen.host)
    }

    @Test
    fun browserProfilesAndChromeHomeMcpDecodeProperly() {
        val cfg = WireJson.decodeFromString<ServerComputerConfig>(
            """{"computerName":"Studio-Mac","browserProfiles":[{"id":"research","name":"研究资料","browser":"chrome"}]}"""
        )
        assertEquals(1, cfg.browserProfiles?.size)
        assertEquals("research", cfg.browserProfiles?.first()?.id)
        assertEquals("研究资料", cfg.browserProfiles?.first()?.name)

        val mcp = WireJson.decodeFromString<MCPServerSummary>(
            """{"name":"chrome_home_work","command":"/usr/bin/python3","args":["/opt/scripts/chrome_profile_mcp.py","--slot","work","--port","9321","--label","工作 Chrome"],"enabled":true}"""
        )
        assertTrue(mcp.isChromeHomeBridge)
        assertEquals("work", mcp.chromeHomeSlot)
        assertEquals("工作 Chrome", mcp.chromeHomeLabel)
        assertEquals(9321, mcp.chromeHomePort)
        assertEquals("/opt/scripts/chrome_profile_mcp.py", mcp.chromeHomeScriptPath)

        val bot = WireJson.decodeFromString<WireBot>(
            """{"id":"b-web","threadId":"t-web","name":"网页助手","color":"purple","unread":false,"computer":"off","browser":true,"browserProfile":"research","mcpServers":["chrome_home_work","github"]}"""
        )
        assertEquals("research", bot.browserProfile)
        assertEquals("chrome_home_work", bot.chromeHomeMcpName)
        assertTrue(bot.isUsingRealChromeHome)
        assertTrue(bot.isIsolatedBrowserOnly)
    }
}
