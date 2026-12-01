/**
 * Virtual per-member execution lanes for concurrent group-chat turns.
 *
 * Underlying provider drivers and transient turn maps are keyed by `threadId`.
 * When multiple room members work in parallel with no dependency between them,
 * each member executes on its own lane id (`room-lane:<threadId>:<botId>`) while
 * persisted messages, shared context, folder pinning, and internal capability
 * scopes stay on the canonical room `threadId`.
 */

const ROOM_LANE_PREFIX = "room-lane:";

export interface ParsedRoomLane {
  threadId: string;
  botId: string;
}

export function roomLaneId(threadId: string, botId: string): string {
  return `${ROOM_LANE_PREFIX}${encodeURIComponent(threadId)}:${encodeURIComponent(botId)}`;
}

export function parseRoomLaneId(id: string): ParsedRoomLane | null {
  if (!id.startsWith(ROOM_LANE_PREFIX)) return null;
  const rest = id.slice(ROOM_LANE_PREFIX.length);
  const sep = rest.indexOf(":");
  if (sep <= 0 || sep === rest.length - 1) return null;
  const rawThread = rest.slice(0, sep);
  const rawBot = rest.slice(sep + 1);
  if (rawBot.includes(":")) return null;
  try {
    const threadId = decodeURIComponent(rawThread);
    const botId = decodeURIComponent(rawBot);
    if (!threadId || !botId) return null;
    return { threadId, botId };
  } catch {
    return null;
  }
}

export function isRoomLaneId(id: string): boolean {
  return parseRoomLaneId(id) !== null;
}

export function canonicalRoomThreadId(id: string): string {
  return parseRoomLaneId(id)?.threadId ?? id;
}

export function isRoomLaneOf(candidate: string, threadId: string): boolean {
  return candidate === threadId || parseRoomLaneId(candidate)?.threadId === threadId;
}

/**
 * Produces a speaker-scoped item id for concurrent room lanes so two engines
 * emitting short or missing item ids (e.g. "0" or undefined) never collide in
 * the live-reply stream or persisted transcript.
 */
export function scopedLaneItemId(
  itemId: string | undefined,
  botId: string | undefined,
  turnId: string | undefined,
  concurrentLane: boolean,
): string | undefined {
  if (!concurrentLane || !botId) return itemId;
  const base = itemId ?? turnId ?? "live";
  const prefix = `${botId}:`;
  return base.startsWith(prefix) ? base : `${prefix}${base}`;
}
