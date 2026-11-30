import { use } from "react";
import { ChevronRight, MessagesSquare } from "lucide-react";
import { openThread, useStore, type Message } from "@/state/store";
import { useShowThreads } from "@/lib/thread-preferences";
import { activeLocale, t } from "@/lib/i18n";
import { activityText } from "@/lib/activity-text";
import { cn } from "@/lib/cn";
import { handoffResult } from "@/lib/handoff-result";
import { BotAvatar } from "./Avatar";
import { OpenExchangeContext } from "./HandoffExchange";
import { HandoffReply, splitInlineHandoffLabel } from "./HandoffReply";
import { HandoffStatusChip } from "./HandoffStatusChip";

export function ThreadChip({ message, threadId }: { message: Message; threadId?: string }) {
  const { state, dispatch } = useStore();
  const showThreads = useShowThreads();
  const openExchange = use(OpenExchangeContext);
  const ref = message.threadRef;
  const tool = message.tool;
  if (!ref || !tool) return null;
  const bot = state.bots.find((candidate) => candidate.id === ref.botId);
  const direct = message.sentDirectly;
  const label = !direct ? activityText(tool, tool.name)
    : direct.room ? t("chat.sentDirectlyNotInRoom", { name: direct.name, room: direct.room }) : t("chat.sentDirectly", { name: direct.name });
  // A teammate's work for the bot that sent it is read in place of this chat; any other thread still opens in its own chat.
  const asker = message.from;
  // The helper's main chat is its talk with the person, not with the asker: that still opens there.
  const handoff = message.handoff, ended = handoff?.state === "done" || handoff?.state === "failed";
  const active = handoff?.state === "working" || handoff?.state === "claimed" || tool.ok === undefined;
  const failed = tool.ok === false || handoff?.state === "failed";
  const hasAttachments = Boolean(threadId && message.attachments?.some((attachment) => attachment.kind !== "audio"));
  const hasReply = Boolean(handoffResult(message));
  const inline = !hasReply && !hasAttachments && !failed;
  const isZh = activeLocale().startsWith("zh");
  const workThread = bot && ref.threadId !== bot.threadId && (bot.tasks ?? []).some((task) => task.threadId === ref.threadId);
  const exchange = openExchange && !direct && asker && bot && asker.botId !== bot.id && workThread
    ? { asker, helper: { botId: bot.id, name: bot.name, color: bot.color }, threadId: ref.threadId, ...(handoff ? { id: handoff.id, sentAt: message.at, ...(ended ? { endedAt: handoff.at } : {}) } : {}) }
    : null;
  const exchangeLabel = bot ? t("chat.handoffExchange.open", { name: bot.name }) : "";
  // The line that records a hand-off in the helper's own chat shows the bot that asked.
  const pictured = message.askedBy ? state.bots.find((candidate) => candidate.id === message.askedBy!.botId) : bot;
  const split = !exchange && inline && pictured ? splitInlineHandoffLabel(label, pictured.name) : null;
  return (
    <HandoffReply message={message} threadId={threadId} inlineCentered={inline}>
      <span className={cn("flex min-w-0 max-w-full flex-wrap items-center gap-x-1.5 gap-y-1", inline && "justify-center")}>
      {exchange ? (
        <>
          {isZh && <span aria-hidden="true" className="grok-handoff-verb text-[13px]">发消息给</span>}
          <button
            type="button"
            data-thread-chip={ref.threadId}
            data-exchange-chip
            onClick={() => openExchange?.(exchange)}
            aria-label={exchangeLabel}
            title={exchangeLabel}
            className={cn(inline ? "grok-handoff-inline" : "ui-pill", tool.ok === false && "text-danger")}
          >
            {bot && <BotAvatar bot={bot} state={active ? "thinking" : "happy"} size={inline ? 18 : 16} animated={active} />}
            <span dir="auto" className="grok-handoff-target max-w-[240px] truncate">{exchange.helper.name}</span>
          </button>
        </>
      ) : (
        <button
          type="button"
          data-thread-chip={ref.threadId}
          onClick={() => openThread(dispatch, ref, state, showThreads)}
          title={t("chat.openThread", { title: ref.title })}
          className={cn(inline ? "grok-handoff-inline" : "ui-pill", tool.ok === false && "text-danger")}
        >
          {split && pictured ? (
            <>
              <span className="grok-handoff-verb">{split.verb}</span>
              <BotAvatar bot={pictured} state={active ? "thinking" : "happy"} size={18} animated={active} />
              <span className="grok-handoff-target max-w-[320px] truncate">{split.target}</span>
            </>
          ) : (
            <>
              {pictured ? <BotAvatar bot={pictured} state={active ? "thinking" : "happy"} size={inline ? 18 : 16} animated={active} /> : <MessagesSquare size={13} aria-hidden="true" />}
              <span className="max-w-[480px] truncate">{label}</span>
            </>
          )}
          <ChevronRight size={13} className={cn("shrink-0", inline && "grok-handoff-chevron")} aria-hidden="true" />
        </button>
      )}
      {message.handoff && <HandoffStatusChip line={message.handoff} />}
      </span>
    </HandoffReply>
  );
}
