/**
 * Follows Hermes Agent's desktop group chat (MIT): the newest assistant
 * message is the reply, and an empty, "(pass)", or "[NO_REPLY]" reply is no reply.
 */
import type { WireMessage as Message } from "../shared/wire.ts";
import type { RuntimeEvent } from "./contracts.ts";
import { serverLine } from "./server-lines.ts";

export const ROOM_NO_REPLY_TOKEN = "[NO_REPLY]";

export const ROOM_OPTIONAL_REPLY_SYSTEM_PROMPT = [
  "Group chat autonomy: every member sees plain messages in this room in parallel and independently decides whether to reply.",
  "Reply ONLY if the message relates to your role or expertise, asks something you can concretely help with, or you have distinct value to add (focus strictly on your own domain rather than answering for teammates who are reading in parallel).",
  `If the message is outside your role, already well-covered by a teammate above, or needs nothing from you, stay silent by outputting ONLY ${ROOM_NO_REPLY_TOKEN} (no explanation, no acknowledgement, and do not start tools).`,
].join(" ");

export function optionalReplyRoomTail(botName: string): string {
  return `(Read the conversation above as ${botName}. Reply only if this concerns your role or you have distinct value to add; otherwise reply with ONLY ${ROOM_NO_REPLY_TOKEN} to stay silent.)`;
}

const SILENT_TOKENS = [
  "[NO_REPLY]",
  "[NO-REPLY]",
  "NO_REPLY",
  "NO-REPLY",
  "<NO_REPLY/>",
  "<NO-REPLY/>",
  "<NO_REPLY />",
  "<NO-REPLY />",
  "(PASS)",
  "PASS",
  "[PASS]",
  "[SKIP]",
  "[SILENT]",
] as const;

const MAX_SILENT_PREFIX_LENGTH = 20;

function stripSilentDecorators(text: string): string {
  return text.trim().replace(/^[\s`*_]+|[\s`*_.,。!！]+$/g, "").replace(/\s+/g, " ").toUpperCase();
}

export function isPassText(text: string | undefined): boolean {
  const trimmed = (text ?? "").trim();
  if (!trimmed) return true;
  if (/^\(?\s*pass\s*\)?\.?$/i.test(trimmed)) return true;
  const normalized = stripSilentDecorators(trimmed);
  if (!normalized) return true;
  return (SILENT_TOKENS as readonly string[]).includes(normalized);
}

/**
 * Streaming prefix probe: returns true while accumulated assistant text could still
 * complete into a silent-pass token, so deltas are briefly buffered without flashing
 * "[NO_REPLY]" in the UI. Unlocks on the very first non-matching character.
 */
export function couldBeSilentRoomReplyPrefix(text: string): boolean {
  const leading = text.replace(/^[\s`*_]+/, "");
  if (!leading) return true;
  if (leading.length > MAX_SILENT_PREFIX_LENGTH) return false;
  const normalized = leading.replace(/\s+/g, " ").toUpperCase();
  const withoutTrailing = normalized.replace(/[\s`*_.,。!！]+$/, "");
  if (!withoutTrailing) return true;
  for (const token of SILENT_TOKENS) {
    if (token.startsWith(withoutTrailing)) return true;
    if (withoutTrailing === token && /^[\s`*_.,。!！]*$/.test(normalized.slice(withoutTrailing.length))) {
      return true;
    }
  }
  return false;
}

export type OptionalDeltaAction =
  | { action: "hold" }
  | { action: "emit"; events: RuntimeEvent[] };

/**
 * Per-turn streaming gate for optional group replies: holds only the few leading
 * tokens that match a silent-pass prefix, immediately unlocks for real replies,
 * and cleanly drops silent pass items before broadcast or persistence.
 */
export class OptionalReplyGate {
  private unlocked = false;
  private hadVisibleText = false;
  private suppressedSilent = false;
  private bufferText = "";
  private bufferedEvents: RuntimeEvent[] = [];

  onDelta(event: Extract<RuntimeEvent, { type: "content.delta" }>): OptionalDeltaAction {
    if (this.unlocked) return { action: "emit", events: [event] };
    this.bufferText += event.delta;
    this.bufferedEvents.push(event);
    if (couldBeSilentRoomReplyPrefix(this.bufferText)) {
      return { action: "hold" };
    }
    this.unlocked = true;
    const events = this.bufferedEvents;
    this.bufferedEvents = [];
    return { action: "emit", events };
  }

  onItemCompleted(event: Extract<RuntimeEvent, { type: "item.completed" }>): "suppress" | "emit" {
    if (event.itemType !== "assistant_text") return "emit";
    if (!this.hadVisibleText && isPassText(event.text)) {
      this.suppressedSilent = true;
      this.bufferText = "";
      this.bufferedEvents = [];
      return "suppress";
    }
    this.unlocked = true;
    this.hadVisibleText = true;
    this.bufferedEvents = [];
    this.bufferText = "";
    return "emit";
  }

  isSilent(): boolean {
    if (this.hadVisibleText) return false;
    return this.suppressedSilent || isPassText(this.bufferText);
  }
}

export function roomTurnReply(texts: readonly string[]): string {
  const last = texts.at(-1)?.trim() ?? "";
  return isPassText(last) ? "" : last;
}

export function roomTurnNarrationIds(messages: readonly Message[]): Set<string> {
  const settled = new Set<string>();
  for (const message of messages) {
    if (message.role === "bot" && message.kind === "text" && message.turnId && message.turnTerminal) settled.add(message.turnId);
  }
  const narration = new Set<string>();
  for (const message of messages) {
    if (
      message.role === "bot" &&
      message.kind === "text" &&
      message.turnId &&
      !message.turnTerminal &&
      !message.attachments?.length &&
      settled.has(message.turnId)
    ) narration.add(message.id);
  }
  return narration;
}

export const ROOM_SUMMARY_REASK =
  "Your last turn in this room ended without a final message to the room. Reply now with one short message (1–3 lines): your result, or that you could not finish and why. Do not start new work.";

export function finishedWithoutSummaryLine(name: string, reasking: boolean, language?: string): string {
  return serverLine(language, reasking ? "server.rooms.finishedNoSummaryAsking" : "server.rooms.finishedNoSummary", { bot: name });
}
