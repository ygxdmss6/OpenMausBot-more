import Foundation

/// 单条实时流式回复项（支持多 Bot 在同一群聊线程中并行流式生长与实时思考态展示）。
public struct LiveReplyItem: Identifiable, Sendable, Equatable {
    public var id: String { key }
    public let key: String
    public let itemId: String?
    public let turnId: String?
    public let botId: String?
    public var text: String
    public var thinking: String
    public let at: Double
    public var done: Bool
    public var savedAs: String?

    public init(
        key: String,
        itemId: String? = nil,
        turnId: String? = nil,
        botId: String? = nil,
        text: String,
        thinking: String = "",
        at: Double,
        done: Bool = false,
        savedAs: String? = nil
    ) {
        self.key = key
        self.itemId = itemId
        self.turnId = turnId
        self.botId = botId
        self.text = text
        self.thinking = thinking
        self.at = at
        self.done = done
        self.savedAs = savedAs
    }
}

/// 纯 Swift 多 Bot 并发流式状态机，与 Web 端 `live-reply.ts` 保持同等核心不变式：
/// 1. 同一 `threadId` 下允许多个不同 `botId` 的 open 流式项并存，互不清空；
/// 2. 某位成员 `turn.started` 或 `turn.completed` 仅收敛自己的未落盘项，不影响旁边并发打字的队友；
/// 3. 持久化 `WireMessage` 到达且匹配 `itemId`（或同 `turnId`）后无缝接管，绝不出现双份气泡或闪烁。
public final class ConcurrentLiveReplyEngine: @unchecked Sendable {
    private struct ThreadState {
        var items: [LiveReplyItem] = []
        var skipping: Bool = false
    }

    private var threads: [String: ThreadState] = [:]
    private var seenEventIds: [String] = []
    private var seenEventSet: Set<String> = []
    private let maxSeenEvents = 4096
    private let maxItemsPerThread = 32
    private var gapped = false
    private var boundarySinceGap: Set<String> = []

    public init() {}

    public func items(for threadId: String) -> [LiveReplyItem] {
        threads[threadId]?.items ?? []
    }

    public func apply(_ event: RuntimeEvent, nowMs: Double = Date().timeIntervalSince1970 * 1000) {
        let threadId = event.threadId
        var state = threads[threadId] ?? ThreadState()

        switch event.type {
        case "content.delta":
            let isText = event.streamKind == "assistant_text"
            let isThinking = event.streamKind == "reasoning_text"
            guard (isText || isThinking),
                  let delta = event.delta, !delta.isEmpty,
                  markFirstSeen(event.eventId),
                  !state.skipping else {
                return
            }
            if gapped && !boundarySinceGap.contains(threadId) { return }

            if let idx = matchingOpenIndex(in: state.items, itemId: isText ? event.itemId : nil, turnId: event.turnId, botId: event.botId) {
                if !state.items[idx].done {
                    if isText {
                        state.items[idx].text += delta
                    } else {
                        state.items[idx].thinking += delta
                        if state.items[idx].thinking.count > 400 {
                            state.items[idx].thinking = String(state.items[idx].thinking.suffix(320))
                        }
                    }
                }
            } else {
                // 仅清除同一发言者（或无 botId 标记的）旧未完成项；其他并发成员的流式气泡完整保留。
                state.items.removeAll { item in
                    !item.done && (event.botId == nil || item.botId == nil || item.botId == event.botId)
                }
                let fresh = LiveReplyItem(
                    key: event.itemId ?? event.eventId,
                    itemId: isText ? event.itemId : nil,
                    turnId: event.turnId,
                    botId: event.botId,
                    text: isText ? delta : "",
                    thinking: isThinking ? delta : "",
                    at: nowMs,
                    done: false
                )
                state.items.append(fresh)
                if state.items.count > maxItemsPerThread {
                    state.items = Array(state.items.suffix(maxItemsPerThread))
                }
            }
            save(state, for: threadId)

        case "item.completed":
            guard event.itemType == "assistant_text", markFirstSeen(event.eventId) else { return }
            if gapped { boundarySinceGap.insert(threadId) }
            if let idx = matchingOpenIndex(in: state.items, itemId: event.itemId, turnId: event.turnId, botId: event.botId),
               !state.items[idx].done {
                if let text = event.text {
                    state.items[idx].text = text
                }
                state.items[idx].done = true
            }
            state.skipping = false
            save(state, for: threadId)

        case "item.started":
            if event.itemType == "tool", gapped {
                boundarySinceGap.insert(threadId)
            }

        case "turn.started":
            if gapped { boundarySinceGap.insert(threadId) }
            state.items = state.items.filter { item in
                if let eventBotId = event.botId, let itemBotId = item.botId, itemBotId != eventBotId {
                    return true
                }
                return item.savedAs != nil && event.turnId != nil && item.turnId == event.turnId
            }
            state.skipping = false
            save(state, for: threadId)

        case "turn.completed", "cap.exhausted", "session.exited":
            handleTurnEnd(event: event, state: &state, threadId: threadId)

        case "runtime.error":
            if event.terminal == true {
                handleTurnEnd(event: event, state: &state, threadId: threadId)
            }

        default:
            break
        }
    }

