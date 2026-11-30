import { useEffect, useRef, useState, type PointerEvent as ReactPointerEvent, type WheelEvent as ReactWheelEvent } from "react";
import { createPortal } from "react-dom";
import { Camera, ImagePlus, Loader2, RotateCcw, Shuffle, Sparkles, Trash2, X } from "lucide-react";
import { imageAttachmentFromFile } from "@/lib/composer-attachments";
import { activeLocale, t } from "@/lib/i18n";
import { cn } from "@/lib/cn";
import { GEO_SHAPE_ORDER, geoShapeLabel } from "@/lib/geo-mascot";
import { colorSwatch, MAUS_COLOR_LABEL, MAUS_COLOR_NAMES, type MausColor } from "@/lib/mascot";
import { setNewBotAppearanceAsker, type NewBotAppearanceChoice } from "@/lib/new-bot";
import { imeComposing } from "@/lib/send-key";
import { useStoreSelector } from "@/state/store-select";
import {
  AVATAR_FOCUS_CENTER,
  AVATAR_ZOOM_MAX,
  AVATAR_ZOOM_MIN,
  avatarCropRadius,
  botAvatarUrlFromStoredPath,
  clampAvatarFocus,
  clampAvatarZoom,
  type BotAvatarCrop,
} from "../../shared/bot-avatar";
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

type AvatarMode = "mascot" | "photo";
type PhotoCrop = Exclude<BotAvatarCrop, "mascot">;

const PHOTO_CROPS: readonly PhotoCrop[] = ["circle", "rounded", "square"];
const PHOTO_PREVIEW_SIZE = 96;

function pickStarterLook(existingCount: number): { body: MascotBodyId; color: MausColor } {
  const body = GEO_SHAPE_ORDER[existingCount % GEO_SHAPE_ORDER.length] ?? "cursor";
  const color = DEFAULT_COLORS[existingCount % DEFAULT_COLORS.length] ?? "blue";
  return { body, color };
}

