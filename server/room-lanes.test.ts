import { describe, expect, it } from "vitest";
import {
  canonicalRoomThreadId,
  isRoomLaneId,
  isRoomLaneOf,
  parseRoomLaneId,
  roomLaneId,
  scopedLaneItemId,
} from "./room-lanes.ts";

describe("room-lanes", () => {
  it("round-trips plain and colon-containing thread and bot ids", () => {
    const lane = roomLaneId("thread-1", "bot-a");
    expect(isRoomLaneId(lane)).toBe(true);
    expect(parseRoomLaneId(lane)).toEqual({ threadId: "thread-1", botId: "bot-a" });
    expect(canonicalRoomThreadId(lane)).toBe("thread-1");
    expect(isRoomLaneOf(lane, "thread-1")).toBe(true);
    expect(isRoomLaneOf(lane, "thread-2")).toBe(false);

    const tricky = roomLaneId("room:sub:1", "bot:x");
    expect(parseRoomLaneId(tricky)).toEqual({ threadId: "room:sub:1", botId: "bot:x" });
    expect(canonicalRoomThreadId(tricky)).toBe("room:sub:1");
    expect(isRoomLaneOf(tricky, "room:sub:1")).toBe(true);
  });

  it("treats canonical thread ids cleanly", () => {
    expect(isRoomLaneId("thread-1")).toBe(false);
    expect(parseRoomLaneId("thread-1")).toBeNull();
    expect(canonicalRoomThreadId("thread-1")).toBe("thread-1");
    expect(isRoomLaneOf("thread-1", "thread-1")).toBe(true);
    expect(isRoomLaneOf("thread-1", "thread-2")).toBe(false);
    expect(parseRoomLaneId("room-lane:")).toBeNull();
    expect(parseRoomLaneId("room-lane:only-one")).toBeNull();
    expect(parseRoomLaneId("room-lane:a:b:c")).toBeNull();
  });

  it("scopes item ids only for concurrent lanes and stays idempotent", () => {
    expect(scopedLaneItemId("msg-1", "bot-a", "turn-1", false)).toBe("msg-1");
    expect(scopedLaneItemId(undefined, "bot-a", "turn-1", false)).toBeUndefined();
    expect(scopedLaneItemId("0", "bot-a", "turn-1", true)).toBe("bot-a:0");
    expect(scopedLaneItemId(undefined, "bot-b", "turn-2", true)).toBe("bot-b:turn-2");
    expect(scopedLaneItemId("bot-a:0", "bot-a", "turn-1", true)).toBe("bot-a:0");
  });
});
