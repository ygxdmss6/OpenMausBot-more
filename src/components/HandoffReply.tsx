import { ChevronRight } from "lucide-react";
import type { ReactNode } from "react";
import type { Bot, Message } from "@/state/store";
import { handoffResult } from "@/lib/handoff-result";
import { t } from "@/lib/i18n";
import { cn } from "@/lib/cn";
import { BotAvatar } from "./Avatar";
import { MessageAttachmentGallery } from "./AttachmentGallery";

/** The files a hand-off passed to a teammate, or a teammate returned with its result, under the row that says so. */
function HandoffFiles({ message, threadId }: { message: Message; threadId?: string }) {
  if (!threadId || !message.attachments?.some((attachment) => attachment.kind !== "audio")) return null;
  return <div data-handoff-files className="max-w-[min(38rem,100%)] px-1"><MessageAttachmentGallery text="" attachments={message.attachments} message={{ threadId, messageId: message.id }} className="mb-0" /></div>;
}

/** Splits Chinese inline handoff phrases like "已发送给 视频监制" into verb + target so the mascot sits between them (Grok style). */
const ZH_HANDOFF_PREFIX = /^(发消息给|已发送给|发送给|已转交给|转交给|已交给|交给|已通知|通知|已告知|告知|已联系|联系|询问|问了)\s*/;

export function splitInlineHandoffLabel(text: string, targetName: string): { verb: string; target: string } | null {
  const cleanTarget = targetName.trim();
  if (!cleanTarget) return null;
  const trimmed = text.trim();
  const match = ZH_HANDOFF_PREFIX.exec(trimmed);
  if (!match) return null;
  const rest = trimmed.slice(match[0].length).trim();
  if (rest !== cleanTarget) return null;
  return { verb: match[1] === "已发送给" || match[1] === "发送给" ? "发消息给" : match[1]!, target: cleanTarget };
}

export function HandoffReply({
  message,
  threadId,
  inlineCentered = false,
  children,
}: {
  message: Message;
  threadId?: string;
  inlineCentered?: boolean;
  children: ReactNode;
}) {
  const files = <HandoffFiles message={message} threadId={threadId} />;
  const result = handoffResult(message);
  const doneWhen = message.doneWhen?.trim();
  const hasFiles = Boolean(threadId && message.attachments?.some((attachment) => attachment.kind !== "audio"));
  if (doneWhen) {
    const centeredDoneWhen = inlineCentered && !hasFiles;
    return (
      <div className={cn("grok-handoff-card flex flex-col gap-0.5", centeredDoneWhen ? "grok-handoff-inline-wrap items-center" : "items-start")}>
        {children}
        {files}
        <p
          data-handoff-done-when
          className={cn(
            "max-w-[min(36rem,100%)] truncate px-3 text-[11.5px]",
            centeredDoneWhen ? "text-center text-ink-tertiary" : "text-ink-secondary",
          )}
          title={doneWhen}
        >
          {t("chat.handoffDoneWhen", { criteria: doneWhen })}
        </p>
      </div>
    );
  }
  if (!result) {
    if (hasFiles || message.attachments?.length) {
      return <div className="grok-handoff-card flex flex-col items-start gap-1">{children}{files}</div>;
    }
    return (
      <div className={cn("flex", inlineCentered ? "grok-handoff-inline-wrap justify-center" : "justify-start")}>
        {children}
      </div>
    );
  }
  return (
    <div className="grok-handoff-card flex flex-col items-start gap-1" data-handoff-reply={message.roomRequest?.id}>
      {children}
      {result.more === null
        ? <p className="grok-handoff-reply-bubble max-w-[min(38rem,100%)] rounded-2xl border border-hairline/40 bg-panel px-3.5 py-2 text-[13px] break-words text-ink-secondary">{result.preview}</p>
        : (
          <details className="grok-handoff-reply-bubble group/reply w-fit max-w-full rounded-2xl border border-hairline/40 bg-panel text-[13px] open:w-[min(38rem,100%)]">
            <summary className="flex cursor-pointer list-none items-center gap-2 rounded-2xl px-3.5 py-2 text-ink-secondary hover:bg-raised focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent [&::-webkit-details-marker]:hidden">
              <span className="min-w-0 max-w-[34rem] truncate">{result.preview}</span>
              <ChevronRight size={13} className="ml-auto shrink-0 transition-transform duration-150 group-open/reply:rotate-90" aria-hidden="true" />
            </summary>
            <p className="max-h-80 overflow-auto border-t border-hairline/40 px-3.5 py-2.5 whitespace-pre-wrap break-words text-ink">{result.more}</p>
          </details>
        )}
      {files}
    </div>
  );
}

/** A row about a teammate's work elsewhere (a chat or a room): a pill with their avatar and the row's name, and their reply under it. */
export function HandoffChip({ message, bots, title, onClick, threadId }: { message: Message; bots: readonly Bot[]; title: string; onClick: () => void; threadId?: string }) {
  const comm = message.comm;
  if (!comm || !message.tool) return null;
  const withBot = bots.find((bot) => bot.id === comm.withBotId);
  const inFlight = message.tool.ok === undefined;
  const failed = message.tool.ok === false;
  const hasReply = Boolean(handoffResult(message) || message.doneWhen?.trim() || message.attachments?.length);
  const inline = !hasReply && !failed;
  const split = inline ? splitInlineHandoffLabel(message.tool.name, comm.withName) : null;
  const avatar = (
    <BotAvatar
      bot={withBot ?? { name: comm.withName, color: comm.withColor }}
      state={inFlight ? "thinking" : "happy"}
      size={inline ? 18 : 16}
      animated={inFlight}
    />
  );
  return (
    <HandoffReply message={message} threadId={threadId} inlineCentered={inline}>
      <button
        type="button"
        onClick={onClick}
        title={title}
        data-handoff-inline={inline ? "true" : undefined}
        className={cn(
          inline ? "grok-handoff-inline" : "ui-pill",
          failed && "text-danger",
        )}
      >
        {split ? (
          <>
            <span className="grok-handoff-verb">{split.verb}</span>
            {avatar}
            <span className="grok-handoff-target max-w-[320px] truncate">{split.target}</span>
          </>
        ) : (
          <>
            {avatar}
            <span className="max-w-[480px] truncate">{message.tool.name}</span>
          </>
        )}
        <ChevronRight size={13} className={cn("shrink-0", inline && "grok-handoff-chevron")} aria-hidden="true" />
      </button>
    </HandoffReply>
  );
}
