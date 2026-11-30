import { useEffect, useMemo, useRef, useState } from "react";
import { ImagePlus, Loader2, RotateCcw } from "lucide-react";
import { track } from "@/lib/analytics";
import { imageAttachmentFromFile } from "@/lib/composer-attachments";
import { jevRoomRoutingOn } from "@/lib/group-routing";
import { useStore } from "@/state/store";
import { useModalDialog } from "@/hooks/use-modal-dialog";
import { t } from "@/lib/i18n";
import { botAvatarUrlFromStoredPath } from "../../shared/bot-avatar";
import { newRoomName, newRoomResponder } from "../../shared/new-room";
import { BotPickerList } from "./BotPickerList";
import { RoomAvatar } from "./RoomAvatar";

/** Sidebar → New group chat: pick the bots and start chatting. */
export function NewRoomPanel({ onClose }: { onClose: () => void }) {
  const { state, dispatch } = useStore();
  const [picked, setPicked] = useState<Set<string>>(new Set());
  const [avatarUrl, setAvatarUrl] = useState<string | null>(null);
  const [uploading, setUploading] = useState(false);
  const [uploadError, setUploadError] = useState<string | null>(null);
  const dialogRef = useRef<HTMLDivElement>(null);
  const bots = state.bots.filter((b) => !b.hidden);
  const pickedMembers = useMemo(
    () => [...picked].flatMap((id) => bots.filter((bot) => bot.id === id)),
    [picked, bots],
  );
  useModalDialog(dialogRef, onClose);
  useEffect(() => dialogRef.current?.querySelector<HTMLButtonElement>("button[role=checkbox]")?.focus(), []);
  const toggle = (id: string) =>
    setPicked((prev) => {
      const next = new Set(prev);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });
  const uploadAvatar = async (file: File | undefined) => {
    if (!file || uploading) return;
    setUploading(true);
    setUploadError(null);
    try {
      const saved = await imageAttachmentFromFile(file);
      const nextUrl = saved ? botAvatarUrlFromStoredPath(saved.path) : null;
      if (!nextUrl) throw new Error(t("room.avatar.uploadUnusable"));
      setAvatarUrl(nextUrl);
    } catch (error) {
      setUploadError(error instanceof Error ? error.message : String(error));
    } finally {
      setUploading(false);
    }
  };
  const pickAvatarFile = () => {
    if (uploading) return;
    const picker = document.createElement("input");
    picker.type = "file";
    picker.accept = "image/png,image/jpeg,image/gif,image/webp";
    picker.onchange = () => void uploadAvatar(picker.files?.[0]);
    picker.click();
  };
  const create = () => {
    if (!pickedMembers.length || uploading) return;
    const memberIds = pickedMembers.map((bot) => bot.id);
    const sections = new Set(pickedMembers.map((bot) => bot.section?.trim() ?? ""));
    const section = sections.size === 1 ? [...sections][0] || undefined : undefined;
    dispatch({
      type: "createGroup",
      memberIds,
      name: newRoomName(pickedMembers.map((bot) => bot.name), state.groups.map((group) => group.name)),
      section,
      ...(avatarUrl ? { avatarUrl } : {}),
      setup: { bulletin: "", defaultResponder: newRoomResponder(memberIds, jevRoomRoutingOn(state.config)) },
    });
    track("room_created", { members: memberIds.length, context: Boolean(section) });
    onClose();
  };
  return (
    <div
      className="fixed inset-0 z-40 flex items-center justify-center bg-black/40 px-4"
      onMouseDown={(e) => e.target === e.currentTarget && onClose()}
    >
      <div ref={dialogRef} tabIndex={-1} role="dialog" aria-modal="true" aria-labelledby="new-room-title"
        className="w-[340px] max-w-full rounded-2xl border border-hairline/50 bg-card p-4 shadow-2xl outline-none">
        <div id="new-room-title" className="mb-3 text-[15px] font-semibold text-ink">{t("sidebar.newChannel.title")}</div>
        <div className="mb-3 flex items-center gap-3 rounded-xl bg-raised/60 px-3 py-2.5">
          <RoomAvatar group={{ name: "", avatarUrl }} members={pickedMembers} size={46} />
          <div className="min-w-0 flex-1">
            <div className="text-[12.5px] font-medium text-ink">
              {avatarUrl ? t("room.avatar.customLabel") : t("room.avatar.defaultLabel")}
            </div>
            <div className="mt-1 flex flex-wrap items-center gap-1.5">
              <button
                type="button"
                disabled={uploading}
                onClick={pickAvatarFile}
                className="inline-flex items-center gap-1 rounded-lg border border-hairline/70 bg-card px-2 py-1 text-[12px] font-medium text-ink transition-colors hover:bg-control disabled:opacity-50"
              >
                {uploading ? <Loader2 size={12} className="animate-spin" /> : <ImagePlus size={12} />}
                <span>{t("room.avatar.uploadOptional")}</span>
              </button>
              {avatarUrl && (
                <button
                  type="button"
                  disabled={uploading}
                  onClick={() => {
                    setAvatarUrl(null);
                    setUploadError(null);
                  }}
                  className="inline-flex items-center gap-1 rounded-lg px-2 py-1 text-[12px] text-ink-secondary transition-colors hover:bg-control hover:text-ink disabled:opacity-50"
                >
                  <RotateCcw size={11} />
                  <span>{t("room.avatar.remove")}</span>
                </button>
              )}
            </div>
            {uploadError && <p role="alert" className="mt-1 text-[11.5px] text-danger">{uploadError}</p>}
          </div>
        </div>
        <BotPickerList
          bots={bots}
          picked={picked}
          onToggle={toggle}
          emptyHint={t("sidebar.newChannel.emptyHint")}
        />
        <button
          onClick={create}
          disabled={!picked.size || uploading}
          className="mt-3 w-full rounded-lg bg-accent py-2 text-[14px] font-medium text-white hover:brightness-110 disabled:opacity-40"
        >
          {picked.size === 0
            ? t("sidebar.newChannel.create")
            : picked.size === 1
              ? t("sidebar.newChannel.createOne")
              : t("sidebar.newChannel.createMany", { count: picked.size })}
        </button>
      </div>
    </div>
  );
}
