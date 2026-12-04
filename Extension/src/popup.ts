// The toolbar popup: pair with a code from Clew's Settings, then show the last import.

import type { SaveAnswer, StatusAnswer, Status } from "./background";
import { isSaveable, pageToSave, readPage, saveMessageKey, type PageFacts } from "./articles";
import type { ListSource } from "./contract";
import { listNameKey } from "./lists";
import { siteOf, siteOrigins } from "./address";
import { isOwnSite } from "./reading";
import { asPairingCode } from "./pairing-code";

const t = (key: string, ...subs: string[]) => chrome.i18n.getMessage(key, subs) || key;
const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;

function describe(status: Status | undefined): string {
  if (!status) return t("statusWaiting");
  if (!status.ok) {
    if (status.problem === "unreachable") return t("statusOpenClew");
    if (status.problem === "revoked") return t("statusRevoked");
    if (status.problem === "turnedOff") return t("statusTurnedOff");
    return t("statusFailed");
  }
  const x = status.source === "extension.x";
  if (status.needsUpdate) return t(x ? "statusNeedsUpdateX" : "statusNeedsUpdate");
  return t(x ? "statusImportedX" : "statusImported", String(status.added ?? 0), String(status.listCount ?? 0));
}

/** "Off in Clew: X bookmarks" for the lists turned off in Clew's Settings. */
function describeOff(off: ListSource[] | undefined): string {
  const names = (off ?? []).flatMap((s) => {
    const key = listNameKey(s);
    return key ? [t(key)] : [];
  });
  return names.length ? t("listsOff", names.join(", ")) : "";
}

async function render(): Promise<void> {
  const answer = (await chrome.runtime.sendMessage({ type: "status" })) as StatusAnswer;
  $("unpaired").hidden = answer.paired;
  $("paired").hidden = !answer.paired;
  // A "turned off" from an earlier import: the line below says it while it is off, and
  // it is stale once it is on again (Gemini review).
  const wasOff = answer.status?.problem === "turnedOff" ? answer.status.source : undefined;
  $("statusLine").textContent = wasOff
    ? answer.listsOff?.includes(wasOff) ? "" : t("statusWaiting")
    : describe(answer.status);
  // Something to do about it (open Clew, pair again): marked as such.
  $("statusLine").classList.toggle("problem", !wasOff && answer.status?.ok === false);
  const off = describeOff(answer.listsOff);
  $("offLine").textContent = off;
  $("offLine").hidden = off === "";
  $("openWatchLater").hidden = answer.listsOff?.includes("extension.youtube") ?? false;
  // Save to Clew: for an http or https page, while Articles is on (SPEC "Articles").
  const tab = await activeTab();
  const articlesOff = answer.listsOff?.includes("extension.articles") ?? false;
  const shown = answer.paired && !articlesOff && isSaveable(tab?.url);
  // Shown again after Unpair or Articles off and on: as before saving (Gemini review).
  if (!shown) resetSave();
  $("article").hidden = !shown;
  $("pageTitle").textContent = tab?.title ?? "";
  $("pageSite").textContent = (tab?.url && siteOf(tab.url)) || "";
}

async function activeTab(): Promise<chrome.tabs.Tab | undefined> {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  return tab;
}

$("saveButton").addEventListener("click", async () => {
  const tab = await activeTab();
  if (tab?.id === undefined || !tab.url) return;
  const button = $<HTMLButtonElement>("saveButton");
  button.disabled = true;
  let page: PageFacts | undefined;
  try {
    // Allowed by the click on Clew's button (activeTab); a page Chrome keeps scripts
    // out of (its PDF viewer, its own pages) is saved from its address and tab title.
    const [frame] = await chrome.scripting.executeScript({ target: { tabId: tab.id }, func: readPage });
    page = frame?.result as PageFacts | undefined;
  } catch {
    page = undefined;
  }
  const article = pageToSave({ url: tab.url, tabTitle: tab.title ?? "", page });
  const answer = article
    ? ((await chrome.runtime.sendMessage({ type: "saveArticle", article }).catch(() => undefined)) as SaveAnswer | undefined)
    : undefined;
  const key = saveMessageKey(answer);
  said(key ? t(key) : "", answer?.ok === true ? "done" : "problem");
  // Saved (or already there): the line says so in the button's place.
  button.hidden = answer?.ok === true;
  button.disabled = false;
  if (answer?.ok === true && !article?.title.endsWith(".pdf")) await offerTracking(tab);
  if (answer?.ok === false && answer.problem === "turnedOff") await render();
});

