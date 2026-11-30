import { useEffect, useState } from "react";
import { Users } from "lucide-react";

import { cn } from "@/lib/cn";
import { t } from "@/lib/i18n";
import { botAvatarUrlSchema } from "../../shared/bot-avatar";
import { BotAvatar, type BotAvatarProps } from "./Avatar";

export const MAX_ROOM_AVATAR_MEMBERS = 6;

export type RoomAvatarMember = BotAvatarProps["bot"] & { id: string };

/** Keep at most six member bots for the default group avatar collage; members past the sixth are omitted. */
export function roomAvatarMembers<T>(members: readonly T[]): T[] {
  return members.slice(0, MAX_ROOM_AVATAR_MEMBERS);
}

/** Balanced row distribution for 1..6 avatars in a compact square collage. */
export function roomAvatarCollageRows(count: number): number[] {
  const clamped = Math.max(0, Math.min(MAX_ROOM_AVATAR_MEMBERS, Math.floor(count)));
  switch (clamped) {
    case 0:
      return [];
    case 1:
      return [1];
    case 2:
      return [2];
    case 3:
      return [1, 2];
    case 4:
      return [2, 2];
    case 5:
      return [2, 3];
    default:
      return [3, 3];
  }
}

export function roomAvatarTileMetrics(size: number, count: number): { padding: number; gap: number; tileSize: number } {
  const safeSize = Math.max(16, Math.round(size));
  const clamped = Math.max(1, Math.min(MAX_ROOM_AVATAR_MEMBERS, Math.floor(count)));
  const padding = clamped === 1
    ? Math.max(1, Math.round(safeSize * 0.06))
    : Math.max(2, Math.round(safeSize * 0.08));
  const gap = safeSize >= 48 ? 2 : 1;
  const inner = Math.max(10, safeSize - padding * 2);
  if (clamped === 1) {
    return { padding, gap: 0, tileSize: inner };
  }
  const cols = clamped <= 4 ? 2 : 3;
  const tileSize = Math.max(6, Math.floor((inner - gap * (cols - 1)) / cols));
  return { padding, gap, tileSize };
}

export function validRoomAvatarUrl(avatarUrl?: string | null): string | undefined {
  if (!avatarUrl) return undefined;
  const parsed = botAvatarUrlSchema.safeParse(avatarUrl);
  return parsed.success ? parsed.data : undefined;
}

export interface RoomAvatarProps {
  group: {
    name?: string;
    avatarUrl?: string | null;
  };
  members: readonly RoomAvatarMember[];
  size?: number;
  label?: string;
  working?: boolean;
  className?: string;
}

export function RoomAvatar({ group, members, size = 36, label, working = false, className }: RoomAvatarProps) {
  const pictureUrl = validRoomAvatarUrl(group.avatarUrl);
  const [imageFailed, setImageFailed] = useState(false);

  useEffect(() => {
    setImageFailed(false);
  }, [pictureUrl]);

  const alt = label ?? (group.name ? t("room.avatar.alt", { name: group.name }) : t("avatar.altFallback"));

  if (pictureUrl && !imageFailed) {
    return (
      <span
        data-room-avatar="picture"
        data-avatar-working={working ? "true" : undefined}
        className={cn(
          "grok-picture-avatar relative block shrink-0 overflow-hidden rounded-full bg-raised",
          className,
        )}
        style={{ width: size, height: size }}
      >
        <img
          src={pictureUrl}
          alt={alt}
          width={size}
          height={size}
          draggable={false}
          onError={() => setImageFailed(true)}
          className="block size-full max-w-none object-cover"
        />
      </span>
    );
  }

  const shown = roomAvatarMembers(members);
  if (shown.length === 0) {
    return (
      <span
        data-room-avatar="fallback"
        role={label ? "img" : undefined}
        aria-label={label}
        className={cn(
          "grok-room-mark flex shrink-0 items-center justify-center rounded-full",
          className,
        )}
        style={{ width: size, height: size }}
      >
        <Users aria-hidden="true" size={Math.max(12, Math.round(size * 0.44))} className="text-ink-secondary" />
      </span>
    );
  }

  const rows = roomAvatarCollageRows(shown.length);
  const { padding, gap, tileSize } = roomAvatarTileMetrics(size, shown.length);
  let cursor = 0;

  return (
    <span
      data-room-avatar="collage"
      data-room-avatar-count={shown.length}
      data-avatar-working={working ? "true" : undefined}
      role={label ? "img" : undefined}
      aria-label={label}
      className={cn(
        "grok-room-collage pointer-events-none relative inline-flex shrink-0 select-none flex-col items-center justify-center overflow-hidden",
        className,
      )}
      style={{
        width: size,
        height: size,
        borderRadius: "26%",
        padding,
        gap,
      }}
    >
      {rows.map((cols, rowIndex) => {
        const rowMembers = shown.slice(cursor, cursor + cols);
        cursor += cols;
        return (
          <span
            key={rowIndex}
            className="flex items-center justify-center"
            style={{ gap }}
          >
            {rowMembers.map((member) => (
              <span
                key={member.id}
                data-room-avatar-member={member.id}
                className="flex shrink-0 items-center justify-center overflow-hidden rounded-full"
                style={{ width: tileSize, height: tileSize }}
              >
                <BotAvatar
                  bot={member}
                  state="happy"
                  size={tileSize}
                  animated={false}
                  trackPointer={false}
                />
              </span>
            ))}
          </span>
        );
      })}
    </span>
  );
}