/**
 * Lightweight, Grok-styled quick creation dialog for choosing a new bot's
 * name, original geometric mascot shape + color, or uploading and framing a
 * custom avatar picture before creation.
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
  const [mode, setMode] = useState<AvatarMode>("mascot");
  const [body, setBody] = useState<MascotBodyId>("cursor");
  const [color, setColor] = useState<MausColor>("blue");
  const [customColor, setCustomColor] = useState<string | null>(null);

  // Custom uploaded avatar state
  const [avatarUrl, setAvatarUrl] = useState<string | null>(null);
  const [avatarCrop, setAvatarCrop] = useState<PhotoCrop>("circle");
  const [avatarZoom, setAvatarZoom] = useState(AVATAR_ZOOM_MIN);
  const [avatarFocusX, setAvatarFocusX] = useState(AVATAR_FOCUS_CENTER);
  const [avatarFocusY, setAvatarFocusY] = useState(AVATAR_FOCUS_CENTER);
  const [uploading, setUploading] = useState(false);
  const [uploadError, setUploadError] = useState<string | null>(null);
  const [dragOver, setDragOver] = useState(false);

  const inputRef = useRef<HTMLInputElement>(null);
  const colorInputRef = useRef<HTMLInputElement>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const previewRef = useRef<CursorAvatarHandle>(null);
  const frameDragRef = useRef<{ x: number; y: number; focusX: number; focusY: number; pointer: number } | null>(null);

  useEffect(() => {
    setNewBotAppearanceAsker((suggestedName) => new Promise((resolve) => {
      const starter = pickStarterLook(botsCountRef.current);
      setName("");
      setMode("mascot");
      setBody(starter.body);
      setColor(starter.color);
      setCustomColor(null);
      setAvatarUrl(null);
      setAvatarCrop("circle");
      setAvatarZoom(AVATAR_ZOOM_MIN);
      setAvatarFocusX(AVATAR_FOCUS_CENTER);
      setAvatarFocusY(AVATAR_FOCUS_CENTER);
      setUploading(false);
      setUploadError(null);
      setDragOver(false);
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
  const usesPhoto = mode === "photo" && Boolean(avatarUrl);
  const framed =
    avatarZoom !== AVATAR_ZOOM_MIN ||
    avatarFocusX !== AVATAR_FOCUS_CENTER ||
    avatarFocusY !== AVATAR_FOCUS_CENTER;

  const close = (choice: NewBotAppearanceChoice | null) => {
    const { resolve } = pending;
    setPending(null);
    resolve(choice);
  };

  const handleUploadFile = async (file: File | undefined) => {
    if (!file || uploading) return;
    setUploading(true);
    setUploadError(null);
    try {
      const saved = await imageAttachmentFromFile(file);
      const storedUrl = saved ? botAvatarUrlFromStoredPath(saved.path) : null;
      if (!storedUrl) throw new Error(t("botIdentity.uploadUnusable"));
      setAvatarUrl(storedUrl);
      setAvatarZoom(AVATAR_ZOOM_MIN);
      setAvatarFocusX(AVATAR_FOCUS_CENTER);
      setAvatarFocusY(AVATAR_FOCUS_CENTER);
      setMode("photo");
    } catch (error) {
      setUploadError(error instanceof Error ? error.message : String(error));
    } finally {
      setUploading(false);
      if (fileInputRef.current) fileInputRef.current.value = "";
    }
  };

  const resetFraming = () => {
    setAvatarZoom(AVATAR_ZOOM_MIN);
    setAvatarFocusX(AVATAR_FOCUS_CENTER);
    setAvatarFocusY(AVATAR_FOCUS_CENTER);
  };

  const clearPhoto = () => {
    setAvatarUrl(null);
    setUploadError(null);
    resetFraming();
    setMode("mascot");
  };

  const onFramePointerDown = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (uploading || event.button !== 0) return;
    event.currentTarget.setPointerCapture(event.pointerId);
    frameDragRef.current = {
      x: event.clientX,
      y: event.clientY,
      focusX: avatarFocusX,
      focusY: avatarFocusY,
      pointer: event.pointerId,
    };
  };

  const onFramePointerMove = (event: ReactPointerEvent<HTMLDivElement>) => {
    const start = frameDragRef.current;
    if (!start || event.pointerId !== start.pointer) return;
    setAvatarFocusX(clampAvatarFocus(start.focusX - (event.clientX - start.x) / PHOTO_PREVIEW_SIZE / avatarZoom));
    setAvatarFocusY(clampAvatarFocus(start.focusY - (event.clientY - start.y) / PHOTO_PREVIEW_SIZE / avatarZoom));
  };

  const endFrameDrag = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (frameDragRef.current?.pointer === event.pointerId) frameDragRef.current = null;
  };

  const onFrameWheel = (event: ReactWheelEvent<HTMLDivElement>) => {
    if (uploading || event.deltaY === 0) return;
    event.preventDefault();
    setAvatarZoom((prev) => clampAvatarZoom(prev + (event.deltaY < 0 ? 0.08 : -0.08)));
  };

  const submit = () => {
    if (uploading) return;
    const trimmed = name.trim();
    close({
      ...(trimmed ? { name: trimmed } : {}),
      mascotBody: body,
      color,
      mascotBodyColor: customColor,
      ...(usesPhoto && avatarUrl
        ? {
            avatarUrl,
            avatarCrop,
            avatarZoom,
            avatarFocusX,
            avatarFocusY,
          }
        : {
            avatarUrl: null,
            avatarCrop: "mascot",
          }),
    });
  };

  const randomize = () => {
    const nextBody = GEO_SHAPE_ORDER[Math.floor(Math.random() * GEO_SHAPE_ORDER.length)] ?? "cursor";
    const nextColor = MAUS_COLOR_NAMES[Math.floor(Math.random() * MAUS_COLOR_NAMES.length)] ?? "blue";
    setMode("mascot");
    setBody(nextBody);
    setColor(nextColor);
    setCustomColor(null);
    previewRef.current?.spin(360);
  };

  const cropLabel = (crop: PhotoCrop) => {
    if (crop === "circle") return t("botPanel.avatar.circle");
    if (crop === "rounded") return t("botPanel.avatar.rounded");
    return t("botPanel.avatar.square");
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
        className="grok-newbot-card max-h-[calc(100dvh-32px)] w-full max-w-[468px] overflow-y-auto rounded-[22px] border border-hairline/40 bg-panel text-ink shadow-2xl"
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
        <input
          ref={fileInputRef}
          type="file"
          data-quick-avatar-file=""
          accept="image/png,image/jpeg,image/gif,image/webp"
          className="sr-only"
          onChange={(event) => void handleUploadFile(event.target.files?.[0])}
        />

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
          {/* Live avatar preview (geometric mascot or framed uploaded photo) */}
          <div className="flex flex-col items-center gap-2.5 rounded-2xl bg-card/75 px-4 py-4 ring-[0.5px] ring-inset ring-ink/[0.06]">
            {usesPhoto && avatarUrl ? (
              <div className="relative">
                <div
                  data-quick-avatar-preview="photo"
                  title={t("botIdentity.framing.hint")}
                  onPointerDown={onFramePointerDown}
                  onPointerMove={onFramePointerMove}
                  onPointerUp={endFrameDrag}
                  onPointerCancel={endFrameDrag}
                  onWheel={onFrameWheel}
                  className="cursor-grab touch-none overflow-hidden bg-raised shadow-md ring-2 ring-ink/10 active:cursor-grabbing"
                  style={{
                    width: PHOTO_PREVIEW_SIZE,
                    height: PHOTO_PREVIEW_SIZE,
                    borderRadius: avatarCropRadius(avatarCrop),
                  }}
                >
                  <img
                    src={avatarUrl}
                    alt={name.trim() || pending.suggestedName || (isZh ? "自定义头像预览" : "Avatar preview")}
                    draggable={false}
                    className="block size-full max-w-none object-cover"
                    style={{
                      width: PHOTO_PREVIEW_SIZE,
                      height: PHOTO_PREVIEW_SIZE,
                      objectPosition: `${avatarFocusX * 100}% ${avatarFocusY * 100}%`,
                      transform: avatarZoom === 1 ? undefined : `scale(${avatarZoom})`,
                      transformOrigin: `${avatarFocusX * 100}% ${avatarFocusY * 100}%`,
                    }}
                  />
                </div>
                <button
                  type="button"
                  onClick={() => fileInputRef.current?.click()}
                  disabled={uploading}
                  title={isZh ? "更换图片" : t("settings.profile.avatar.change")}
                  aria-label={isZh ? "更换图片" : t("settings.profile.avatar.change")}
                  className="grok-avatar-cam-badge absolute -bottom-1 -right-1 flex size-7 items-center justify-center rounded-full border border-panel bg-ink text-panel shadow-sm transition-transform hover:scale-105 disabled:opacity-50"
                >
                  {uploading ? <Loader2 size={13} className="animate-spin" /> : <Camera size={13} />}
                </button>
              </div>
            ) : (
              <div className="relative">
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
                <button
                  type="button"
                  data-quick-avatar-camera=""
                  onClick={() => fileInputRef.current?.click()}
                  disabled={uploading}
                  title={isZh ? "上传自定义头像" : t("botIdentity.uploadImage")}
                  aria-label={isZh ? "上传自定义头像" : t("botIdentity.uploadImage")}
                  className="grok-avatar-cam-badge absolute bottom-0 right-0 flex size-7 items-center justify-center rounded-full border border-panel bg-raised text-ink shadow-sm transition-transform hover:scale-105 hover:bg-raised-hover disabled:opacity-50"
                >
                  {uploading ? <Loader2 size={13} className="animate-spin" /> : <Camera size={13} />}
                </button>
              </div>
            )}

            <div className="flex flex-wrap items-center justify-center gap-2 text-[12px] text-ink-secondary">
              <span className="font-medium text-ink">{name.trim() || pending.suggestedName || (isZh ? "新成员" : "New bot")}</span>
              <span aria-hidden="true" className="text-ink-tertiary">·</span>
              <span>{usesPhoto ? (isZh ? `自定义头像（${cropLabel(avatarCrop)}）` : `Photo (${cropLabel(avatarCrop)})`) : geoShapeLabel(body, locale)}</span>
              {mode === "mascot" && (
                <button
                  type="button"
                  onClick={randomize}
                  className="ms-1 inline-flex items-center gap-1 rounded-full bg-control px-2 py-0.5 text-[11px] font-medium text-ink-secondary transition-colors hover:bg-raised-hover hover:text-ink"
                >
                  <Shuffle size={11} aria-hidden="true" />
                  {isZh ? "随机搭配" : "Shuffle"}
                </button>
              )}
            </div>

            {/* Mode switcher: Geometric mascot vs Uploaded photo */}
            <div
              role="tablist"
              aria-label={isZh ? "头像方式" : "Avatar mode"}
              className="mt-0.5 inline-flex rounded-full bg-inset p-0.5 ring-[0.5px] ring-inset ring-ink/[0.06]"
            >
              <button
                type="button"
                role="tab"
                data-quick-avatar-mode="mascot"
                aria-selected={mode === "mascot"}
                onClick={() => setMode("mascot")}
                className={cn(
                  "rounded-full px-3.5 py-1 text-[12px] font-medium transition-colors",
                  mode === "mascot" ? "bg-panel text-ink shadow-xs" : "text-ink-secondary hover:text-ink",
                )}
              >
                {isZh ? "几何形象" : t("botPanel.avatar.tabBot")}
              </button>
              <button
                type="button"
                role="tab"
                data-quick-avatar-mode="photo"
                aria-selected={mode === "photo"}
                onClick={() => setMode("photo")}
                className={cn(
                  "inline-flex items-center gap-1 rounded-full px-3.5 py-1 text-[12px] font-medium transition-colors",
                  mode === "photo" ? "bg-panel text-ink shadow-xs" : "text-ink-secondary hover:text-ink",
                )}
              >
                <ImagePlus size={12} aria-hidden="true" />
                {isZh ? "上传头像" : t("botPanel.avatar.tabUpload")}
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

          {mode === "mascot" ? (
            /* Shape picker (10 original geometric blob shapes) */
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
          ) : (
            /* Custom photo upload, crop shape, and zoom framing */
            <div className="space-y-3" data-quick-avatar-upload-panel="">
              <button
                type="button"
                data-quick-avatar-dropzone=""
                disabled={uploading}
                onClick={() => fileInputRef.current?.click()}
                onDragOver={(event) => {
                  event.preventDefault();
                  setDragOver(true);
                }}
                onDragLeave={() => setDragOver(false)}
                onDrop={(event) => {
                  event.preventDefault();
                  setDragOver(false);
                  void handleUploadFile(event.dataTransfer.files?.[0]);
                }}
                className={cn(
                  "flex w-full flex-col items-center justify-center gap-1 rounded-2xl border-[1.5px] border-dashed px-4 text-center transition-colors disabled:opacity-50",
                  avatarUrl ? "py-3" : "py-6",
                  dragOver
                    ? "border-accent bg-accent/10 text-ink"
                    : "border-ink/15 bg-card/45 text-ink-secondary hover:border-ink/30 hover:bg-card/75 hover:text-ink",
                )}
              >
                {uploading ? <Loader2 size={20} className="animate-spin text-accent" /> : <ImagePlus size={20} />}
                <span className="text-[13px] font-medium">
                  {uploading
                    ? (isZh ? "正在上传头像…" : t("settings.profile.avatar.uploading"))
                    : avatarUrl
                      ? (isZh ? "点击或拖入新图片以更换头像" : "Drop a new picture or click to replace")
                      : t("botPanel.avatar.drop")}
                </span>
                <span className="text-[11.5px] text-ink-tertiary">{t("botPanel.avatar.types")}</span>
              </button>

              {avatarUrl && (
                <div className="space-y-3 rounded-2xl bg-card/55 px-3.5 py-3 ring-[0.5px] ring-inset ring-ink/[0.06]">
                  {/* Crop shape selector */}
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-[12px] font-medium text-ink-secondary">{t("botPanel.avatar.shape")}</span>
                    <div className="inline-flex items-center gap-1">
                      <div className="inline-flex rounded-lg bg-inset p-0.5">
                        {PHOTO_CROPS.map((candidate) => (
                          <button
                            key={candidate}
                            type="button"
                            data-quick-avatar-crop={candidate}
                            aria-pressed={avatarCrop === candidate}
                            onClick={() => setAvatarCrop(candidate)}
                            className={cn(
                              "rounded-md px-2.5 py-1 text-[12px] font-medium transition-colors",
                              avatarCrop === candidate ? "bg-panel text-ink shadow-xs" : "text-ink-secondary hover:text-ink",
                            )}
                          >
                            {cropLabel(candidate)}
                          </button>
                        ))}
                      </div>
                      <button
                        type="button"
                        onClick={clearPhoto}
                        disabled={uploading}
                        title={t("botPanel.avatar.remove")}
                        aria-label={t("botIdentity.removeAvatar")}
                        className="flex size-7 items-center justify-center rounded-lg text-ink-secondary transition-colors hover:bg-control hover:text-danger disabled:opacity-50"
                      >
                        <Trash2 size={13} />
                      </button>
                    </div>
                  </div>

                  {/* Zoom slider + framing hint */}
                  <div>
                    <div className="mb-1 flex items-center justify-between text-[12px]">
                      <span className="text-ink-secondary">{t("settings.profile.avatar.zoom")}</span>
                      <div className="flex items-center gap-2">
                        <span className="tabular-nums text-ink-secondary">{Math.round(avatarZoom * 100)}%</span>
                        {framed && (
                          <button
                            type="button"
                            onClick={resetFraming}
                            className="inline-flex items-center gap-1 rounded-md px-1.5 py-0.5 text-[11px] text-ink-secondary hover:bg-control hover:text-ink"
                          >
                            <RotateCcw size={10} />
                            {t("botIdentity.framing.reset")}
                          </button>
                        )}
                      </div>
                    </div>
                    <input
                      type="range"
                      min={AVATAR_ZOOM_MIN}
                      max={AVATAR_ZOOM_MAX}
                      step={0.01}
                      value={avatarZoom}
                      aria-label={t("botIdentity.framing.zoom")}
                      onChange={(event) => setAvatarZoom(clampAvatarZoom(Number(event.target.value)))}
                      className="w-full accent-accent"
                    />
                    <p className="mt-1 text-[11.5px] text-ink-tertiary">{t("botIdentity.framing.hint")}</p>
                  </div>
                </div>
              )}

              {uploadError && (
                <div role="alert" className="rounded-xl bg-danger/10 px-3 py-2 text-[12px] text-danger">
                  {uploadError}
                </div>
              )}
            </div>
          )}

          {/* Color picker (12 curated colors + custom swatch; also sets group bubble identity accent when using a photo) */}
          <div>
            <div className="mb-2 flex items-center justify-between text-[12px]">
              <span className="font-medium text-ink-secondary">
                {mode === "photo" ? (isZh ? "群聊身份色" : "Accent color") : (isZh ? "主题配色" : "Color")}
              </span>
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
            disabled={uploading}
            data-quick-new-bot-submit=""
            className="ui-button-primary rounded-xl bg-accent px-5 py-2 text-[13px] font-medium text-white transition-all hover:brightness-110 active:scale-[0.98] disabled:opacity-50"
          >
            {t("newBot.create")}
          </button>
        </div>
      </form>
    </div>,
    document.body,
  );
}
