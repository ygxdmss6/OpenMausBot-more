import { roomSpeakerIds, roomThreadQueue, roomThreadSpeakerIds } from "@/lib/room-threads";
import type { Bot, Group, Message } from "@/state/store";

export type RoomWorkerRole = "speaking" | "queued" | "otherThread" | "collaborating";

export interface RoomWorkingEntry {
  bot: Bot;
  role: RoomWorkerRole;
}

export interface RoomCollaborationPair {
  id: string;
  asker: Pick<Bot, "id" | "name" | "color" | "mascotBody" | "mascotBodyColor" | "mascotFaceColor" | "mascotMaterial" | "avatarUrl" | "avatarCrop">;
  helper: Pick<Bot, "id" | "name" | "color" | "mascotBody" | "mascotBodyColor" | "mascotFaceColor" | "mascotMaterial" | "avatarUrl" | "avatarCrop">;
  active: boolean;
}

/**
 * Collects every bot actively working, queued, or collaborating in a room,
 * deduplicated in priority order: current speaker -> queued in thread ->
 * speaking in sibling threads -> busy/collaborating room members.
 */
export function collectRoomWorkingBots(
  group: Pick<Group, "threadId" | "working" | "busyBotId" | "busyBotIds" | "tasks" | "queue">,
  members: readonly Bot[],
  options?: { excludeSpeaker?: boolean },
): RoomWorkingEntry[] {
  const byId = new Map(members.map((member) => [member.id, member]));
  const seen = new Set<string>();
  const result: RoomWorkingEntry[] = [];

  const push = (botId: string | null | undefined, role: RoomWorkerRole) => {
    if (!botId || seen.has(botId)) return;
    const bot = byId.get(botId);
    if (!bot) return;
    seen.add(botId);
    result.push({ bot, role });
  };

  const currentSpeakerIds = roomThreadSpeakerIds(group, group.threadId);
  const currentSpeakerSet = new Set(currentSpeakerIds);
  if (!options?.excludeSpeaker) {
    for (const speakerId of currentSpeakerIds) {
      push(speakerId, "speaking");
    }
  }

  for (const entry of roomThreadQueue(group, group.threadId)) {
    push(entry.botId, "queued");
  }

  for (const speakerId of roomSpeakerIds(group)) {
    if (options?.excludeSpeaker && currentSpeakerSet.has(speakerId)) continue;
    push(speakerId, "otherThread");
  }

  for (const member of members) {
    if (options?.excludeSpeaker && currentSpeakerSet.has(member.id)) continue;
    if (member.busy || member.waitingForTeammates) {
      push(member.id, "collaborating");
    }
  }

  return result;
}

/**
 * Finds live inter-bot collaborations visible in the current room's recent turn
 * (active handoff / comm activity rows where a bot is delegating to another bot).
 */
export function collectActiveRoomCollaborations(
  messages: readonly Message[],
  allBots: readonly Bot[],
): RoomCollaborationPair[] {
  const byId = new Map(allBots.map((bot) => [bot.id, bot]));
  const lastUserIndex = messages.findLastIndex((message) => message.role === "user");
  const windowMessages = lastUserIndex >= 0 ? messages.slice(lastUserIndex + 1) : messages.slice(-12);
  const seen = new Set<string>();
  const pairs: RoomCollaborationPair[] = [];

  for (let i = windowMessages.length - 1; i >= 0; i -= 1) {
    const message = windowMessages[i]!;
    if (message.kind !== "activity" || !message.tool || !message.from) continue;
    const active =
      message.tool.ok === undefined ||
      message.handoff?.state === "working" ||
      message.handoff?.state === "claimed";
    if (!active) continue;

    const targetBotId = message.comm?.withBotId ?? message.threadRef?.botId;
    if (!targetBotId || targetBotId === message.from.botId) continue;

    const askerBot = byId.get(message.from.botId) ?? {
      id: message.from.botId,
      name: message.from.name,
      color: message.from.color,
    };
    const helperBot = byId.get(targetBotId) ?? (message.comm
      ? { id: targetBotId, name: message.comm.withName, color: message.comm.withColor }
      : undefined);
    if (!helperBot) continue;

    const pairKey = `${askerBot.id}->${helperBot.id}`;
    if (seen.has(pairKey)) continue;
    seen.add(pairKey);
    pairs.push({
      id: message.handoff?.id ?? message.id,
      asker: askerBot,
      helper: helperBot,
      active,
    });
  }

  return pairs.reverse();
}

export function roomWorkerRoleLabel(role: RoomWorkerRole, locale: string): string {
  const zh = locale.toLowerCase().startsWith("zh");
  switch (role) {
    case "speaking":
      return zh ? "正在回复" : "speaking";
    case "queued":
      return zh ? "排队等待中" : "queued";
    case "otherThread":
      return zh ? "在同群其他话题中工作" : "working in another thread";
    case "collaborating":
      return zh ? "后台协作中" : "collaborating";
  }
}

/**
 * Formats Grok-style compact multi-bot working status summary:
 * - 1 bot:  "科研审稿 正在工作…" / "科研审稿 正在完成…"
 * - 2 bots: "科研审稿、科研执行 正在工作…"
 * - 3+ bots: "科研审稿、科研执行 和另外 2 个正在工作…"
 */
export function formatRoomWorkingSummary(
  workers: readonly RoomWorkingEntry[],
  locale: string,
  options?: { finishing?: boolean; fallbackWorking?: boolean },
): string | null {
  const zh = locale.toLowerCase().startsWith("zh");
  if (workers.length === 0) {
    if (!options?.fallbackWorking) return null;
    return zh ? "团队正在工作…" : "Team is working…";
  }

  if (workers.length === 1) {
    const name = workers[0]!.bot.name;
    if (options?.finishing) {
      return zh ? `${name} 正在完成…` : `${name} is finishing…`;
    }
    return zh ? `${name} 正在工作…` : `${name} is working…`;
  }

  const first = workers[0]!.bot.name;
  const second = workers[1]!.bot.name;

  if (workers.length === 2) {
    return zh ? `${first}、${second} 正在工作…` : `${first} and ${second} are working…`;
  }

  const rest = workers.length - 2;
  return zh
    ? `${first}、${second} 和另外 ${rest} 个正在工作…`
    : `${first}, ${second} and ${rest} more are working…`;
}