    public func noteSavedMessage(threadId: String, message: WireMessage) {
        guard message.role == "bot", message.kind == "text", var state = threads[threadId] else { return }
        if state.items.contains(where: { $0.savedAs == message.id }) { return }

        let index: Int?
        if let itemId = message.itemId {
            index = state.items.firstIndex(where: { $0.itemId == itemId })
        } else {
            index = state.items.firstIndex(where: { item in
                item.itemId == nil && item.done && item.savedAs == nil && sameTurn(item.turnId, message.turnId)
            })
        }
        guard let idx = index else { return }
        state.items[idx].savedAs = message.id
        save(state, for: threadId)
    }

    /// 过滤掉已被持久消息列表覆盖的流式气泡，返回仍应渲染在列表底部的临时流式消息列表。
    public func liveMessages(
        for threadId: String,
        transcript: [WireMessage],
        speakerResolver: (String?) -> MessageSpeaker?
    ) -> [WireMessage] {
        guard var state = threads[threadId], !state.items.isEmpty else { return [] }
        let savedIds = Set(transcript.map(\.id))
        let savedItemIds = Set(transcript.compactMap(\.itemId))

        var remaining: [LiveReplyItem] = []
        var rows: [WireMessage] = []
        for item in state.items {
            let settledByItem = item.itemId.map { savedItemIds.contains($0) } ?? false
            let settledById = item.savedAs.map { savedIds.contains($0) } ?? false
            if settledByItem || settledById {
                continue
            }
            remaining.append(item)
            let shown = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !shown.isEmpty {
                rows.append(
                    WireMessage(
                        id: "live:\(item.key)",
                        role: "bot",
                        kind: "text",
                        text: item.text,
                        at: item.at,
                        turnId: item.turnId,
                        itemId: item.itemId,
                        from: speakerResolver(item.botId)
                    )
                )
            } else if !item.thinking.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !item.done {
                let compact = item.thinking
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let preview = compact.count > 72 ? "…\(compact.suffix(72))" : compact
                rows.append(
                    WireMessage(
                        id: "live:thinking:\(item.key)",
                        role: "bot",
                        kind: "thinking",
                        text: preview,
                        at: item.at,
                        turnId: item.turnId,
                        itemId: item.itemId,
                        from: speakerResolver(item.botId)
                    )
                )
            }
        }
        if remaining.count != state.items.count {
            state.items = remaining
            save(state, for: threadId)
        }
        return rows
    }

    public func stop(threadId: String) {
        var state = threads[threadId] ?? ThreadState()
        state.skipping = true
        save(state, for: threadId)
    }

    public func markStreamGap() {
        gapped = true
        boundarySinceGap.removeAll()
        for (threadId, var state) in threads {
            state.items = state.items.filter { $0.savedAs != nil }
            save(state, for: threadId)
        }
    }

    public func reset() {
        threads.removeAll()
        seenEventIds.removeAll()
        seenEventSet.removeAll()
        gapped = false
        boundarySinceGap.removeAll()
    }

    // MARK: - 内部辅助

    private func handleTurnEnd(event: RuntimeEvent, state: inout ThreadState, threadId: String) {
        if gapped { boundarySinceGap.insert(threadId) }
        let scopedEnd = event.botId != nil
        state.items = state.items.filter { item in
            if item.savedAs != nil { return true }
            if scopedEnd, let itemBotId = item.botId, itemBotId != event.botId { return true }
            if scopedEnd, let eventTurnId = event.turnId, let itemTurnId = item.turnId, itemTurnId != eventTurnId { return true }
            return false
        }
        state.skipping = false
        save(state, for: threadId)
    }

    private func matchingOpenIndex(in items: [LiveReplyItem], itemId: String?, turnId: String?, botId: String?) -> Int? {
        if let itemId {
            return items.firstIndex(where: { $0.itemId == itemId })
        }
        for i in stride(from: items.count - 1, through: 0, by: -1) {
            let item = items[i]
            if item.itemId == nil && !item.done && sameTurn(item.turnId, turnId) && (botId == nil || item.botId == nil || item.botId == botId) {
                return i
            }
            if botId == nil { break }
        }
        return nil
    }

    private func sameTurn(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return true }
        return a == b
    }

    private func markFirstSeen(_ eventId: String) -> Bool {
        guard seenEventSet.insert(eventId).inserted else { return false }
        seenEventIds.append(eventId)
        if seenEventIds.count > maxSeenEvents {
            let dropped = seenEventIds.removeFirst()
            seenEventSet.remove(dropped)
        }
        return true
    }

    private func save(_ state: ThreadState, for threadId: String) {
        if state.items.isEmpty && !state.skipping {
            threads.removeValue(forKey: threadId)
        } else {
            threads[threadId] = state
        }
    }
}
