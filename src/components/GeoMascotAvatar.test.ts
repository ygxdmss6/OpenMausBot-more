import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { afterEach, describe, expect, it, vi } from "vitest";
import { GEO_MASCOT_SHAPES, GEO_SHAPE_ORDER, geoShapeLabel } from "@/lib/geo-mascot";
import { makeNewBot, setNewBotAppearanceAsker } from "@/lib/new-bot";
import type { Action, Bot } from "@/state/store";
import { GeoMascotAvatar } from "./GeoMascotAvatar";

afterEach(() => {
  setNewBotAppearanceAsker(null);
});

describe("GeoMascotAvatar", () => {
  it("renders all 10 original geometric blob shapes with distinct SVG silhouettes", () => {
    const paths = new Set<string>();
    for (const id of GEO_SHAPE_ORDER) {
      const markup = renderToStaticMarkup(
        createElement(GeoMascotAvatar, { color: "blue", bodyId: id, animated: false }),
      );
      expect(markup).toContain(`data-geo-shape="${id}"`);
      expect(markup).toContain(GEO_MASCOT_SHAPES[id].path);
      paths.add(GEO_MASCOT_SHAPES[id].path);
    }
    expect(paths.size).toBe(10);
  });

  it("shows ambient working halo and distinct spin-thinking vs working motion modes", () => {
    const thinking = renderToStaticMarkup(
      createElement(GeoMascotAvatar, { color: "purple", bodyId: "squircle", state: "thinking", animated: true }),
    );
    expect(thinking).toContain('data-geo-working="true"');
    expect(thinking).toContain('data-geo-motion-mode="thinking"');
    expect(thinking).toContain("geo-mascot-spin-group");
    expect(thinking).toContain("geo-mascot-halo");

    const working = renderToStaticMarkup(
      createElement(GeoMascotAvatar, { color: "purple", bodyId: "squircle", state: "working", animated: true }),
    );
    expect(working).toContain('data-geo-working="true"');
    expect(working).toContain('data-geo-motion-mode="working"');
    expect(working).toContain("geo-mascot-halo");

    const idle = renderToStaticMarkup(
      createElement(GeoMascotAvatar, { color: "purple", bodyId: "squircle", state: "idle", animated: false }),
    );
    expect(idle).not.toContain('data-geo-working="true"');
    expect(idle).not.toContain("data-geo-motion-mode=");
    expect(idle).not.toContain("geo-mascot-halo");
    // Blink CSS transform must sit on an inner group without an inline SVG transform attribute
    expect(idle).toContain('<g class="geo-mascot-eyes">');
  });

  it("provides clear Simplified Chinese names for every geometric shape", () => {
    expect(geoShapeLabel("cursor", "zh")).toBe("云朵团");
    expect(geoShapeLabel("squircle", "zh")).toBe("圆方核");
    expect(geoShapeLabel("star", "zh")).toBe("五瓣花");
  });
});

describe("Quick new-bot appearance hook", () => {
  it("applies chosen name, shape, and color without altering server schema", async () => {
    setNewBotAppearanceAsker(async () => ({
      name: "代码搭档",
      mascotBody: "hexagon",
      color: "purple",
      mascotBodyColor: null,
    }));
    const patches: Record<string, unknown>[] = [];
    let createdBot: Bot | null = null;
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = JSON.parse(String(init?.body ?? "{}"));
      if (path === "/api/bot-defaults") {
        return {
          defaults: { profile: {}, memory: {}, skills: [], routines: [] },
          modelSelection: { instanceId: "codex", model: "gpt-6.1-sol" },
          suggestedName: "Momo",
        };
      }
      if (path === "/api/bots" && method === "POST") {
        createdBot = {
          id: "bot-1",
          threadId: "t-1",
          name: body.name,
          title: "",
          description: "",
          soul: "",
          color: "green",
          notifications: true,
          unread: false,
          messages: [],
          modelSelection: body.modelSelection ?? { instanceId: "", model: "" },
        } as Bot;
        return { bot: createdBot };
      }
      if (path === "/api/bots/bot-1" && method === "PATCH") {
        patches.push(body);
        createdBot = { ...createdBot!, ...body };
        return { bot: createdBot };
      }
      return {};
    });
    const dispatch = vi.fn<(action: Action) => void>();
    await makeNewBot({ type: "newBot" }, [], dispatch, false, request as never);
    expect(createdBot).toMatchObject({ name: "代码搭档", mascotBody: "hexagon", color: "purple" });
    expect(patches.some((p) => p.mascotBody === "hexagon" && p.color === "purple")).toBe(true);
  });

  it("applies uploaded custom avatar picture, crop, zoom, and focus when chosen during quick creation", async () => {
    setNewBotAppearanceAsker(async () => ({
      name: "摄影师",
      mascotBody: "cursor",
      color: "coral",
      mascotBodyColor: null,
      avatarUrl: "/api/attachments/portrait.png",
      avatarCrop: "circle",
      avatarZoom: 1.45,
      avatarFocusX: 0.4,
      avatarFocusY: 0.3,
    }));
    const patches: Record<string, unknown>[] = [];
    let createdBot: Bot | null = null;
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = JSON.parse(String(init?.body ?? "{}"));
      if (path === "/api/bot-defaults") {
        return {
          defaults: { profile: {}, memory: {}, skills: [], routines: [] },
          modelSelection: { instanceId: "codex", model: "gpt-6.1-sol" },
          suggestedName: "Momo",
        };
      }
      if (path === "/api/bots" && method === "POST") {
        createdBot = {
          id: "bot-2",
          threadId: "t-2",
          name: body.name,
          title: "",
          description: "",
          soul: "",
          color: "green",
          notifications: true,
          unread: false,
          messages: [],
          modelSelection: body.modelSelection ?? { instanceId: "", model: "" },
        } as Bot;
        return { bot: createdBot };
      }
      if (path === "/api/bots/bot-2" && method === "PATCH") {
        patches.push(body);
        createdBot = { ...createdBot!, ...body };
        return { bot: createdBot };
      }
      return {};
    });
    const dispatch = vi.fn<(action: Action) => void>();
    await makeNewBot({ type: "newBot" }, [], dispatch, false, request as never);
    expect(createdBot).toMatchObject({
      name: "摄影师",
      color: "coral",
      avatarUrl: "/api/attachments/portrait.png",
      avatarCrop: "circle",
      avatarZoom: 1.45,
      avatarFocusX: 0.4,
      avatarFocusY: 0.3,
    });
    expect(patches.some((p) => p.avatarUrl === "/api/attachments/portrait.png" && p.avatarCrop === "circle")).toBe(true);
  });
});
