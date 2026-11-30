import type { NewBotDefaults } from "../../shared/new-bot-defaults";
import type { BotAvatarCrop } from "../../shared/bot-avatar";
import type { BotBodyId } from "../../shared/bot-body";
import { api, type Action, type Bot, type ModelSelection } from "@/state/store";
import type { MausColor } from "./mascot";
import { teamChats } from "@/state/team-chats";
import { currentTeamPeople, departmentOwner, type TeamPeople } from "@/state/team-people";
import { openBot } from "@/state/thread-navigation";
import type { BotSource } from "./analytics-allowlist";
import { BotCreationDraft } from "./bot-creation-draft";
import { isBotLimitRefusal, showCreatedPaused } from "./bot-limit";
import { createConfiguredBot } from "./create-configured-bot";
import { t } from "./i18n";
import { botCreated } from "./product-events";

export interface BotDefaultsAnswer { defaults: NewBotDefaults; modelSelection: ModelSelection; suggestedName: string }

/** The saved New bot defaults, with the workspace's default AI when they name none; `named` also gives the bot a name. */
export function startingTemplate(answer: BotDefaultsAnswer, named: boolean): NewBotDefaults {
  const template = structuredClone(answer.defaults);
  const selection = template.profile.modelSelection;
  if (!selection || (selection.instanceId === "" && selection.model === "")) template.profile.modelSelection = answer.modelSelection;
  if (named) template.profile.name = template.profile.name?.trim() || answer.suggestedName;
  return template;
}

/** `name`, or the first "name 2", "name 3"… that no bot here has. */
export function freeName(name: string, bots: ReadonlyArray<Pick<Bot, "name">>): string {
  const taken = new Set(bots.map((bot) => bot.name.trim().toLowerCase()));
  if (!taken.has(name.trim().toLowerCase())) return name;
  for (let next = 2; ; next++) if (!taken.has(`${name} ${next}`.toLowerCase())) return `${name} ${next}`;
}

/** Who a new team bot reports to: the person chosen, else whoever every bot of its department reports to, else this
 * person. */
export function reportsToFor(chosen: string | null, section: string | undefined, bots: readonly Bot[], team: TeamPeople): string | null {
  if (chosen) return chosen;
  const department = bots.filter((bot) => !bot.hidden && (bot.section?.trim() || "") === (section?.trim() || ""));
  return departmentOwner(department, team)?.email ?? team.me?.email ?? null;
}

/** A bot just made joins the sidebar and, unless the caller keeps its own place, its chat opens: on a team's Cloud the
 * creator's own conversation, never the main chat every member reads. One that starts paused offers to swap it in. */
export function announceNewBot(dispatch: (action: Action) => void, bot: Bot, warnings: readonly string[],
  { preserveSelection = false, showThreads, source, role, paused }: { preserveSelection?: boolean; showThreads: boolean; source: BotSource; role?: string; paused?: boolean }) {
  botCreated(source, role);
  dispatch({ type: "botAdded", bot, preserveSelection });
  if (!preserveSelection && teamChats()) openBot(dispatch, bot, showThreads);
  if (warnings.length) dispatch({ type: "error", message: warnings.join("\n") });
  if (paused) showCreatedPaused(bot.id);
}

let nameAsker: (() => Promise<string | null>) | null = null;
/** Where New bot asks for the bot's name on a team (the dialog mounted with the app); null takes it away. */
export function setNewBotNameAsker(ask: (() => Promise<string | null>) | null): void { nameAsker = ask; }

export interface NewBotAppearanceChoice {
  name?: string;
  mascotBody?: BotBodyId;
  color?: MausColor;
  mascotBodyColor?: string | null;
  avatarUrl?: string | null;
  avatarCrop?: BotAvatarCrop;
  avatarZoom?: number;
  avatarFocusX?: number;
  avatarFocusY?: number;
}

let appearanceAsker: ((suggestedName?: string) => Promise<NewBotAppearanceChoice | null>) | null = null;
/** Interactive quick creator for choosing name, geometric shape, and color before creating a bot. */
export function setNewBotAppearanceAsker(
  ask: ((suggestedName?: string) => Promise<NewBotAppearanceChoice | null>) | null,
): void {
  appearanceAsker = ask;
}

/** A team's User makes a bot of their own, which takes the server's own defaults: its department, whom it answers to
 * and what it may do are an admin's. A paired device may not read the host's New bot defaults: the host applies them to
 * an empty request. Auto on this computer needs the person's own OK, so a bot whose defaults ask for it starts on Ask.
 * `name`: the person's own choice, in place of a suggested one. */