/** The page's card as before saving: the button, no line, no tracking offer. */
function resetSave(): void {
  $("saveButton").hidden = false;
  $<HTMLButtonElement>("saveButton").disabled = false;
  $("track").hidden = true;
  said("", "done");
}

/** How saving (or tracking) went, under the page's title. */
function said(text: string, tone: "done" | "problem"): void {
  const line = $("saveLine");
  line.textContent = text;
  line.classList.toggle("done", tone === "done");
  line.classList.toggle("problem", tone === "problem");
}

/** After saving, "Track reading on medium.com" until Chrome allows it for that site
 * (SPEC "Tracking a site"): Chrome's own question, for that site only. */
async function offerTracking(tab: chrome.tabs.Tab): Promise<void> {
  const site = tab.url ? siteOf(tab.url) : undefined;
  if (!site || tab.id === undefined || isOwnSite(site)) return;
  const origins = siteOrigins(site);
  if (await chrome.permissions.contains({ origins })) return;
  const track = $<HTMLButtonElement>("trackButton");
  track.textContent = t("trackReading", site);
  $("trackHint").textContent = t("trackHint");
  $("track").hidden = false;
  const tabId = tab.id;
  track.onclick = () => {
    // Chrome asks only from the click itself: nothing awaited before this.
    void chrome.permissions.request({ origins }).then(async (granted) => {
      if (!granted) return;
      $("track").hidden = true;
      said(t("trackingOn", site), "done");
      await chrome.runtime.sendMessage({ type: "trackNow", tabId });
    });
  };
}

$("pairHint").textContent = t("pairHint");
$("codeLabel").textContent = t("codeLabel");
$<HTMLInputElement>("code").setAttribute("aria-label", t("codeLabel"));
$("pairButton").textContent = t("pairButton");
$("openWatchLater").textContent = t("openWatchLater");
$("saveButton").textContent = t("saveToClew");
$("forget").textContent = t("forget");

$<HTMLInputElement>("code").addEventListener("input", (event) => {
  const field = event.target as HTMLInputElement;
  field.value = asPairingCode(field.value);
});

$<HTMLFormElement>("pairForm").addEventListener("submit", async (event) => {
  event.preventDefault();
  const code = $<HTMLInputElement>("code").value.replace(/\D/g, "");
  if (code.length !== 6) {
    $("pairError").textContent = t("pairErrorCode");
    return;
  }
  $("pairError").textContent = "";
  const result = (await chrome.runtime.sendMessage({ type: "pair", code })) as { ok: boolean; problem?: string };
  if (result.ok) return render();
  $("pairError").textContent = result.problem === "code" ? t("pairErrorCode") : t("statusOpenClew");
});

$("openWatchLater").addEventListener("click", () => {
  chrome.tabs.create({ url: "https://www.youtube.com/playlist?list=WL" });
});

$("forget").addEventListener("click", async () => {
  await chrome.runtime.sendMessage({ type: "forget" });
  await render();
});

// A switch heard while the popup is open (the minute's check) shows at once.
chrome.storage.onChanged.addListener((changes, area) => {
  if (area === "local" && "listsOff" in changes) void render();
});

// Shown at once from what is kept, then again once Clew has been asked.
render().then(() => chrome.runtime.sendMessage({ type: "lists" })).then(render, () => {});
