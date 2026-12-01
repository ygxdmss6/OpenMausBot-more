import { useEffect, useState, type RefObject } from "react";
import { ChevronRight, Pause, Plus, Search, Users } from "lucide-react";

import { cn } from "@/lib/cn";
import { roomContextWarnings } from "@/lib/context-warning";
import { effectiveDefaultResponder, jevRoomRoutingOn } from "@/lib/group-routing";
import { t } from "@/lib/i18n";
import { normalizeState } from "@/lib/mascot";
import { effectivePlace, placeLabelKey } from "@/lib/place";
import { closeRoomPanel, consumeRoomPanelEditAvatar, openRoomPanel, useRoomPanel } from "@/lib/room-panel";
import { chosenResponder, responderChoice, responderTitle } from "@/lib/room-responder";
import { busyPlaceOf, roomSpeakerIds, roomThreadSpeakerIds } from "@/lib/room-threads";
import { formatTokens } from "@/lib/usage";
import { useStore, type Bot, type Group } from "@/state/store";
import type { RoomQueueEntry } from "../../shared/wire";
import { BotAvatar } from "./Avatar";
import { RoomAvatar, validRoomAvatarUrl } from "./RoomAvatar";
import { RoomAvatarEditorCard } from "./room-panel/RoomAvatarEditorCard";
import { RoomContextBadge } from "./ContextWarning";
import { ConversationTurnLimit } from "./ConversationTurnLimit";
import { useCaptionChrome } from "./DesktopCapabilities";
import { ExportTranscriptMenu } from "./ExportTranscriptMenu";
import { RoomHeaderCallButton } from "./GroupCallView";
import { GroupUsageChip } from "./GroupUsageChip";
import { PinnedMessagesMenu, pinnedPreview } from "./PinnedMessagesMenu";
import { PlaceIcon } from "./PlaceIcon";
import { roomMemberQueueTitle } from "./RoomQueueList";
import { RoomWorkingFolderChip } from "./RoomWorkingFolder";
import { Select } from "./Select";
import { GroupTaskPicker } from "./TaskPicker";
import { ThreadPresenceFaces } from "./TeamPresence";

export function DefaultResponderSelect({ group, members }: { group: Group; members: Bot[] }) {
  const { state, dispatch } = useStore();
  const jevOn = jevRoomRoutingOn(state.config);
  const responder = effectiveDefaultResponder(group, members);

  const change = (nextValue: string) => {
    dispatch({ type: "patchGroup", groupId: group.id, patch: { defaultResponder: chosenResponder(nextValue, responder) } });
  };

  return (
    <Select
      variant="pill"
      size="sm"
      className="shrink-0 max-w-[190px]"
      title={responderTitle(group, members, jevOn)}
      aria-label={t("room.responder.aria")}
      value={responderChoice(responder)}
      onChange={(event) => change(event.target.value)}
    >
      <optgroup label={t("room.responder.groupLead")}>
        {members.map((member) => (
          <option key={member.id} value={`member:${member.id}`}>
            {t("room.responder.leadOption", { name: member.name })}
          </option>
        ))}
      </optgroup>
      <optgroup label={t("room.responder.groupBehavior")}>
        <option value="auto">{jevOn ? t("room.responder.autoOption") : t("room.responder.autoOptionOff")}</option>
        <option value="everyone">{t("room.responder.everyoneAutonomousOption")}</option>
        <option value="mentions">{t("room.responder.mentionsOption")}</option>
      </optgroup>
    </Select>
  );
}

