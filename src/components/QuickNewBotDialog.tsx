import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { Shuffle, Sparkles, X } from "lucide-react";
import { activeLocale, t } from "@/lib/i18n";
import { cn } from "@/lib/cn";
import { GEO_SHAPE_ORDER, geoShapeLabel } from "@/lib/geo-mascot";
import { colorSwatch, MAUS_COLOR_LABEL, MAUS_COLOR_NAMES, type MausColor } from "@/lib/mascot";
import { setNewBotAppearanceAsker, type NewBotAppearanceChoice } from "@/lib/new-bot";
import { imeComposing } from "@/lib/send-key";
import { useStoreSelector } from "@/state/store-select";
import { BOT_PROFILE_LIMITS } from "../../shared/bot-profile";
import type { MascotBodyId } from "../../shared/mascot-bodies";
import { GeoMascotAvatar } from "./GeoMascotAvatar";
import type { CursorAvatarHandle } from "./CursorAvatar";

const DEFAULT_COLORS: readonly MausColor[] = [
  "blue",
  "purple",
  "teal",
  "coral",
  "green",
  "orange",
  "pink",
  "cyan",
  "yellow",
  "red",
  "silver",
  "chrome",
];

function pickStarterLook(existingCount: number): { body: MascotBodyId; color: MausColor } {
  const body = GEO_SHAPE_ORDER[existingCount % GEO_SHAPE_ORDER.length] ?? "cursor";
  const color = DEFAULT_COLORS[existingCount % DEFAULT_COLORS.length] ?? "blue";
  return { body, color };
}

/**
 * Lightweight, Grok-styled quick creation dialog for choosing a new bot's
 * name, original geometric mascot shape, and color before creation.
 *
 * Hooks into `setNewBotAppearanceAsker` when mounted in the live app, leaving
 * unit tests that call `makeNewBot` directly unaffected.
 */
