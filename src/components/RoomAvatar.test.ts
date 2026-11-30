// @vitest-environment happy-dom
import { createElement } from "react";
import { flushSync } from "react-dom";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import type { Group } from "@/state/store";
import { patchedGroups } from "@/state/room-frames";
import {
  MAX_ROOM_AVATAR_MEMBERS,
  RoomAvatar,
  roomAvatarCollageRows,
  roomAvatarMembers,
  roomAvatarTileMetrics,
  validRoomAvatarUrl,
  type RoomAvatarMember,
} from "./RoomAvatar";

const makeMember = (index: number): RoomAvatarMember => ({
  id: `bot-${index}`,
  name: `Bot ${index}`,
  color: "green",
});

let host: HTMLDivElement;
let root: Root;

beforeEach(() => {
  host = document.createElement("div");
  document.body.append(host);
  root = createRoot(host);
});

afterEach(() => {
  flushSync(() => root.unmount());
  host.remove();
  document.body.innerHTML = "";
});

describe("RoomAvatar helpers", () => {
  it("keeps at most 6 members and omits everything beyond the 6th", () => {
    const nine = Array.from({ length: 9 }, (_, index) => makeMember(index + 1));
    const shown = roomAvatarMembers(nine);
    expect(shown).toHaveLength(MAX_ROOM_AVATAR_MEMBERS);
    expect(shown.map((member) => member.id)).toEqual(["bot-1", "bot-2", "bot-3", "bot-4", "bot-5", "bot-6"]);
  });

  it("computes balanced collage rows for 0..9 members", () => {
    expect(roomAvatarCollageRows(0)).toEqual([]);
    expect(roomAvatarCollageRows(1)).toEqual([1]);
    expect(roomAvatarCollageRows(2)).toEqual([2]);
    expect(roomAvatarCollageRows(3)).toEqual([1, 2]);
    expect(roomAvatarCollageRows(4)).toEqual([2, 2]);
    expect(roomAvatarCollageRows(5)).toEqual([2, 3]);
    expect(roomAvatarCollageRows(6)).toEqual([3, 3]);
    expect(roomAvatarCollageRows(9)).toEqual([3, 3]);
  });

  it("computes positive tile sizes even for compact sidebar sizes", () => {
    expect(roomAvatarTileMetrics(22, 6).tileSize).toBeGreaterThanOrEqual(6);
    expect(roomAvatarTileMetrics(36, 4).tileSize).toBeGreaterThanOrEqual(12);
    expect(roomAvatarTileMetrics(68, 6).tileSize).toBeGreaterThanOrEqual(16);
  });

  it("accepts only stored attachment image URLs", () => {
    expect(validRoomAvatarUrl("/api/attachments/room-123.png")).toBe("/api/attachments/room-123.png");
    expect(validRoomAvatarUrl("/api/attachments/room-123.webp")).toBe("/api/attachments/room-123.webp");
    expect(validRoomAvatarUrl("https://example.com/a.png")).toBeUndefined();
    expect(validRoomAvatarUrl("/api/attachments/evil.svg")).toBeUndefined();
    expect(validRoomAvatarUrl(null)).toBeUndefined();
  });
});

describe("RoomAvatar component", () => {
  it("renders a custom uploaded avatar when avatarUrl is valid", () => {
    const members = [makeMember(1), makeMember(2)];
    flushSync(() => {
      root.render(createElement(RoomAvatar, {
        group: { name: "Alpha", avatarUrl: "/api/attachments/group-pic.png" },
        members,
        size: 48,
      }));
    });
    const el = host.querySelector('[data-room-avatar="picture"]');
    expect(el).not.toBeNull();
    const img = el?.querySelector("img");
    expect(img?.getAttribute("src")).toBe("/api/attachments/group-pic.png");
    expect(host.querySelectorAll("[data-room-avatar-member]")).toHaveLength(0);
  });

  it("falls back to the member collage when the custom image fails to load", () => {
    const members = [makeMember(1), makeMember(2), makeMember(3)];
    flushSync(() => {
      root.render(createElement(RoomAvatar, {
        group: { name: "Alpha", avatarUrl: "/api/attachments/missing.png" },
        members,
        size: 48,
      }));
    });
    const img = host.querySelector("img");
    expect(img).not.toBeNull();
    flushSync(() => {
      img!.dispatchEvent(new Event("error"));
    });
    expect(host.querySelector('[data-room-avatar="collage"]')).not.toBeNull();
    expect(host.querySelectorAll("[data-room-avatar-member]")).toHaveLength(3);
  });

  it("renders up to 6 member avatars by default and omits members beyond the 6th", () => {
    const members = Array.from({ length: 10 }, (_, index) => makeMember(index + 1));
    flushSync(() => {
      root.render(createElement(RoomAvatar, {
        group: { name: "Big Team" },
        members,
        size: 64,
      }));
    });
    const collage = host.querySelector('[data-room-avatar="collage"]');
    expect(collage?.getAttribute("data-room-avatar-count")).toBe("6");
    const renderedIds = Array.from(host.querySelectorAll("[data-room-avatar-member]")).map((node) =>
      node.getAttribute("data-room-avatar-member"),
    );
    expect(renderedIds).toEqual(["bot-1", "bot-2", "bot-3", "bot-4", "bot-5", "bot-6"]);
    expect(host.textContent).not.toContain("+4");
  });

  it("falls back to the generic group icon when there are no members and no custom avatar", () => {
    flushSync(() => {
      root.render(createElement(RoomAvatar, {
        group: { name: "Empty" },
        members: [],
        size: 36,
      }));
    });
    expect(host.querySelector('[data-room-avatar="fallback"]')).not.toBeNull();
  });
});

describe("room avatar state sync", () => {
  it("clears a stale custom avatar when the server broadcasts avatarUrl: null", () => {
    const base: Group = {
      id: "g1",
      threadId: "t1",
      name: "Team",
      memberIds: ["b1", "b2"],
      defaultResponder: { kind: "everyone" },
      bulletin: "",
      avatarUrl: "/api/attachments/old.png",
      unread: false,
      createdAt: 1,
      messages: [],
    };
    const next = patchedGroups([base], { id: "g1", avatarUrl: null });
    expect(next[0]?.avatarUrl).toBeUndefined();
    const updated = patchedGroups(next, { id: "g1", avatarUrl: "/api/attachments/new.webp" });
    expect(updated[0]?.avatarUrl).toBe("/api/attachments/new.webp");
  });
});
