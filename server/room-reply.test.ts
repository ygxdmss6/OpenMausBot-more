import { describe, expect, it } from "vitest";

import type { WireMessage as Message } from "../shared/wire.ts";
import type { RuntimeEvent } from "./contracts.ts";
import {
  couldBeSilentRoomReplyPrefix,
  isPassText,
  OptionalReplyGate,
  ROOM_NO_REPLY_TOKEN,
  roomTurnNarrationIds,
  roomTurnReply,
} from "./room-reply.ts";

const text = (id: string, turnId: string | undefined, extra: Partial<Message> = {}): Message => ({
  id,
  at: 0,
  role: "bot",
  kind: "text",
  text: id,
  ...(turnId ? { turnId } : {}),
  ...extra,
}) as Message;

describe("room replies", () => {
  it("is the turn's final message, not its working notes", () => {
    expect(roomTurnReply(["I'll check my own work history…", "Good, correct layer id…", "Done: the title is fixed."]))
      .toBe("Done: the title is fixed.");
  });

  it("is nothing when the turn said nothing or passed", () => {
    expect(roomTurnReply([])).toBe("");
    expect(roomTurnReply(["  "])).toBe("");
    expect(roomTurnReply(["Working on it", "(pass)"])).toBe("");
    expect(roomTurnReply([ROOM_NO_REPLY_TOKEN])).toBe("");
    for (const pass of [
      "pass",
      "(pass)",
      "Pass.",
      " ( pass ) ",
      "[NO_REPLY]",
      "no_reply",
      "`[NO_REPLY]`",
      "<no_reply/>",
      "<no-reply/>",
      "[SKIP]",
      "[SILENT]",
    ]) {
      expect(isPassText(pass), pass).toBe(true);
    }
    expect(isPassText("passing the build now")).toBe(false);
    expect(isPassText("[NO_REPLY] 其实是说明文字")).toBe(false);
    expect(isPassText("好的，分镜部分我来补充。")).toBe(false);
  });

  it("holds only silent-token prefixes during streaming and suppresses silent completions cleanly", () => {
    const delta = (chunk: string): Extract<RuntimeEvent, { type: "content.delta" }> => ({
      eventId: `ev-${chunk}`,
      provider: "codex",
      createdAt: "2026-01-01T00:00:00Z",
      threadId: "t1",
      type: "content.delta",
      streamKind: "assistant_text",
      delta: chunk,
    });
    const completed = (value: string): Extract<RuntimeEvent, { type: "item.completed" }> => ({
      eventId: "ev-done",
      provider: "codex",
      createdAt: "2026-01-01T00:00:00Z",
      threadId: "t1",
      type: "item.completed",
      itemType: "assistant_text",
      text: value,
    });

    // Silent [NO_REPLY] streamed chunk-by-chunk never flashes to clients.
    const silentGate = new OptionalReplyGate();
    expect(silentGate.onDelta(delta("["))).toEqual({ action: "hold" });
    expect(silentGate.onDelta(delta("NO_"))).toEqual({ action: "hold" });
    expect(silentGate.onDelta(delta("REPLY]"))).toEqual({ action: "hold" });
    expect(silentGate.onItemCompleted(completed("[NO_REPLY]"))).toBe("suppress");
    expect(silentGate.isSilent()).toBe(true);

    // A normal reply starting with "[" flushes the held prefix as soon as it diverges.
    const bracketReplyGate = new OptionalReplyGate();
    expect(bracketReplyGate.onDelta(delta("["))).toEqual({ action: "hold" });
    const flushed = bracketReplyGate.onDelta(delta("方案1] 我来负责分镜"));
    expect(flushed.action).toBe("emit");
    if (flushed.action === "emit") {
      expect(flushed.events).toHaveLength(2);
    }
    expect(bracketReplyGate.onItemCompleted(completed("[方案1] 我来负责分镜"))).toBe("emit");
    expect(bracketReplyGate.isSilent()).toBe(false);

    // Ordinary Chinese/English text unlocks on the very first token with zero buffering.
    expect(couldBeSilentRoomReplyPrefix("我")).toBe(false);
    const directGate = new OptionalReplyGate();
    const first = directGate.onDelta(delta("我来补充一下脚本节奏"));
    expect(first.action).toBe("emit");
    expect(directGate.onItemCompleted(completed("我来补充一下脚本节奏"))).toBe("emit");
    expect(directGate.isSilent()).toBe(false);
  });

  it("finds the working notes of settled turns only", () => {
    const messages = [
      { id: "u", at: 0, role: "user", kind: "text", text: "go" } as Message,
      text("n1", "t1"),
      text("n2", "t1"),
      text("final", "t1", { turnTerminal: true }),
      text("live1", "t2"),
      text("live2", "t2"),
      text("audio", "t3", { attachments: [{ kind: "audio", path: "/a.m4a", mime: "audio/mp4" }] } as Partial<Message>),
      text("t3final", "t3", { turnTerminal: true }),
      text("legacy", undefined),
    ];
    expect([...roomTurnNarrationIds(messages)]).toEqual(["n1", "n2"]);
  });
});
