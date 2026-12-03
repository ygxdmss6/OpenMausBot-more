import Foundation
import OpenMausBotCore

@main
struct OpenMausBotCoreSelfTest {
    static var passed = 0
    static var failed = 0

    static func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ label: String) {
        if actual == expected {
            passed += 1
        } else {
            failed += 1
            fputs("FAIL [\(label)]: expected \(expected), got \(actual)\n", stderr)
        }
    }

    static func assertTrue(_ cond: Bool, _ label: String) {
        if cond {
            passed += 1
        } else {
            failed += 1
            fputs("FAIL [\(label)]\n", stderr)
        }
    }

    static func main() async throws {
        // 1. 配对二维码解析与端点优先级
        let endpointsJSON = #"[{"url":"https://bot.example.com","kind":"hosted","priority":10},{"url":"http://192.168.1.20:8799","kind":"lan","priority":5}]"#
        let encoded = Data(endpointsJSON.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let token = "omb_pair_" + String(repeating: "a", count: 43)
        let raw = "openmausbot://pair?address=https%3A%2F%2Fbot.example.com&token=\(token)&code=123456&name=My%20Mac&endpoints=\(encoded)"
        let invite = PairingInvite.parse(raw)
        assertTrue(invite != nil, "pairing invite parsed")
        assertEqual(invite?.primaryBaseURL.absoluteString, "https://bot.example.com", "primary url")
        assertEqual(invite?.allCandidateURLs.map(\.absoluteString), ["https://bot.example.com", "http://192.168.1.20:8799"], "candidate ordering")
        assertTrue(PairingInvite.parse("openmausbot://pair?address=https://bot.example.com&token=bad") == nil, "reject short token")
        assertEqual(PairingInvite.normalizeServerURL("bot.example.com")?.absoluteString, "https://bot.example.com", "https default")
        assertEqual(PairingInvite.normalizeServerURL("192.168.1.8:8799")?.absoluteString, "http://192.168.1.8:8799", "lan http default")

        // 2. 多 Bot 并发流式气泡状态机
        let engine = ConcurrentLiveReplyEngine()
        let room = "room-1"
        engine.apply(RuntimeEvent(eventId: "e1", threadId: room, turnId: "t-a", botId: "b1", type: "turn.started"))
        engine.apply(RuntimeEvent(eventId: "e2", threadId: room, turnId: "t-a", itemId: "b1:0", botId: "b1", type: "content.delta", streamKind: "assistant_text", delta: "云算力正在"))
        engine.apply(RuntimeEvent(eventId: "e3", threadId: room, turnId: "t-b", botId: "b2", type: "turn.started"))
        engine.apply(RuntimeEvent(eventId: "e4", threadId: room, turnId: "t-b", itemId: "b2:0", botId: "b2", type: "content.delta", streamKind: "assistant_text", delta: "代码搭档同步"))
        engine.apply(RuntimeEvent(eventId: "e5", threadId: room, turnId: "t-a", itemId: "b1:0", botId: "b1", type: "content.delta", streamKind: "assistant_text", delta: "检查显存"))
        engine.apply(RuntimeEvent(eventId: "e6", threadId: room, turnId: "t-b", itemId: "b2:0", botId: "b2", type: "content.delta", streamKind: "assistant_text", delta: "审阅脚本"))
        let both = engine.liveMessages(for: room, transcript: []) { id in id.map { MessageSpeaker(botId: $0, name: $0, color: "green") } }
        assertEqual(both.count, 2, "two concurrent streaming bubbles")
        assertEqual(both[0].text, "云算力正在检查显存", "b1 stream text")
        assertEqual(both[1].text, "代码搭档同步审阅脚本", "b2 stream text")
        engine.apply(RuntimeEvent(eventId: "e7", threadId: room, turnId: "t-a", botId: "b1", type: "turn.completed", ok: true))
        let onlyB2 = engine.liveMessages(for: room, transcript: []) { id in id.map { MessageSpeaker(botId: $0, name: $0, color: "blue") } }
        assertEqual(onlyB2.count, 1, "b1 end preserves b2")
        assertEqual(onlyB2[0].from?.botId, "b2", "remaining speaker is b2")
        let saved = WireMessage(id: "m99", role: "bot", kind: "text", text: "代码搭档同步审阅脚本", at: 1000, turnId: "t-b", itemId: "b2:0")
        engine.noteSavedMessage(threadId: room, message: saved)
        assertTrue(engine.liveMessages(for: room, transcript: [saved]) { _ in nil }.isEmpty, "settled after saved message")

        // 3. 1~6 宫格群头像布局与超出截断
        assertEqual(RoomAvatarGridPlan.plan(memberCount: 3).rows, [[0], [1, 2]], "3-grid")
        assertEqual(RoomAvatarGridPlan.plan(memberCount: 6).rows, [[0, 1, 2], [3, 4, 5]], "6-grid")
        assertEqual(RoomAvatarGridPlan.plan(memberCount: 12).visibleCount, 6, "cap at 6")

        // 4. SSE 拆包粘包解析与 ServerFrame 解码
        var sse = SSEByteStreamDecoder()
        assertTrue(sse.feed(Data(": ping\n\nid: s1:5\ndata: {\"kind\":\"hello\",\"cursor\":\"s1:5\"".utf8)).isEmpty, "partial chunk held")
        let frames = sse.feed(Data(",\"resumed\":true}\n\ndata: {\"kind\":\"group.deleted\",\"groupId\":\"g9\"}\n\n".utf8))
        assertEqual(frames.count, 2, "two complete frames")
        let dec = JSONDecoder()
        assertEqual(try dec.decode(ServerFrame.self, from: Data(frames[0].data.utf8)), .hello(cursor: "s1:5", resumed: true), "hello frame")
        assertEqual(try dec.decode(ServerFrame.self, from: Data(frames[1].data.utf8)), .groupDeleted(groupId: "g9"), "group deleted frame")

        // 5. 附件标记往返与 @提及解析
        let composed = AttachmentMarkup.compose(text: "看图", attachments: [
            ParsedInlineAttachment(kind: "image", path: "/api/attachments/x.png", name: "x.png"),
        ])
        let split = AttachmentMarkup.split(composed)
        assertEqual(split.displayText, "看图", "split display text")
        assertEqual(split.images.count, 1, "split image count")
        assertEqual(AttachmentMarkup.activeMentionQuery(in: "问下 @云算"), "云算", "mention query")
        assertEqual(AttachmentMarkup.replaceActiveMention(in: "问下 @云算", with: "云算力"), "问下 @云算力 ", "mention replace")

        // 6. Markdown 块解析与 WireGroup 并发字段
        let blocks = MarkdownBlockParser.parse("## 标题\n\n正文\n\n```swift\nlet a = 1\n```\n\n| A | B |\n| - | - |\n| 1 | 2 |")
        assertEqual(blocks.count, 4, "markdown blocks count")
        let groupJSON = #"{"id":"g1","threadId":"t1","name":"科研推进","memberIds":["b1","b2","b3"],"defaultResponder":{"kind":"everyone"},"unread":false,"working":true,"busyBotId":"b1","busyBotIds":["b1","b2","b3"]}"#
        let group = try dec.decode(WireGroup.self, from: Data(groupJSON.utf8))
        assertEqual(group.activeThreadSpeakerIds, ["b1", "b2", "b3"], "concurrent busyBotIds")

        // 7. 服务端磁盘附件路径自动转 HTTP 预览/头像路径
        assertEqual(UploadedAttachment.httpPath(for: "/var/data/attachments/abc-123.jpg"), "/api/attachments/abc-123.jpg", "posix disk path to attachment url")
        assertEqual(UploadedAttachment.httpPath(for: #"C:\data\attachments\abc-123.png"#), "/api/attachments/abc-123.png", "windows disk path to attachment url")
        assertEqual(UploadedAttachment.httpPath(for: "/api/attachments/already.webp"), "/api/attachments/already.webp", "keep api attachment url")

        // 8. HTTPS #code=12位码 配对链接与连接器响应解码
        let hashInvite = PairingInvite.parse("https://bot.example.com/pair#code=7KQ2-M9XD-H4TP")
        assertEqual(hashInvite?.primaryBaseURL.absoluteString, "https://bot.example.com", "https hash invite host")
        assertEqual(hashInvite?.token, "7KQ2-M9XD-H4TP", "https hash invite token")
        let catJSON = #"{"configured":true,"cards":[{"slug":"gmail","label":"Gmail","blurb":"Search and send email","logo":null,"domain":"gmail.com","categories":["communication"]}]}"#
        let cat = try dec.decode(ConnectorCatalogResponse.self, from: Data(catJSON.utf8))
        assertEqual(cat.cards.first?.slug, "gmail", "connector catalog decode")

        // 9. 实例模型目录解码与实时思考流无缝转正文
        let instJSON = #"{"instances":[{"instanceId":"antigravity","displayName":"Google Gemini (Antigravity)","snapshot":{"state":"available"},"models":{"default":"gemini-4-neon","options":[{"id":"gemini-4-neon","label":"Gemini 4 Neon","variants":[{"id":"low","label":"Low"},{"id":"high","label":"High"}]}]},"capabilities":{"modelVariants":true}}]}"#
        let instRes = try dec.decode(InstancesResponse.self, from: Data(instJSON.utf8))
        assertEqual(instRes.instances.first?.isAvailable, true, "instance available")
        assertEqual(instRes.instances.first?.models?.options.first?.variants?.count, 2, "model variants decode")

        let thinkEngine = ConcurrentLiveReplyEngine()
        thinkEngine.apply(RuntimeEvent(eventId: "th-1", threadId: "t-think", turnId: "u1", botId: "b1", type: "content.delta", streamKind: "reasoning_text", delta: "正在检索论文数据"))
        let thinkRows = thinkEngine.liveMessages(for: "t-think", transcript: []) { _ in MessageSpeaker(botId: "b1", name: "科研写作", color: "blue") }
        assertEqual(thinkRows.first?.kind, "thinking", "reasoning renders thinking bubble before text")
        thinkEngine.apply(RuntimeEvent(eventId: "th-2", threadId: "t-think", turnId: "u1", itemId: "m1", botId: "b1", type: "content.delta", streamKind: "assistant_text", delta: "结果如下"))
        let textRows = thinkEngine.liveMessages(for: "t-think", transcript: []) { _ in MessageSpeaker(botId: "b1", name: "科研写作", color: "blue") }
        assertEqual(textRows.first?.kind, "text", "assistant text seamlessly replaces thinking bubble")
        assertEqual(textRows.first?.text, "结果如下", "assistant text payload")

        // 10. 跨 Bot 协作 comm 与 threadRef 解码及缺省向后兼容
        let handoffJSON = #"{"id":"m-comm","role":"bot","kind":"activity","at":1796120000000,"tool":{"name":"已发送给 视频监制","ok":true},"comm":{"groupId":"g1","withBotId":"b-video","withName":"视频监制","withColor":"orange"},"threadRef":{"botId":"b-video","threadId":"t-video","title":"配音任务"}}"#
        let handoffMsg = try dec.decode(WireMessage.self, from: Data(handoffJSON.utf8))
        assertEqual(handoffMsg.comm?.withBotId, "b-video", "handoff comm botId decode")
        assertEqual(handoffMsg.comm?.withName, "视频监制", "handoff comm name decode")
        assertEqual(handoffMsg.threadRef?.botId, "b-video", "handoff threadRef botId decode")

        // 11. 逐字节 SSE 流式解码（验证空行分隔符绝不被跳过、完整支持中文 UTF-8 与连续多帧）
        var byteDecoder = SSEByteStreamDecoder()
        let rawSSE = "id: 101\ndata: {\"kind\":\"hello\",\"cursor\":\"abc:1\",\"resumed\":false}\n\ndata: {\"kind\":\"message\",\"threadId\":\"t1\",\"message\":{\"id\":\"m9\",\"role\":\"bot\",\"kind\":\"text\",\"text\":\"在的，马上处理\",\"at\":1796138000000}}\r\n\r\n"
        var byteEvents: [SSEMessage] = []
        for b in rawSSE.utf8 {
            if let ev = byteDecoder.feedByte(b) {
                byteEvents.append(ev)
            }
        }
        assertEqual(byteEvents.count, 2, "feedByte yields both SSE frames across empty-line boundaries")
        assertEqual(byteEvents.first?.id, "101", "feedByte preserves SSE id")
        if byteEvents.count == 2 {
            let f0 = try dec.decode(ServerFrame.self, from: Data(byteEvents[0].data.utf8))
            let f1 = try dec.decode(ServerFrame.self, from: Data(byteEvents[1].data.utf8))
            if case .hello(let cursor, _) = f0 {
                assertEqual(cursor, "abc:1", "SSE hello frame decoded")
            } else {
                failed += 1; fputs("FAIL [SSE hello frame decoded]\n", stderr)
            }
            if case .message(let tid, let msg) = f1 {
                assertEqual(tid, "t1", "SSE message threadId decoded")
                assertEqual(msg.text, "在的，马上处理", "SSE Chinese UTF-8 reply text decoded")
            } else {
                failed += 1; fputs("FAIL [SSE message frame decoded]\n", stderr)
            }
        }

        // 12. 实时桌面 screen 帧、内置浏览器 SSE 事件与本机投屏响应解码
        let screenFrameJSON = #"{"kind":"screen","botId":"b-mac","threadId":"t-mac","surface":"local","png":"iVBORw0KGgo=","mime":"image/jpeg"}"#
        let screenFrame = try dec.decode(ServerFrame.self, from: Data(screenFrameJSON.utf8))
        assertEqual(
            screenFrame,
            .screen(botId: "b-mac", threadId: "t-mac", surface: "local", png: "iVBORw0KGgo=", mime: "image/jpeg"),
            "SSE screen frame decode"
        )

        let liveReady = BrowserLiveEvent.decode(eventName: "ready", jsonData: Data(#"{"viewerId":"v-42"}"#.utf8))
        assertEqual(liveReady, .ready(viewerId: "v-42"), "browser live ready event")
        let liveFrame = BrowserLiveEvent.decode(
            eventName: "frame",
            jsonData: Data(#"{"seq":7,"data":"/9j/4AAQ","format":"jpeg","metadata":{"deviceWidth":1440,"deviceHeight":900}}"#.utf8)
        )
        assertEqual(liveFrame, .frame(seq: 7, data: "/9j/4AAQ", format: "jpeg", deviceWidth: 1440, deviceHeight: 900), "browser live frame event")
        let liveControl = BrowserLiveEvent.decode(
            eventName: "control",
            jsonData: Data(#"{"held":true,"owned":true,"controlling":true}"#.utf8)
        )
        assertEqual(liveControl, .control(held: true, owned: true, controlling: true), "browser live control event")
        let liveTabs = BrowserLiveEvent.decode(
            eventName: "tabs",
            jsonData: Data(#"{"tabs":[{"tabId":"tab-1","title":"Colab","url":"https://colab.research.google.com","active":true}]}"#.utf8)
        )
        if case .tabs(let tabs) = liveTabs {
            assertEqual(tabs.count, 1, "browser live tabs count")
            assertEqual(tabs.first?.tabId, "tab-1", "browser live tab id")
        } else {
            failed += 1; fputs("FAIL [browser live tabs decode]\n", stderr)
        }
        let hostScreenJSON = #"{"png":"/9j/test","mime":"image/jpeg","at":1796178000000,"host":"My-Mac"}"#
        let hostScreen = try dec.decode(HostScreenResponse.self, from: Data(hostScreenJSON.utf8))
        assertEqual(hostScreen.png, "/9j/test", "host screen png decode")
        assertEqual(hostScreen.mime, "image/jpeg", "host screen mime decode")
        assertEqual(hostScreen.host, "My-Mac", "host screen host decode")

        // 13. 浏览器资料槽与真实 Chrome 资料驻留 MCP 解码与属性解析
        let cfgJSON = #"{"computerName":"Studio-Mac","browserProfiles":[{"id":"research","name":"研究资料","browser":"chrome"}]}"#
        let serverCfg = try dec.decode(ServerComputerConfig.self, from: Data(cfgJSON.utf8))
        assertEqual(serverCfg.browserProfiles?.count, 1, "browser profiles count")
        assertEqual(serverCfg.browserProfiles?.first?.id, "research", "browser profile id")
        assertEqual(serverCfg.browserProfiles?.first?.name, "研究资料", "browser profile name")

        let chromeMcpJSON = #"{"name":"chrome_home_work","command":"/usr/bin/python3","args":["/opt/scripts/chrome_profile_mcp.py","--slot","work","--port","9321","--label","工作 Chrome"],"enabled":true}"#
        let chromeMcp = try dec.decode(MCPServerSummary.self, from: Data(chromeMcpJSON.utf8))
        assertEqual(chromeMcp.isChromeHomeBridge, true, "chrome home mcp detection")
        assertEqual(chromeMcp.chromeHomeSlot, "work", "chrome home slot parsed")
        assertEqual(chromeMcp.chromeHomeLabel, "工作 Chrome", "chrome home label parsed")
        assertEqual(chromeMcp.chromeHomePort, 9321, "chrome home port parsed")
        assertEqual(chromeMcp.chromeHomeScriptPath, "/opt/scripts/chrome_profile_mcp.py", "chrome home script path")

        let residentBotJSON = #"{"id":"b-web","threadId":"t-web","name":"网页助手","color":"purple","unread":false,"computer":"off","browser":true,"browserProfile":"research","mcpServers":["chrome_home_work","github"]}"#
        let residentBot = try dec.decode(WireBot.self, from: Data(residentBotJSON.utf8))
        assertEqual(residentBot.browserProfile, "research", "wire bot browserProfile decode")
        assertEqual(residentBot.chromeHomeMcpName, "chrome_home_work", "wire bot chromeHomeMcpName")
        assertEqual(residentBot.isUsingRealChromeHome, true, "wire bot isUsingRealChromeHome")
        assertEqual(residentBot.isIsolatedBrowserOnly, true, "wire bot isIsolatedBrowserOnly")

        if failed > 0 {
            fputs("OpenMausBotCoreSelfTest: \(passed) passed, \(failed) failed\n", stderr)
            exit(1)
        }
        print("OpenMausBotCoreSelfTest: ALL \(passed) assertions passed!")

        // 可选本机端到端实时 SSE 探针（仅手动传 --live-sse-url 时执行，CI 默认离线运行）
        if let idx = CommandLine.arguments.firstIndex(of: "--live-sse-url"),
           idx + 1 < CommandLine.arguments.count,
           let url = URL(string: CommandLine.arguments[idx + 1]) {
            let client = APIClient(baseURL: url)
            let start = Date()
            let stream = await client.openEventStream(since: nil)
            for try await env in stream {
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                print("LIVE SSE 端到端首帧实测通过 (\(ms)ms): id=\(env.id ?? "nil"), frame=\(env.frame)")
                exit(0)
            }
            fputs("FAIL [LIVE SSE stream ended without frames]\n", stderr)
            exit(1)
        }
    }
}
