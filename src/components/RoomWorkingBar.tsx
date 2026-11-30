import { ArrowLeftRight } from "lucide-react";
import { cn } from "@/lib/cn";
import { activeLocale } from "@/lib/i18n";
import {
  collectActiveRoomCollaborations,
  collectRoomWorkingBots,
  formatRoomWorkingSummary,
  roomWorkerRoleLabel,
} from "@/lib/room-working-summary";
import type { Bot, Group } from "@/state/store";
import { BotAvatar } from "./Avatar";

export interface RoomWorkingBarProps {
  group: Group;
  members: readonly Bot[];
  allBots?: readonly Bot[];
  /** Suppresses the current speaker when its turn has already emitted turn.completed. */
  turnEnded?: boolean;
  /** True when the sole active speaker is already streaming or wrapping up its reply. */
  finishing?: boolean;
  onOpenBot?: (botId: string) => void;
  className?: string;
}

const MAX_STACKED_FACES = 3;

export function RoomWorkingBar({
  group,
  members,
  allBots,
  turnEnded = false,
  finishing = false,
  onOpenBot,
  className,
}: RoomWorkingBarProps) {
  const locale = activeLocale();
  const workers = collectRoomWorkingBots(group, members, { excludeSpeaker: turnEnded });
  const collaborations = collectActiveRoomCollaborations(group.messages, allBots ?? members);
  const fallbackWorking = !turnEnded && Boolean(group.working) && workers.length === 0;
  const summary = formatRoomWorkingSummary(workers, locale, {
    finishing: finishing && workers.length === 1,
    fallbackWorking,
  });

  if (!summary && collaborations.length === 0) return null;

  const lead = workers[0];
  const extras = workers.slice(1, MAX_STACKED_FACES);
  const tooltip = workers
    .map((entry) => `${entry.bot.name}（${roomWorkerRoleLabel(entry.role, locale)}）`)
    .join(" · ");

  return (
    <div
      role="status"
      aria-live="polite"
      data-room-working-bar="true"
      className={cn(
        "grok-room-working-bar pointer-events-none mx-auto flex w-full max-w-[var(--chat-column-max,48rem)] flex-col gap-1.5 px-5 pb-2",
        className,
      )}
    >
      {collaborations.length > 0 && (
        <div className="flex flex-wrap items-center justify-center gap-1.5" data-room-collab-bar="true">
          {collaborations.map((pair) => (
            <button
              key={pair.id}
              type="button"
              onClick={onOpenBot ? () => onOpenBot(pair.helper.id) : undefined}
              disabled={!onOpenBot}
              title={`${pair.asker.name} ⇄ ${pair.helper.name}`}
              className="grok-collab-pill pointer-events-auto inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 text-[12px] leading-4 text-ink-secondary transition-colors hover:text-ink disabled:cursor-default"
            >
              <BotAvatar bot={pair.asker} state="happy" size={16} animated={false} trackPointer={false} />
              <span className="max-w-[110px] truncate font-medium text-ink">{pair.asker.name}</span>
              <ArrowLeftRight size={12} aria-hidden="true" className="grok-exchange-arrows shrink-0 text-ink-tertiary" />
              <BotAvatar bot={pair.helper} state="thinking" size={16} animated trackPointer={false} />
              <span className="max-w-[110px] truncate font-medium text-ink">{pair.helper.name}</span>
            </button>
          ))}
        </div>
      )}

      {summary && (
        <div
          title={tooltip || summary}
          className="grok-room-working-row pointer-events-auto flex min-w-0 items-center gap-2.5 ps-1.5"
        >
          <span className="flex shrink-0 items-center" aria-hidden="true">
            {lead ? (
              <span className="relative inline-flex items-center">
                <BotAvatar
                  bot={lead.bot}
                  state={finishing && workers.length === 1 ? "working" : "thinking"}
                  size={24}
                  animated
                  trackPointer={false}
                />
                {extras.length > 0 && (
                  <span className="-ms-1 flex items-center -space-x-1.5">
                    {extras.map((extra) => (
                      <span
                        key={extra.bot.id}
                        className="inline-flex rounded-full ring-2 ring-app"
                      >
                        <BotAvatar
                          bot={extra.bot}
                          state={extra.role === "speaking" || extra.role === "collaborating" ? "thinking" : "working"}
                          size={18}
                          animated
                          trackPointer={false}
                        />
                      </span>
                    ))}
                  </span>
                )}
              </span>
            ) : (
              <BotAvatar
                bot={members[0] ?? { color: "green" }}
                state="thinking"
                size={24}
                animated
                trackPointer={false}
              />
            )}
          </span>
          <span className="grok-room-working-text thinking-shimmer min-w-0 truncate text-[13.5px] leading-5 text-ink-secondary">
            {summary}
            <span aria-hidden="true" className="thinking-sheen">
              <span data-text={summary} />
            </span>
          </span>
        </div>
      )}
    </div>
  );
}