export function QuickNewBotHost() {
  const botsCount = useStoreSelector((s) => s.bots.length);
  const botsCountRef = useRef(botsCount);
  botsCountRef.current = botsCount;

  const [pending, setPending] = useState<{
    resolve: (choice: NewBotAppearanceChoice | null) => void;
    suggestedName?: string;
  } | null>(null);
  const [name, setName] = useState("");
  const [body, setBody] = useState<MascotBodyId>("cursor");
  const [color, setColor] = useState<MausColor>("blue");
  const [customColor, setCustomColor] = useState<string | null>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const colorInputRef = useRef<HTMLInputElement>(null);
  const previewRef = useRef<CursorAvatarHandle>(null);

  useEffect(() => {
    setNewBotAppearanceAsker((suggestedName) => new Promise((resolve) => {
      const starter = pickStarterLook(botsCountRef.current);
      setName("");
      setBody(starter.body);
      setColor(starter.color);
      setCustomColor(null);
      setPending({ resolve, suggestedName });
    }));
    return () => setNewBotAppearanceAsker(null);
  }, []);

  const open = pending !== null;
  useEffect(() => {
    if (!open) return;
    const opener = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const frame = requestAnimationFrame(() => inputRef.current?.focus());
    return () => {
      cancelAnimationFrame(frame);
      if (opener?.isConnected) opener.focus();
    };
  }, [open]);

  if (!pending) return null;

  const locale = activeLocale();
  const isZh = locale.toLowerCase().startsWith("zh");
  const close = (choice: NewBotAppearanceChoice | null) => {
    const { resolve } = pending;
    setPending(null);
    resolve(choice);
  };

  const submit = () => {
    const trimmed = name.trim();
    close({
      ...(trimmed ? { name: trimmed } : {}),
      mascotBody: body,
      color,
      mascotBodyColor: customColor,
    });
  };

  const randomize = () => {
    const nextBody = GEO_SHAPE_ORDER[Math.floor(Math.random() * GEO_SHAPE_ORDER.length)] ?? "cursor";
    const nextColor = MAUS_COLOR_NAMES[Math.floor(Math.random() * MAUS_COLOR_NAMES.length)] ?? "blue";
    setBody(nextBody);
    setColor(nextColor);
    setCustomColor(null);
    previewRef.current?.spin(360);
  };

  return createPortal(
    <div
      data-quick-new-bot-backdrop=""
      className="grok-newbot-backdrop fixed inset-0 z-[72] flex items-center justify-center bg-black/45 p-4"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) close(null);
      }}
    >
      <form
        data-quick-new-bot=""
        role="dialog"
        aria-modal="true"
        aria-labelledby="quick-new-bot-title"
        className="grok-newbot-card w-full max-w-[460px] overflow-hidden rounded-[22px] border border-hairline/40 bg-panel text-ink shadow-2xl"
        onSubmit={(event) => {
          event.preventDefault();
          submit();
        }}
        onKeyDown={(event) => {
          if (imeComposing(event.nativeEvent)) {
            event.stopPropagation();
            return;
          }
          if (event.key === "Escape") {
            event.preventDefault();
            event.stopPropagation();
            close(null);
          }
        }}
      >
        {/* Header */}
        <div className="flex items-center justify-between border-b border-edge px-5 py-3.5">
          <div className="flex items-center gap-2">
            <Sparkles size={16} className="text-accent" aria-hidden="true" />
            <h2 id="quick-new-bot-title" className="text-[16px] font-semibold tracking-[-0.01em] text-ink">
              {isZh ? "新建机器人" : t("sidebar.newBotSimple")}
            </h2>
          </div>
          <button
            type="button"
            onClick={() => close(null)}
            aria-label={t("common.close")}
            className="flex size-7 items-center justify-center rounded-full text-ink-tertiary transition-colors hover:bg-ink/[0.06] hover:text-ink"
          >
            <X size={15} aria-hidden="true" />
          </button>
        </div>

        <div className="space-y-4 px-5 py-4">
          {/* Live geometric mascot preview */}
          <div className="flex flex-col items-center gap-2 rounded-2xl bg-card/75 px-4 py-4 ring-[0.5px] ring-inset ring-ink/[0.06]">
            <button
              type="button"
              onClick={() => previewRef.current?.spin(380)}
              title={isZh ? "点一下互动" : "Tap to bounce"}
              className="flex items-center justify-center rounded-full p-1 transition-transform active:scale-95"
            >
              <GeoMascotAvatar
                ref={previewRef}
                color={color}
                bodyId={body}
                bodyColor={customColor}
                size={76}
                state="happy"
                animated
                trackPointer
              />
            </button>
            <div className="flex items-center gap-2 text-[12px] text-ink-secondary">
              <span className="font-medium text-ink">{name.trim() || pending.suggestedName || (isZh ? "新成员" : "New bot")}</span>
              <span aria-hidden="true" className="text-ink-tertiary">·</span>
              <span>{geoShapeLabel(body, locale)}</span>
              <button
                type="button"
                onClick={randomize}
                className="ms-1 inline-flex items-center gap-1 rounded-full bg-control px-2 py-0.5 text-[11px] font-medium text-ink-secondary transition-colors hover:bg-raised-hover hover:text-ink"
              >
                <Shuffle size={11} aria-hidden="true" />
                {isZh ? "随机搭配" : "Shuffle"}
              </button>
            </div>
          </div>

          {/* Name input */}
          <label className="block">
            <span className="mb-1.5 block text-[12px] font-medium text-ink-secondary">
              {isZh ? "名称" : t("botSettings.simple.name")}
            </span>
            <input
              ref={inputRef}
              type="text"
              data-quick-new-bot-name=""
              value={name}
              maxLength={BOT_PROFILE_LIMITS.name}
              placeholder={pending.suggestedName
                ? (isZh ? `留空则使用默认名称（${pending.suggestedName}）` : `Leave blank for ${pending.suggestedName}`)
                : (isZh ? "输入机器人名称，例如：代码搭档" : "Name your bot")}
              onChange={(event) => setName(event.target.value)}
              className="w-full rounded-xl border border-hairline/40 bg-inset px-3.5 py-2 text-[14px] text-ink placeholder:text-ink-tertiary focus:border-accent focus:outline-none focus:ring-2 focus:ring-accent/20"
            />
          </label>

          {/* Shape picker (10 original geometric blob shapes) */}
          <div>
            <div className="mb-2 flex items-center justify-between text-[12px]">
              <span className="font-medium text-ink-secondary">{isZh ? "几何形象" : "Shape"}</span>
              <span className="text-ink-tertiary">{geoShapeLabel(body, locale)}</span>
            </div>
            <div className="grid grid-cols-5 gap-1.5" role="radiogroup" aria-label={isZh ? "选择几何形象" : "Choose shape"}>
              {GEO_SHAPE_ORDER.map((id) => {
                const selected = body === id;
                const shapeName = geoShapeLabel(id, locale);
                return (
                  <button
                    key={id}
                    type="button"
                    role="radio"
                    aria-checked={selected}
                    data-quick-shape={id}
                    title={shapeName}
                    onClick={() => {
                      setBody(id);
                      previewRef.current?.blink();
                    }}
                    className={cn(
                      "flex flex-col items-center justify-center gap-1 rounded-xl px-1 py-2 transition-all",
                      selected
                        ? "bg-card text-ink ring-[1.5px] ring-accent shadow-sm"
                        : "text-ink-secondary hover:bg-ink/[0.05] hover:text-ink",
                    )}
                  >
                    <GeoMascotAvatar
                      color={color}
                      bodyId={id}
                      bodyColor={customColor}
                      size={30}
                      animated={false}
                      trackPointer={false}
                    />
                    <span className="max-w-full truncate text-[11px] leading-tight">{shapeName}</span>
                  </button>
                );
              })}
            </div>
          </div>

          {/* Color picker (12 curated colors + custom swatch) */}
          <div>
            <div className="mb-2 flex items-center justify-between text-[12px]">
              <span className="font-medium text-ink-secondary">{isZh ? "主题配色" : "Color"}</span>
              <span className="text-ink-tertiary">
                {customColor ? customColor.toUpperCase() : t(MAUS_COLOR_LABEL[color])}
              </span>
            </div>
            <div className="flex flex-wrap items-center justify-between gap-1.5" role="radiogroup" aria-label={isZh ? "选择颜色" : "Choose color"}>
              {MAUS_COLOR_NAMES.map((candidate) => {
                const selected = !customColor && color === candidate;
                return (
                  <button
                    key={candidate}
                    type="button"
                    role="radio"
                    aria-checked={selected}
                    data-quick-color={candidate}
                    title={t(MAUS_COLOR_LABEL[candidate])}
                    aria-label={t(MAUS_COLOR_LABEL[candidate])}
                    onClick={() => {
                      setColor(candidate);
                      setCustomColor(null);
                      previewRef.current?.blink();
                    }}
                    className={cn(
                      "size-[25px] rounded-full transition-transform hover:scale-110",
                      selected && "ring-2 ring-ink ring-offset-2 ring-offset-panel",
                    )}
                    style={{ background: colorSwatch(candidate) }}
                  />
                );
              })}
              <input
                ref={colorInputRef}
                type="color"
                value={customColor ?? "#6366f1"}
                aria-label={isZh ? "自定义颜色" : "Custom color"}
                onChange={(event) => setCustomColor(event.target.value.toLowerCase())}
                className="sr-only"
              />
              <button
                type="button"
                data-quick-color-custom=""
                title={isZh ? "自定义颜色" : "Custom color"}
                aria-label={isZh ? "自定义颜色" : "Custom color"}
                onClick={() => colorInputRef.current?.click()}
                className={cn(
                  "flex size-[25px] items-center justify-center rounded-full border border-hairline/50 transition-transform hover:scale-110",
                  customColor && "ring-2 ring-ink ring-offset-2 ring-offset-panel",
                )}
                style={{
                  background: customColor ?? "conic-gradient(from 0deg, #ef4444, #f59e0b, #10b981, #3b82f6, #8b5cf6, #ec4899, #ef4444)",
                }}
              >
                <span className="size-2.5 rounded-full bg-panel/90" />
              </button>
            </div>
          </div>
        </div>

        {/* Footer actions */}
        <div className="flex items-center justify-end gap-2 border-t border-edge px-5 py-3.5">
          <button
            type="button"
            onClick={() => close(null)}
            className="rounded-xl px-4 py-2 text-[13px] font-medium text-ink-secondary transition-colors hover:bg-ink/[0.06] hover:text-ink"
          >
            {t("common.cancel")}
          </button>
          <button
            type="submit"
            data-quick-new-bot-submit=""
            className="ui-button-primary rounded-xl bg-accent px-5 py-2 text-[13px] font-medium text-white transition-all hover:brightness-110 active:scale-[0.98]"
          >
            {t("newBot.create")}
          </button>
        </div>
      </form>
    </div>,
    document.body,
  );
}
