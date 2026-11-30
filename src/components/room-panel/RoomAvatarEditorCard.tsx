import { useEffect, useRef, useState, type KeyboardEvent } from "react";
import { ImagePlus, Loader2, RotateCcw, X } from "lucide-react";

import { cn } from "@/lib/cn";
import { imageAttachmentFromFile } from "@/lib/composer-attachments";
import { t } from "@/lib/i18n";
import type { Bot, Group } from "@/state/store";
import { botAvatarUrlFromStoredPath } from "../../../shared/bot-avatar";
import { RoomAvatar, validRoomAvatarUrl } from "../RoomAvatar";

export function RoomAvatarEditorCard({
  group,
  members,
  onChange,
  onClose,
}: {
  group: Group;
  members: readonly Bot[];
  onChange: (avatarUrl: string | null) => void;
  onClose: () => void;
}) {
  const fileRef = useRef<HTMLInputElement>(null);
  const uploadButtonRef = useRef<HTMLButtonElement>(null);
  const [uploading, setUploading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const hasCustomAvatar = Boolean(validRoomAvatarUrl(group.avatarUrl));

  useEffect(() => {
    uploadButtonRef.current?.focus();
  }, []);

  const upload = async (file: File | undefined) => {
    if (!file || uploading) return;
    setUploading(true);
    setError(null);
    try {
      const saved = await imageAttachmentFromFile(file);
      const avatarUrl = saved ? botAvatarUrlFromStoredPath(saved.path) : null;
      if (!avatarUrl) throw new Error(t("room.avatar.uploadUnusable"));
      onChange(avatarUrl);
    } catch (uploadError) {
      setError(uploadError instanceof Error ? uploadError.message : String(uploadError));
    } finally {
      setUploading(false);
      if (fileRef.current) fileRef.current.value = "";
    }
  };

  const resetToDefault = () => {
    if (uploading) return;
    setError(null);
    onChange(null);
  };

  const onKeyDown = (event: KeyboardEvent<HTMLDivElement>) => {
    if (event.key !== "Escape") return;
    event.preventDefault();
    event.stopPropagation();
    onClose();
  };

  return (
    <div
      role="dialog"
      aria-label={t("room.avatar.edit")}
      data-room-avatar-editor=""
      data-look="popover"
      onKeyDown={onKeyDown}
      className="popover-surface absolute inset-x-[-5px] top-[84px] z-30 overflow-hidden rounded-2xl border border-ink/[0.08] bg-menu text-left shadow-2xl shadow-black/50 max-md:inset-x-0"
    >
      <div className="flex items-center justify-between gap-2 border-b border-ink/[0.06] px-3.5 py-2.5">
        <span className="text-[13px] font-medium text-ink">{t("room.avatar.edit")}</span>
        <button
          type="button"
          onClick={onClose}
          aria-label={t("botSettings.simple.close")}
          className="flex size-7 items-center justify-center rounded-full text-ink-secondary transition-colors hover:bg-ink/[0.06] hover:text-ink"
        >
          <X size={14} className="pointer-events-none" />
        </button>
      </div>

      <div className="p-3.5">
        <div className="mb-3 flex items-center gap-3 rounded-xl bg-ink/[0.03] px-3 py-2.5">
          <RoomAvatar group={group} members={members} size={48} />
          <div className="min-w-0 flex-1">
            <div className="truncate text-[13px] font-medium text-ink">
              {hasCustomAvatar ? t("room.avatar.customLabel") : t("room.avatar.defaultLabel")}
            </div>
            <div className="mt-0.5 text-[12px] leading-4 text-ink-secondary">
              {hasCustomAvatar ? t("room.avatar.customHint") : t("room.avatar.defaultHint")}
            </div>
          </div>
        </div>

        <input
          ref={fileRef}
          type="file"
          accept="image/png,image/jpeg,image/gif,image/webp"
          className="sr-only"
          onChange={(event) => void upload(event.target.files?.[0])}
        />

        <button
          ref={uploadButtonRef}
          type="button"
          data-room-avatar-drop=""
          disabled={uploading}
          onClick={() => fileRef.current?.click()}
          onDragOver={(event) => {
            event.preventDefault();
            event.currentTarget.dataset.dragOver = "true";
          }}
          onDragLeave={(event) => {
            delete event.currentTarget.dataset.dragOver;
          }}
          onDrop={(event) => {
            event.preventDefault();
            delete event.currentTarget.dataset.dragOver;
            void upload(event.dataTransfer.files?.[0]);
          }}
          className="grok-avatar-dropzone flex w-full flex-col items-center gap-1.5 rounded-xl border-[1.5px] border-dashed border-ink/15 px-3 py-5 text-center text-[13px] text-ink-secondary transition-colors hover:border-ink/25 hover:text-ink disabled:opacity-50"
        >
          {uploading ? <Loader2 size={22} className="animate-spin" /> : <ImagePlus size={22} />}
          <span>{hasCustomAvatar ? t("room.avatar.changeDrop") : t("botPanel.avatar.drop")}</span>
          <span className="text-[12px] text-ink-tertiary">{t("botPanel.avatar.types")}</span>
        </button>

        {hasCustomAvatar && (
          <button
            type="button"
            data-room-avatar-reset=""
            disabled={uploading}
            onClick={resetToDefault}
            className={cn(
              "mt-2.5 flex w-full items-center justify-center gap-1.5 rounded-xl border border-hairline/70 px-3 py-2 text-[13px] font-medium text-ink-secondary transition-colors",
              "hover:bg-control hover:text-ink disabled:opacity-50",
            )}
          >
            <RotateCcw size={14} aria-hidden="true" />
            <span>{t("room.avatar.useDefault")}</span>
          </button>
        )}

        {error && (
          <p role="alert" className="mt-2.5 text-[12px] leading-4 text-danger">
            {error}
          </p>
        )}
      </div>
    </div>
  );
}