function memberMauses(group: Group, members: Bot[], placeOf: (entry: RoomQueueEntry) => string | undefined) {
  const contextWarnings = roomContextWarnings(group, members);
  const activeHere = new Set(roomThreadSpeakerIds(group, group.threadId));
  const speakersElsewhere = new Set(roomSpeakerIds(group).filter((id) => !activeHere.has(id)));
  return members.map((b) => {
    const busy = activeHere.has(b.id);
    const queueTitle = busy ? undefined : roomMemberQueueTitle(group, members, b, placeOf);
    const contextWarning = contextWarnings.find((warning) => warning.bot.id === b.id);
    const busyElsewhere = !busy && speakersElsewhere.has(b.id);
    const held = !group.dm && Boolean(group.holds?.[b.id]);
    const task = b.tasks?.find((candidate) => candidate.threadId === group.threadId);
    const effective = busy ? effectivePlace(b, task) : "off";
    const showPlace = busy && effective !== "off" && effective !== "auto";
    return (
      <span
        key={b.id}
        data-held={held || undefined}
        data-room-member-working={busy ? "true" : undefined}
        title={
          held
            ? t("room.holds.avatarHeld", { name: b.name })
            : queueTitle ?? (busyElsewhere
              ? t("room.memberWorkingElsewhere", { name: b.name })
              : `${b.name}${busy ? ` — ${t("room.member.working")}` : ""}${contextWarning ? ` — ${t("contextWarning.short", { tokens: formatTokens(contextWarning.tokens) })}` : ""}`)
        }
        className={cn(
          "relative inline-flex rounded-full transition-shadow",
          busy && "ring-2 ring-accent/55 ring-offset-1 ring-offset-app",
          busyElsewhere && "ring-1 ring-hairline ring-offset-1 ring-offset-app",
          queueTitle && !busyElsewhere && "ring-1 ring-accent/30 ring-offset-1 ring-offset-app",
        )}
      >
        <span className={cn("inline-flex", held && "opacity-50 grayscale")}>
          <BotAvatar bot={b} state={busy ? "thinking" : (normalizeState(b.mascotExpression) ?? "happy")} size={26} animated={busy} />
        </span>
        {held && !busy && (
          <span
            className="absolute -right-1 -top-1 flex size-3.5 items-center justify-center rounded-full border border-app bg-raised text-ink-secondary"
            role="img"
            aria-label={t("room.holds.avatarHeld", { name: b.name })}
          >
            <Pause size={8} strokeWidth={3} aria-hidden="true" />
          </span>
        )}
        {contextWarning && <RoomContextBadge tokens={formatTokens(contextWarning.tokens)} />}
        {busy && (
          showPlace ? (
            <span
              className="absolute -right-1 -top-1 flex size-3.5 items-center justify-center rounded-full border border-app bg-accent text-white"
              role="img"
              aria-label={t("place.chipAria", { place: t(placeLabelKey(effective)) })}
            >
              <PlaceIcon place={effective} size={9} strokeWidth={2.5} aria-hidden="true" />
            </span>
          ) : (
            <span className="absolute -right-0.5 -top-0.5 size-2 rounded-full border border-app bg-accent" />
          )
        )}
      </span>
    );
  });
}

const SIMPLE_FACES = 3;

