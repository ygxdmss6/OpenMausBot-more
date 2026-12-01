import Foundation
import Testing
@testable import OpenMausBotCore

@Suite("OpenMausBotCore 核心协议与状态机")
struct OpenMausBotCoreTests {
    @Test("解析完整配对二维码链接并按优先级排序端点")
    func pairingInviteParsesFullQRLink() {
        let endpointsJSON = #"[{"url":"https://bot.example.com","kind":"hosted","priority":10},{"url":"http://192.168.1.20:8799","kind":"lan","priority":5}]"#
        let encoded = Data(endpointsJSON.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let token = "omb_pair_" + String(repeating: "a", count: 43)
        let raw = "openmausbot://pair?address=https%3A%2F%2Fbot.example.com&token=\(token)&code=123456&name=My%20Mac&endpoints=\(encoded)"

        let invite = PairingInvite.parse(raw)
        #expect(invite != nil)
        #expect(invite?.primaryBaseURL.absoluteString == "https://bot.example.com")
        #expect(invite?.token == token)
        #expect(invite?.code == "123456")
        #expect(invite?.name == "My Mac")
        #expect(invite?.allCandidateURLs.map(\.absoluteString) == [
            "https://bot.example.com",
            "http://192.168.1.20:8799",
        ])
    }

    @Test("拒绝非法配对令牌并正确归一化手动服务器地址")
    func pairingInviteRejectsInvalidTokenAndNormalizesURLs() {
        #expect(PairingInvite.parse("openmausbot://pair?address=https://bot.example.com&token=short") == nil)
        #expect(PairingInvite.normalizeServerURL("bot.example.com")?.absoluteString == "https://bot.example.com")
        #expect(PairingInvite.normalizeServerURL("192.168.1.8:8799")?.absoluteString == "http://192.168.1.8:8799")
        #expect(PairingInvite.normalizeServerURL("100.64.0.2:8799")?.absoluteString == "http://100.64.0.2:8799")
    }

    @Test("多 Bot 真并发流式气泡互不干扰并无缝替换落盘消息")
    func concurrentLiveReplyEngineKeepsDistinctBotsIsolated() {
        let engine = ConcurrentLiveReplyEngine()
        let room = "room-thread-1"

        engine.apply(RuntimeEvent(eventId: "e1", threadId: room, turnId: "t-a", botId: "b1", type: "turn.started"))
        engine.apply(RuntimeEvent(eventId: "e2", threadId: room, turnId: "t-a", itemId: "b1:0", botId: "b1", type: "content.delta", streamKind: "assistant_text", delta: "云算力正在"))
        engine.apply(RuntimeEvent(eventId: "e3", threadId: room, turnId: "t-b", botId: "b2", type: "turn.started"))
        engine.apply(RuntimeEvent(eventId: "e4", threadId: room, turnId: "t-b", itemId: "b2:0", botId: "b2", type: "content.delta", streamKind: "assistant_text", delta: "代码搭档同步"))
        engine.apply(RuntimeEvent(eventId: "e5", threadId: room, turnId: "t-a", itemId: "b1:0", botId: "b1", type: "content.delta", streamKind: "assistant_text", delta: "检查显存"))
        engine.apply(RuntimeEvent(eventId: "e6", threadId: room, turnId: "t-b", itemId: "b2:0", botId: "b2", type: "content.delta", streamKind: "assistant_text", delta: "审阅脚本"))

        let bothLive = engine.liveMessages(for: room, transcript: []) { botId in
            botId.map { MessageSpeaker(botId: $0, name: $0, color: "green") }
        }
        #expect(bothLive.count == 2)
        #expect(bothLive[0].from?.botId == "b1")
        #expect(bothLive[0].text == "云算力正在检查显存")
        #expect(bothLive[1].from?.botId == "b2")
        #expect(bothLive[1].text == "代码搭档同步审阅脚本")

        // b1 结束（如静默或完成），绝不清空正在流式的 b2
        engine.apply(RuntimeEvent(eventId: "e7", threadId: room, turnId: "t-a", botId: "b1", type: "turn.completed", ok: true))
        let afterB1 = engine.liveMessages(for: room, transcript: []) { botId in
            botId.map { MessageSpeaker(botId: $0, name: $0, color: "blue") }
        }
        #expect(afterB1.count == 1)
        #expect(afterB1[0].from?.botId == "b2")
        #expect(afterB1[0].text == "代码搭档同步审阅脚本")

        // b2 持久化消息落盘后自动无缝收敛
        let saved = WireMessage(id: "msg-99", role: "bot", kind: "text", text: "代码搭档同步审阅脚本", at: 1000, turnId: "t-b", itemId: "b2:0")
        engine.noteSavedMessage(threadId: room, message: saved)
        let afterSaved = engine.liveMessages(for: room, transcript: [saved]) { _ in nil }
        #expect(afterSaved.isEmpty)
    }

    @Test("群聊默认头像 1~6 宫格布局且超出 6 个自动截断")
    func roomAvatarGridPlanCapsAtSixMembers() {
        #expect(RoomAvatarGridPlan.plan(memberCount: 1).rows == [[0]])
        #expect(RoomAvatarGridPlan.plan(memberCount: 3).rows == [[0], [1, 2]])
        #expect(RoomAvatarGridPlan.plan(memberCount: 5).rows == [[0, 1], [2, 3, 4]])
        let six = RoomAvatarGridPlan.plan(memberCount: 6)
        #expect(six.rows == [[0, 1, 2], [3, 4, 5]])
        #expect(six.visibleCount == 6)
        let ten = RoomAvatarGridPlan.plan(memberCount: 10)
        #expect(ten.visibleCount == 6)
        #expect(ten.rows == [[0, 1, 2], [3, 4, 5]])
    }

    @Test("SSE 分块粘包解析、心跳忽略与 ServerFrame 强类型解码")
    func sseByteStreamDecoderHandlesChunkedFramesAndHeartbeats() throws {
        var decoder = SSEByteStreamDecoder()
        let chunk1 = Data(": keepalive\n\nid: s1:12\ndata: {\"kind\":\"hello\",\"cursor\":\"s1:12\"".utf8)
        let chunk2 = Data(",\"resumed\":true}\n\ndata: {\"kind\":\"group.deleted\",\"groupId\":\"g9\"}\n\n".utf8)

        #expect(decoder.feed(chunk1).isEmpty)
        let frames = decoder.feed(chunk2)
        #expect(frames.count == 2)
        #expect(frames[0].id == "s1:12")

        let jsonDecoder = JSONDecoder()
        let frame0 = try jsonDecoder.decode(ServerFrame.self, from: Data(frames[0].data.utf8))
        let frame1 = try jsonDecoder.decode(ServerFrame.self, from: Data(frames[1].data.utf8))
        #expect(frame0 == .hello(cursor: "s1:12", resumed: true))
        #expect(frame1 == .groupDeleted(groupId: "g9"))
    }

    @Test("附件内联标记往返与群聊 @提及 候选提取")
    func attachmentMarkupAndMentionParsing() {
        let composed = AttachmentMarkup.compose(
            text: "帮我看下这张截图",
            attachments: [
                ParsedInlineAttachment(kind: "image", path: "/api/attachments/a.png", name: "shot.png"),
                ParsedInlineAttachment(kind: "file", path: "/api/attachments/report.pdf", name: "report.pdf"),
            ]
        )
        let parsed = AttachmentMarkup.split(composed)
        #expect(parsed.displayText == "帮我看下这张截图")
        #expect(parsed.images.count == 1)
        #expect(parsed.images[0].path == "/api/attachments/a.png")
        #expect(parsed.files.count == 1)
        #expect(parsed.files[0].name == "report.pdf")

        #expect(AttachmentMarkup.activeMentionQuery(in: "你好 @云算") == "云算")
        #expect(AttachmentMarkup.activeMentionQuery(in: "hello@email.com") == nil)
        #expect(AttachmentMarkup.replaceActiveMention(in: "你好 @云算", with: "云算力") == "你好 @云算力 ")
    }

    @Test("Markdown 块级解析与 WireGroup 并发说话人去重提取")
    func markdownBlocksAndWireGroupConcurrentSpeakers() throws {
        let md = """
        ## 方案结论

        第一段正文。

        ```swift
        let x = 1
        ```

        | 成员 | 状态 |
        | --- | --- |
        | 云算力 | 并发中 |

        - 要点一
        - 要点二
        """
        let blocks = MarkdownBlockParser.parse(md)
        #expect(blocks.count == 5)
        if case .heading(_, let level, let text) = blocks[0] {
            #expect(level == 2)
            #expect(text == "方案结论")
        } else {
            Issue.record("首块应为标题")
        }
        if case .codeBlock(_, let lang, let code) = blocks[2] {
            #expect(lang == "swift")
            #expect(code == "let x = 1")
        } else {
            Issue.record("第三块应为代码块")
        }
        if case .table(_, let headers, let rows) = blocks[3] {
            #expect(headers == ["成员", "状态"])
            #expect(rows == [["云算力", "并发中"]])
        } else {
            Issue.record("第四块应为表格")
        }

        let groupJSON = #"{"id":"g1","threadId":"t1","name":"科研推进","memberIds":["b1","b2","b3"],"defaultResponder":{"kind":"everyone"},"unread":false,"working":true,"busyBotId":"b1","busyBotIds":["b1","b2","b3"]}"#
        let group = try JSONDecoder().decode(WireGroup.self, from: Data(groupJSON.utf8))
        #expect(group.activeThreadSpeakerIds == ["b1", "b2", "b3"])
        #expect(group.isCurrentlyWorking)

        #expect(UploadedAttachment.httpPath(for: "/var/data/attachments/abc-123.jpg") == "/api/attachments/abc-123.jpg")
        #expect(UploadedAttachment.httpPath(for: #"C:\data\attachments\abc-123.png"#) == "/api/attachments/abc-123.png")
        #expect(UploadedAttachment.httpPath(for: "/api/attachments/already.webp") == "/api/attachments/already.webp")

        let hashInvite = PairingInvite.parse("https://bot.example.com/pair#code=7KQ2-M9XD-H4TP")
        #expect(hashInvite?.primaryBaseURL.absoluteString == "https://bot.example.com")
        #expect(hashInvite?.token == "7KQ2-M9XD-H4TP")
        let catJSON = #"{"configured":true,"cards":[{"slug":"gmail","label":"Gmail","blurb":"Search and send email","logo":null,"domain":"gmail.com","categories":["communication"]}]}"#
        let cat = try JSONDecoder().decode(ConnectorCatalogResponse.self, from: Data(catJSON.utf8))
        #expect(cat.cards.first?.slug == "gmail")

        let instJSON = #"{"instances":[{"instanceId":"antigravity","displayName":"Google Gemini (Antigravity)","snapshot":{"state":"available"},"models":{"default":"gemini-4-neon","options":[{"id":"gemini-4-neon","label":"Gemini 4 Neon","variants":[{"id":"low","label":"Low"},{"id":"high","label":"High"}]}]},"capabilities":{"modelVariants":true}}]}"#
        let instRes = try JSONDecoder().decode(InstancesResponse.self, from: Data(instJSON.utf8))
        #expect(instRes.instances.first?.isAvailable == true)
        #expect(instRes.instances.first?.models?.options.first?.variants?.count == 2)

        let thinkEngine = ConcurrentLiveReplyEngine()
        thinkEngine.apply(RuntimeEvent(eventId: "th-1", threadId: "t-think", turnId: "u1", botId: "b1", type: "content.delta", streamKind: "reasoning_text", delta: "正在分析"))
        let thinkRows = thinkEngine.liveMessages(for: "t-think", transcript: []) { _ in MessageSpeaker(botId: "b1", name: "科研写作", color: "blue") }
        #expect(thinkRows.first?.kind == "thinking")
        thinkEngine.apply(RuntimeEvent(eventId: "th-2", threadId: "t-think", turnId: "u1", itemId: "m1", botId: "b1", type: "content.delta", streamKind: "assistant_text", delta: "完成"))
        let textRows = thinkEngine.liveMessages(for: "t-think", transcript: []) { _ in MessageSpeaker(botId: "b1", name: "科研写作", color: "blue") }
        #expect(textRows.first?.kind == "text")
        #expect(textRows.first?.text == "完成")
    }
}