async function createNewBot(
  section: string | undefined,
  bots: readonly Bot[],
  team: TeamPeople | null,
  request: typeof api,
  name?: string,
  appearance?: NewBotAppearanceChoice,
) {
  const chosenName = appearance?.name?.trim() || name;
  const applyAppearancePatch = async (bot: Bot): Promise<Bot> => {
    if (!appearance) return bot;
    const patch: Record<string, unknown> = {};
    if (appearance.mascotBody) patch.mascotBody = appearance.mascotBody;
    if (appearance.color) patch.color = appearance.color;
    if (appearance.mascotBodyColor !== undefined) patch.mascotBodyColor = appearance.mascotBodyColor;
    if (appearance.avatarUrl !== undefined) patch.avatarUrl = appearance.avatarUrl;
    if (appearance.avatarCrop !== undefined) patch.avatarCrop = appearance.avatarCrop;
    if (appearance.avatarZoom !== undefined) patch.avatarZoom = appearance.avatarZoom;
    if (appearance.avatarFocusX !== undefined) patch.avatarFocusX = appearance.avatarFocusX;
    if (appearance.avatarFocusY !== undefined) patch.avatarFocusY = appearance.avatarFocusY;
    if (Object.keys(patch).length === 0) return bot;
    try {
      const updated = await request<{ bot?: Bot }>(`/api/bots/${bot.id}`, {
        method: "PATCH",
        body: JSON.stringify(patch),
      });
      return updated?.bot ? { ...bot, ...updated.bot } : { ...bot, ...patch } as Bot;
    } catch {
      return bot;
    }
  };
  if (team?.admin === false) {
    const { bot, paused } = await request<{ bot: Bot; paused?: true }>("/api/bots", { method: "POST", body: JSON.stringify(chosenName ? { name: chosenName } : {}) });
    return { bot: await applyAppearancePatch(bot), warnings: [] as string[], startsOnAsk: false, ...(paused ? { paused } : {}) };
  }
  if (typeof window !== "undefined" && window.ogb?.remoteClient?.active) {
    const { bot, paused } = await request<{ bot: Bot; paused?: true }>("/api/bots", { method: "POST", body: JSON.stringify({ ...(section === undefined ? {} : { section }), ...(chosenName ? { name: chosenName } : {}) }) });
    return { bot: await applyAppearancePatch(bot), warnings: [] as string[], startsOnAsk: false, ...(paused ? { paused } : {}) };
  }
  const template = startingTemplate(await request<BotDefaultsAnswer>("/api/bot-defaults"), true);
  template.profile.name = chosenName ?? freeName(template.profile.name!, bots);
  if (section !== undefined) template.profile.section = section;
  if (appearance?.mascotBody) template.profile.mascotBody = appearance.mascotBody;
  if (appearance?.color) template.profile.color = appearance.color;
  if (appearance?.mascotBodyColor !== undefined) template.profile.mascotBodyColor = appearance.mascotBodyColor;
  if (appearance?.avatarUrl !== undefined) template.profile.avatarUrl = appearance.avatarUrl;
  if (appearance?.avatarCrop !== undefined) template.profile.avatarCrop = appearance.avatarCrop;
  const draft = new BotCreationDraft(template, () => {}, request);
  if (
    appearance?.avatarZoom !== undefined ||
    appearance?.avatarFocusX !== undefined ||
    appearance?.avatarFocusY !== undefined
  ) {
    draft.patch({
      ...(appearance.avatarZoom !== undefined ? { avatarZoom: appearance.avatarZoom } : {}),
      ...(appearance.avatarFocusX !== undefined ? { avatarFocusX: appearance.avatarFocusX } : {}),
      ...(appearance.avatarFocusY !== undefined ? { avatarFocusY: appearance.avatarFocusY } : {}),
    });
  }
  const startsOnAsk = draft.bot.approvalMode === "auto" && draft.bot.computer === "local";
  if (startsOnAsk) draft.patch({ approvalMode: "ask" });
  const reportsTo = team ? reportsToFor(null, draft.bot.section, bots, team) ?? undefined : undefined;
  try {
    return { ...await createConfiguredBot(draft, request, undefined, undefined, undefined, reportsTo), startsOnAsk };
  } finally {
    draft.dispose();
  }
}

/** New bot: a bot made at once from the New bot defaults, with its chat open and ready for the first message. On a team
 * the person names it first, since everyone it is shared with reads that name. */
export async function makeNewBot(action: Extract<Action, { type: "newBot" }>, bots: readonly Bot[], dispatch: (action: Action) => void,
  showThreads: boolean, request: typeof api = api): Promise<void> {
  const team = currentTeamPeople();
  let name: string | undefined;
  let appearance: NewBotAppearanceChoice | undefined;
  if (team && nameAsker) {
    dispatch({ type: "botCreationPending", on: false });
    const asked = await nameAsker();
    if (asked === null) return;
    name = asked;
    dispatch({ type: "botCreationPending", on: true });
  } else if (appearanceAsker) {
    dispatch({ type: "botCreationPending", on: false });
    const picked = await appearanceAsker();
    if (picked === null) return;
    appearance = picked;
    name = picked.name;
    dispatch({ type: "botCreationPending", on: true });
  }
  let made: Awaited<ReturnType<typeof createNewBot>>;
  try {
    made = await createNewBot(action.section, bots, team, request, name, appearance);
  } catch (cause) {
    if (isBotLimitRefusal(cause)) return;
    const message = t("newBot.failed", { error: cause instanceof Error ? cause.message : String(cause) });
    if (action.onError) action.onError(message);
    else dispatch({ type: "error", message });
    return;
  }
  announceNewBot(dispatch, made.bot, made.warnings, { preserveSelection: action.preserveSelection, showThreads, source: "blank", paused: made.paused });
  if (made.startsOnAsk) dispatch({ type: "notice", notice: { kind: "note", botName: null, text: t("newBot.startsOnAsk", { name: made.bot.name }) } });
  action.onCreated?.(made.bot);
}
