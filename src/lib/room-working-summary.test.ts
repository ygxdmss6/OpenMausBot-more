import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { afterEach, describe, expect, it } from "vitest";
import { setLocale } from "@/lib/i18n";
import { RoomWorkingBar } from "@/components/RoomWorkingBar";
import type { Bot, Group, Message } from "@/state/store";
import {
  collectActiveRoomCollaborations,
  collectRoomWorkingBots,
  formatRoomWorkingSummary,
} from "./room-working-summary";

afterEach(() => {
  setLocale("en");
});

const makeBot = (id: string, name: string, extra: Partial<Bot> = {}): Bot => ({
  id,
  threadId: `${id}-main`,
  name,
  title: "",
  description: "",
  color: "green",
  notifications: true,
  unread: false,
  messages: [],
  modelSelection: { instanceId: "codex", model: "gpt" },
  ...extra,
} as Bot);

const makeGroup = (patch: Partial<Group> = {}): Group => ({
  id: "g1",
  threadId: "g1-main",
  name: "科研推进",
  memberIds: ["b1", "b2", "b3", "b4"],
  defaultResponder: { kind: "everyone" },
  bulletin: "",
  unread: false,
  createdAt: 1,
  messages: [],
  ...patch,
});

describe("room working summary", () => {
  const b1 = makeBot("b1", "科研审稿", { color: "green" });
  const b2 = makeBot("b2", "科研执行", { color: "blue" });
  const b3 = makeBot("b3", "科研写作", { color: "purple" });
  const b4 = makeBot("b4", "实验管家", { color: "orange", busy: true });
  const members = [b1, b2, b3, b4];

  it("collects speaker, queued members, sibling thread speakers, and busy collaborators without duplicates", () => {
    const group = makeGroup({
      busyBotId: "b1",
      tasks: [
        { threadId: "g1-main", title: "主话题", createdAt: 1, working: true, busyBotId: "b1" },
        { threadId: "g1-side", title: "分支", createdAt: 2, working: true, busyBotId: "b3" },
      ],
      queue: [
        { botId: "b1", threadId: "g1-main", state: "running", position: 1, of: 2 },
        { botId: "b2", threadId: "g1-main", state: "queued", position: 2, of: 2, waitingForBotId: "b1" },
      ],
    });
    const workers = collectRoomWorkingBots(group, members);
    expect(workers.map((item) => [item.bot.id, item.role])).toEqual([
      ["b1", "speaking"],
      ["b2", "queued"],
      ["b3", "otherThread"],
      ["b4", "collaborating"],
    ]);
    expect(formatRoomWorkingSummary(workers, "zh")).toBe("科研审稿、科研执行 和另外 2 个正在工作…");
    expect(formatRoomWorkingSummary(workers, "en")).toBe("科研审稿, 科研执行 and 2 more are working…");
  });

  it("formats single-bot working, finishing, two-bot, and fallback summaries cleanly", () => {
    expect(formatRoomWorkingSummary([{ bot: b1, role: "speaking" }], "zh")).toBe("科研审稿 正在工作…");
    expect(formatRoomWorkingSummary([{ bot: b1, role: "speaking" }], "zh", { finishing: true })).toBe("科研审稿 正在完成…");
    expect(formatRoomWorkingSummary([{ bot: b1, role: "speaking" }, { bot: b2, role: "queued" }], "zh")).toBe("科研审稿、科研执行 正在工作…");
    expect(formatRoomWorkingSummary([], "zh", { fallbackWorking: true })).toBe("团队正在工作…");
    expect(formatRoomWorkingSummary([], "zh")).toBeNull();
  });

  it("extracts active inter-bot collaboration pairs from the latest room turn", () => {
    const messages: Message[] = [
      { id: "u1", role: "user", kind: "text", text: "进度如何", at: 10 },
      {
        id: "c1",
        role: "bot",
        kind: "activity",
        at: 20,
        from: { botId: "b1", name: "科研审稿", color: "green" },
        comm: { groupId: "g1", threadId: "g1-main", withBotId: "b2", withName: "科研执行", withColor: "blue" },
        tool: { name: "发消息给 科研执行" },
      },
      {
        id: "c2",
        role: "bot",
        kind: "activity",
        at: 25,
        from: { botId: "b3", name: "科研写作", color: "purple" },
        threadRef: { botId: "b4", threadId: "b4-work", title: "核账" },
        tool: { name: "Sent to 实验管家", ok: true },
        handoff: { id: "h-1", state: "working", at: 25 },
      },
    ];
    const pairs = collectActiveRoomCollaborations(messages, members);
    expect(pairs.map((pair) => `${pair.asker.name}->${pair.helper.name}`)).toEqual([
      "科研审稿->科研执行",
      "科研写作->实验管家",
    ]);
  });

  it("renders RoomWorkingBar with spinning geometric avatars, Chinese multi-bot count, and collaboration pill", () => {
    setLocale("zh");
    const group = makeGroup({
      busyBotId: "b1",
      queue: [
        { botId: "b1", threadId: "g1-main", state: "running", position: 1, of: 3 },
        { botId: "b2", threadId: "g1-main", state: "queued", position: 2, of: 3, waitingForBotId: "b1" },
        { botId: "b3", threadId: "g1-main", state: "queued", position: 3, of: 3, waitingForBotId: "b1" },
      ],
      messages: [
        { id: "u1", role: "user", kind: "text", text: "进度如何", at: 10 },
        {
          id: "c1",
          role: "bot",
          kind: "activity",
          at: 20,
          from: { botId: "b1", name: "科研审稿", color: "green" },
          comm: { groupId: "g1", threadId: "g1-main", withBotId: "b2", withName: "科研执行", withColor: "blue" },
          tool: { name: "已发送给 科研执行" },
        },
      ],
    });
    const markup = renderToStaticMarkup(
      createElement(RoomWorkingBar, { group, members, allBots: members }),
    );
    expect(markup).toContain('data-room-working-bar="true"');
    expect(markup).toContain('data-room-collab-bar="true"');
    expect(markup).toContain('data-geo-motion-mode="thinking"');
    expect(markup).toContain("科研审稿、科研执行 和另外 2 个正在工作…");
  });

  it("collects all concurrent speakers from busyBotIds on the active thread", () => {
    const group = makeGroup({
      working: true,
      busyBotId: "b1",
      busyBotIds: ["b1", "b2", "b3"],
      tasks: [
        { threadId: "g1-main", title: "主话题", createdAt: 1, working: true, busyBotId: "b1", busyBotIds: ["b1", "b2", "b3"] },
      ],
    });
    const workers = collectRoomWorkingBots(group, [b1, b2, b3, makeBot("b4", "实验管家")]);
    expect(workers.map((item) => [item.bot.id, item.role])).toEqual([
      ["b1", "speaking"],
      ["b2", "speaking"],
      ["b3", "speaking"],
    ]);
    expect(formatRoomWorkingSummary(workers, "zh")).toBe("科研审稿、科研执行 和另外 1 个正在工作…");
  });
});
