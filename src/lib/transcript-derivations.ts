import type { Message } from "@/state/store";
import { activeLocale, t } from "@/lib/i18n";
import { isReceipt } from "@/lib/receipts";
import { noticeText } from "@/lib/activity-text";
import type { ServerTextParams } from "../../shared/server-text";
import { signInNotice } from "../../shared/sign-in-notice";

export interface TranscriptLookups {
  editVersions(message: Message): readonly Message[] | undefined;
  replyTarget(message: Message): Message | undefined;
  retryableId: string | undefined;
  newChatHintId: string | undefined;
}

export function transcriptLookups(all: readonly Message[], branch: readonly Message[]): TranscriptLookups {
  const byId = new Map<string, Message>();
  const forks = new Map<string | null, Message[]>();
  for (const message of all) {
    byId.set(message.id, message);
    if (message.role !== "user" || message.kind !== "text") continue;
    const parent = message.parentId ?? null;
    const siblings = forks.get(parent);
    if (siblings) siblings.push(message);
    else forks.set(parent, [message]);
  }
  for (const siblings of forks.values()) siblings.sort((a, b) => a.at - b.at);
  const retryableId = branch.findLast((message) => !isReceipt(message) && !signInNotice(message))?.id;
  const lastCompaction = branch.findLast((message) => message.kind === "compaction");
  return {
    editVersions(message) {
      if (message.role !== "user" || message.kind !== "text") return undefined;
      const versions = forks.get(message.parentId ?? null);
      return versions && versions.length > 1 ? versions : undefined;
    },
    replyTarget: (message) => (message.replyToId ? byId.get(message.replyToId) : undefined),
    retryableId,
    newChatHintId: lastCompaction && !lastCompaction.compaction?.fresh ? lastCompaction.id : undefined,
  };
}

export function localDay(at: number): number {
  const date = new Date(at);
  return Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / 86_400_000;
}

let dates: { locale: string; format: (at: number) => string } | null = null;

export function dayLabel(at: number, today = localDay(Date.now())): string {
  const daysAgo = today - localDay(at);
  if (daysAgo === 0) return t("chat.day.today");
  if (daysAgo === 1) return t("chat.day.yesterday");
  // toLocaleDateString's output, where Intl.DateTimeFormat.format would throw
  if (Number.isNaN(daysAgo)) return "Invalid Date";
  const locale = activeLocale();
  if (dates?.locale !== locale) {
    const formatter = new Intl.DateTimeFormat(locale, { weekday: "short", month: "short", day: "numeric" });
    dates = { locale, format: (value) => formatter.format(value) };
  }
  return dates.format(at);
}

export function botLineText(message: { text?: string; textCode?: string; textParams?: ServerTextParams }): string {
  return noticeText(message.textCode, message.text ?? "", message.textParams);
}

/**
 * Known initial-greeting sentence patterns written by the server when a blank bot is first seeded.
 * If the person later renames the bot, rendering its seeded greeting with the bot's current name
 * keeps the transcript visually consistent without mutating server-stored messages.
 */
const INITIAL_GREETING_PATTERNS: readonly RegExp[] = [
  /^(你好(?: [^，]+)?，我是 )(.+?)(。你希望我帮你做什么？)$/,
  /^(嗨(?: [^，]+)?，我是 )(.+?)(。你想要我幫你做什麼？)$/,
  /^(Hi(?: [^,]+)?, I'm )(.+?)(\. What would you like me to do\?)$/,
  /^(Hola(?: [^,]+)?, soy )(.+?)(\. ¿Qué te gustaría que hiciera\?)$/,
  /^(Oi(?: [^,]+)?, eu sou )(.+?)(\. O que você gostaria que eu fizesse\?)$/,
  /^(안녕하세요(?:, [^.]+님)?\. 저는 )(.+?)(입니다\. 무엇을 도와드릴까요\?)$/,
  /^(Ciao(?: [^,]+)?, sono )(.+?)(\. Cosa vorresti che facessi\?)$/,
];

/** Keeps a seeded setup greeting's introduced name in sync after a bot is renamed. */
export function syncSetupGreetingName(text: string, currentBotName: string | undefined): string {
  const next = currentBotName?.trim();
  if (!next || !text) return text;
  for (const pattern of INITIAL_GREETING_PATTERNS) {
    const match = pattern.exec(text);
    if (match) return `${match[1]}${next}${match[3]}`;
  }
  return text;
}