export function RoomHeader({
  group,
  members,
  simple,
  remoteClient,
  findOpen,
  onToggleFind,
  onToggleFolder,
  onOpenMembers,
  membersTriggerRef,
  feed = false,
}: {
  group: Group;
  members: Bot[];
  simple: boolean;
  remoteClient: boolean;
  findOpen: boolean;
  onToggleFind: () => void;
  onToggleFolder: () => void;
  onOpenMembers: () => void;
  membersTriggerRef: RefObject<HTMLButtonElement | null>;
  /** Above the room's feed of threads: what belongs to one thread (who has it open, its pin, find, its export and the
   * thread picker) is in that thread's own view beside it. */
  feed?: boolean;
}) {
  const { dragProps: headerDragProps, noDragStyle: headerNoDragStyle } = useCaptionChrome();
  const { state, dispatch } = useStore();
  const openPanelId = useRoomPanel();
  const [avatarEditorOpen, setAvatarEditorOpen] = useState(false);
  const faces = memberMauses(group, members, busyPlaceOf(state.groups, state.bots));
  const hasCustomAvatar = Boolean(validRoomAvatarUrl(group.avatarUrl));

  useEffect(() => {
    setAvatarEditorOpen(false);
  }, [group.id, simple]);

  useEffect(() => {
    if (simple || group.dm || remoteClient) return;
    if (openPanelId === group.id && consumeRoomPanelEditAvatar(group.id)) {
      closeRoomPanel();
      setAvatarEditorOpen(true);
    }
  }, [openPanelId, group.id, group.dm, remoteClient, simple]);

  useEffect(() => {
    if (!avatarEditorOpen) return;
    const onDown = (event: MouseEvent) => {
      if (!(event.target instanceof Element)) return;
      if (event.target.closest("[data-room-avatar-editor]") || event.target.closest("[data-room-header-avatar]")) return;
      setAvatarEditorOpen(false);
    };
    window.addEventListener("mousedown", onDown);
    return () => window.removeEventListener("mousedown", onDown);
  }, [avatarEditorOpen]);

  const pinned = (
    <PinnedMessagesMenu
      pins={pinnedPreview(group.messages, group.pinnedMessageId, t("room.aBot"), false)}
      triggerClassName="transition-colors hover:bg-ink/[0.06]"
      onJump={(messageId) => dispatch({ type: "focusMessage", threadId: group.threadId, messageId })}
      onUnpin={remoteClient ? undefined : () => dispatch({ type: "patchGroup", groupId: group.id, patch: { pinnedMessageId: "" } })}
    />
  );
  const membersLabel = members.length === 1
    ? t("room.members.ariaOne")
    : t("room.members.ariaMany", { count: members.length });
  if (simple) {
    const more = members.length - SIMPLE_FACES;
    return (
      <div {...headerDragProps} className="@container/roomhead px-5 py-2.5 pl-14 md:pl-5">
        <div data-roomhead-row className="grid grid-cols-[minmax(0,1fr)_minmax(0,auto)_minmax(0,1fr)] items-center gap-2">
          <div aria-hidden="true" />
          <div data-roomhead-identity className="flex min-w-0 flex-col items-center">
            <div className="grok-roomhead-capsule inline-flex max-w-full items-center gap-1.5 rounded-full py-[4px] pl-[5px] pr-[12px]">
              {hasCustomAvatar ? (
                <>
                  <button
                    type="button"
                    data-room-name
                    onClick={(event) => openRoomPanel(group.id, event.currentTarget)}
                    title={t("room.panel.open")}
                    aria-label={t("room.panel.openAria", { name: group.name })}
                    aria-haspopup="dialog"
                    style={headerNoDragStyle}
                    className="group flex min-w-0 max-w-full items-center gap-2 rounded-full py-0.5 pl-0.5 pr-1 transition-colors hover:bg-ink/[0.05] focus-visible:bg-ink/[0.06]"
                  >
                    <RoomAvatar group={group} members={members} size={26} working={Boolean(group.working)} />
                    <span className="truncate text-[14.5px] font-semibold tracking-[-0.01em] text-ink">{group.name}</span>
                    <ChevronRight size={13} aria-hidden="true" className="-ml-1 w-0 shrink-0 text-ink-secondary opacity-0 transition-[width,margin,opacity] duration-150 group-hover:ml-0 group-hover:w-3.5 group-hover:opacity-100 group-focus-visible:ml-0 group-focus-visible:w-3.5 group-focus-visible:opacity-100" />
                  </button>
                  <button
                    ref={membersTriggerRef}
                    type="button"
                    data-room-faces
                    onClick={onOpenMembers}
                    title={t("room.members.manage")}
                    aria-label={membersLabel}
                    style={headerNoDragStyle}
                    className="relative flex shrink-0 items-center gap-1 rounded-full bg-ink/[0.05] px-2 py-1 text-[11.5px] font-medium tabular-nums text-ink-secondary transition-colors hover:bg-ink/[0.09] hover:text-ink"
                  >
                    <Users size={11} aria-hidden="true" />
                    <span>{members.length}</span>
                    {Boolean(group.working) && <span className="size-1.5 rounded-full bg-accent" />}
                  </button>
                </>
              ) : (
                <>
                  <button
                    ref={membersTriggerRef}
                    type="button"
                    data-room-faces
                    onClick={onOpenMembers}
                    title={t("room.members.manage")}
                    aria-label={membersLabel}
                    style={headerNoDragStyle}
                    className="flex shrink-0 items-center rounded-full py-0.5 pl-0.5 pr-1 transition-colors hover:bg-ink/[0.06]"
                  >
                    <span className="flex items-center -space-x-1.5">
                      {faces.slice(0, SIMPLE_FACES)}
                      {more > 0 && (
                        <span className="relative flex h-6 min-w-6 items-center justify-center rounded-full border border-app bg-raised px-1 text-[11px] font-semibold tabular-nums text-ink-secondary">
                          +{more}
                        </span>
                      )}
                    </span>
                  </button>
                  <button
                    type="button"
                    data-room-name
                    onClick={(event) => openRoomPanel(group.id, event.currentTarget)}
                    title={t("room.panel.open")}
                    aria-label={t("room.panel.openAria", { name: group.name })}
                    aria-haspopup="dialog"
                    style={headerNoDragStyle}
                    className="group flex min-w-0 max-w-full items-center gap-0.5 rounded-full px-1 py-0.5 transition-colors hover:bg-ink/[0.05] focus-visible:bg-ink/[0.06]"
                  >
                    <span className="truncate text-[14.5px] font-semibold tracking-[-0.01em] text-ink">{group.name}</span>
                    <ChevronRight size={13} aria-hidden="true" className="-ml-1 w-0 shrink-0 text-ink-secondary opacity-0 transition-[width,margin,opacity] duration-150 group-hover:ml-0 group-hover:w-3.5 group-hover:opacity-100 group-focus-visible:ml-0 group-focus-visible:w-3.5 group-focus-visible:opacity-100" />
                  </button>
                </>
              )}
            </div>
            {group.description && <p className="mt-1 max-w-full truncate text-[12px] leading-4 text-ink-tertiary">{group.description}</p>}
          </div>
          <div data-roomhead-controls className="flex shrink-0 items-center justify-end gap-1.5">
            {!feed && <ThreadPresenceFaces threadId={group.threadId} />}
            {!feed && pinned}
          </div>
        </div>
      </div>
    );
  }
  return (
      <div
        {...headerDragProps}
        className={cn(
          // A container query never matches the container itself, so the row that wraps is the child below.
          "@container/roomhead px-5 py-3",
          "pl-14 md:pl-5",
        )}
      >
        <div data-roomhead-row className="flex items-center justify-between @max-3xl/roomhead:flex-wrap @max-3xl/roomhead:gap-y-1">
        <div data-roomhead-identity className="relative flex min-w-0 items-center gap-2.5 @max-3xl/roomhead:basis-full" style={headerNoDragStyle}>
          {!group.dm && (
            remoteClient ? (
              <RoomAvatar group={group} members={members} size={30} working={Boolean(group.working)} />
            ) : (
              <div className="relative shrink-0">
                <button
                  type="button"
                  data-room-header-avatar=""
                  onClick={() => setAvatarEditorOpen((open) => !open)}
                  title={t("room.avatar.edit")}
                  aria-label={t("room.avatar.edit")}
                  aria-expanded={avatarEditorOpen}
                  className="flex shrink-0 rounded-full transition-transform hover:scale-105 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent-border"
                >
                  <RoomAvatar group={group} members={members} size={30} working={Boolean(group.working)} />
                </button>
                {avatarEditorOpen && (
                  <div className="absolute left-0 top-10 z-40 w-[300px] max-w-[calc(100vw-2rem)]">
                    <div className="relative [&>[data-room-avatar-editor]]:static [&>[data-room-avatar-editor]]:inset-x-auto [&>[data-room-avatar-editor]]:top-auto">
                      <RoomAvatarEditorCard
                        group={group}
                        members={members}
                        onChange={(avatarUrl) => {
                          dispatch({ type: "patchGroup", groupId: group.id, patch: { avatarUrl } });
                          setAvatarEditorOpen(false);
                        }}
                        onClose={() => setAvatarEditorOpen(false)}
                      />
                    </div>
                  </div>
                )}
              </div>
            )
          )}
          <div className="min-w-0">
            <div className="flex items-center gap-2">
              <span className="truncate text-[15px] font-semibold text-ink">{group.name}</span>
              {!group.dm && !feed && <GroupTaskPicker group={group} />}
            </div>
            {group.description && <p className="truncate text-[12px] leading-4 text-ink-secondary">{group.description}</p>}
          </div>
        </div>
        <div
          data-roomhead-controls
          className="flex items-center gap-1.5 @max-3xl/roomhead:ml-auto @max-3xl/roomhead:flex-wrap @max-3xl/roomhead:justify-end"
        >
          {!feed && <ThreadPresenceFaces threadId={group.threadId} />}
          {!feed && pinned}
          {!feed && <button
            type="button"
            onClick={onToggleFind}
            aria-label={t("chat.find")}
            aria-pressed={findOpen}
            className={cn(
              "flex size-9 items-center justify-center rounded-full transition-colors hover:bg-ink/[0.06]",
              findOpen ? "text-accent" : "text-ink-secondary hover:text-ink",
            )}
            title={t("chat.findShortcut")}
          >
            <Search size={16} />
          </button>}
          {!feed && <ExportTranscriptMenu
            title={group.name}
            messages={group.messages}
            isGroup
          />}
          {!feed && <ConversationTurnLimit group={group} />}
          <RoomHeaderCallButton group={group} members={members} />
          <GroupUsageChip usage={group.usage} />
          {!remoteClient && !group.dm && <RoomWorkingFolderChip group={group} onToggle={onToggleFolder} />}
          {!remoteClient && !group.dm && <DefaultResponderSelect group={group} members={members} />}
          {group.dm || remoteClient ? (
            faces
          ) : (
            <button
              ref={membersTriggerRef}
              type="button"
              onClick={onOpenMembers}
              title={t("room.members.manage")}
              aria-label={membersLabel}
              className="flex items-center gap-1.5 rounded-full py-0.5 pl-1 pr-1.5 hover:bg-raised/60"
            >
              {faces}
              <span className="flex size-[18px] items-center justify-center rounded-full border border-dashed border-hairline/70 text-ink-secondary">
                <Plus size={11} />
              </span>
            </button>
          )}
        </div>
        </div>
      </div>
  );
}
