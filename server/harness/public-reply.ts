// A reply's runtime events as every client receives them: a finished reply's text as its saved message holds it (the
// goal envelope out, credentials and held secrets masked), so the streamed bubble is swapped for the same words; and a
// room reply's words naming the member who speaks them. Streamed words themselves go out as the engine writes them.
import type { RuntimeEvent } from "../contracts.ts";
import { redactSecretsInText } from "../redact.ts";
import { visibleCoordinatorText } from "../group-goal-run.ts";
import { canonicalRoomThreadId, isRoomLaneId, scopedLaneItemId } from "../room-lanes.ts";

/** A finished reply as its saved message holds it. */
export function savedReplyText(text: string): string {
  return redactSecretsInText(text.includes("openmaus-goal>") ? visibleCoordinatorText(text) : text);
}

export function publicReplyEvent(event: RuntimeEvent, speakerId?: string): RuntimeEvent {
  const concurrentLane = isRoomLaneId(event.threadId);
  const threadId = concurrentLane ? canonicalRoomThreadId(event.threadId) : event.threadId;
  const scopedItemId = event.type === "content.delta" || (event.type === "item.completed" && event.itemType === "assistant_text")
    ? scopedLaneItemId(event.itemId, speakerId, event.turnId, concurrentLane)
    : event.itemId;
  const withSpeaker = speakerId && (concurrentLane || (event.type === "content.delta" && event.streamKind === "assistant_text") || (event.type === "item.completed" && event.itemType === "assistant_text") || event.type === "turn.started" || event.type === "turn.completed")
    ? { botId: speakerId }
    : {};
  const normalized = concurrentLane || Object.keys(withSpeaker).length > 0 || scopedItemId !== event.itemId
    ? { ...event, threadId, ...withSpeaker, ...(scopedItemId !== undefined ? { itemId: scopedItemId } : {}) }
    : event;
  if (normalized.type === "item.completed" && normalized.itemType === "assistant_text") {
    return { ...normalized, text: savedReplyText(normalized.text) };
  }
  return normalized;
}
