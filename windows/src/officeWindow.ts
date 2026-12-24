// The Virtual Office window: the picture, the small bars over it, what lies over it while
// I'm zoomed in on a game or a board, and the call's buttons.
//
// The panel (main.ts) knows the team and owns the call: it tells this window who's here and
// what teammates do, passes on what I do, and carries the coin and table tennis over the call.

import { emitTo, listen } from "@tauri-apps/api/event";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { OfficeStore } from "./office";
import { type CallMessage, listenToCall, nameFor } from "./officeCall";
import { startFlip } from "./officeCoin";
import { drawOffice, onPlan } from "./officeDraw";
import { ORNAMENTS, GIFTS } from "./officeFestive";
import { type Reaction, REACTIONS } from "./officeFun";
import { TUNE_LIST } from "./officeMusic";
import { type PetKind, petCall, petFood, petUncall } from "./officePets";
import { CHRISTMAS, type Facing, type Person } from "./officePlan";
import { type OfficeSignal, refNow } from "./officeShared";
import { pong, pongPeersChanged, pongReceive, pongStep, tableHost } from "./officeTable";
import { OfficeZoom } from "./officeZoom";
import { redrawSoundboard, soundboardCard, toggleFavourite } from "./soundboard";

const $ = <T extends HTMLElement = HTMLElement>(id: string) => document.getElementById(id) as T;
const esc = (s: string) => s.replace(/[&<>"]/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[ch]!);
export const office = new OfficeStore();
const demo = location.search.includes("demo");
const tell = (event: string, payload: unknown) => { if (!demo) void emitTo("main", event, payload); };
/** The room whose call I'm in. */
let call: number | undefined;

// ------------------------------------------------------------------ the panel

office.go = (room) => tell("office-go", { room });
office.sayHi = () => tell("office-hi", {});
office.send = (signal) => tell("office-send", signal);
interface Roster { me: string; people: Person[]; call?: number }
/** On screen, and told who's here. */
let shown = false, ready = false;
void listen<Roster>("office-roster", (e) => {
  office.me = e.payload.me;
  office.roster = e.payload.people;
  call = e.payload.call;
  ready = shown;
}).catch(() => {});
void listen<OfficeSignal[]>("office-signals", (e) => e.payload.forEach((s) => office.receive(s))).catch(() => {});
void listen("office-forget", () => location.reload()).catch(() => {});

// The coin and table tennis, over the call.
/** A flip that opened this window: shown once I'm in my room here. */
let flip: { name: string; heads: boolean } | undefined;
function heard(m: CallMessage, from: string) {
  if (m.t === "coin" && typeof m.heads === "boolean" && m.flip) {
    if (startFlip(m.heads, nameFor(from), m.flip)) flip = { name: nameFor(from), heads: m.heads };
  } else if (m.t.startsWith("pong")) pongReceive(m, from);
}
listenToCall(heard, pongPeersChanged);
tableHost.hears = () => office.atGame("tableTennis");
setInterval(() => { if (pong.a || pong.b) pongStep(); }, 1000 / 60);

/** While the office isn't on screen nothing moves, plays or is sent. */
async function look() {
  let on = true;
  if (!demo) try { const w = getCurrentWindow(); on = (await w.isVisible()) && !(await w.isMinimized()); } catch { on = true; }
  if (on !== shown) {
    shown = on;
    ready = demo;
    if (!on) {
      office.keys.clear();
      office.music.silence();
      office.closeScreen();
      tell("office-closed", {});
    }
  }
  if (shown && !ready) tell("office-open", {});
}
setInterval(() => void look(), 700);
window.addEventListener("focus", () => void look());
void look();

let sentMe = "";
function step() {
  if (!shown || !ready) return;
  office.step(refNow());
  const me = office.status, text = JSON.stringify(me);
  if (text !== sentMe) { sentMe = text; tell("office-me", me); }
  if (flip && office.walkers.has(office.me)) { office.showFlip(flip.name, flip.heads); flip = undefined; }
  if (office.screen?.k === "arcade") office.arcadeStep(refNow());
  renderBars();
  dirty = true;
}
setInterval(step, 1000 / 30);

// ------------------------------------------------------------------ the picture

const zoom = new OfficeZoom(office, $("screen"), $("notices"));
const stage = $<HTMLCanvasElement>("stage"), g = stage.getContext("2d")!;
let dirty = false;
/** While the view is anywhere but on the whole office, every frame counts. */
const moving = () => !!office.screen || office.camera.gliding(office.now());
function fit(c: HTMLCanvasElement) {
  const r = c.getBoundingClientRect(), k = window.devicePixelRatio || 1, w = Math.round(r.width * k), h = Math.round(r.height * k);
  if (c.width !== w || c.height !== h) { c.width = w; c.height = h; }
  return { W: r.width, H: r.height, k };
}
function frame() {
  requestAnimationFrame(frame);
  const again = !dirty;
  if (again && !(shown && moving())) return;
  dirty = false;
  const { W, H, k } = fit(stage);
  g.setTransform(k, 0, 0, k, 0, 0);
  // Close up only what's over the picture moves that smoothly.
  if (!again || office.camera.gliding(office.now())) drawOffice(office, g, W, H, office.lastStep, undefined, again);
  zoom.draw(office.now());
}
requestAnimationFrame(frame);

const at = (e: MouseEvent) => { const r = stage.getBoundingClientRect(); return onPlan((e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height); };
stage.addEventListener("mousemove", (e) => office.hover(at(e)));
stage.addEventListener("mouseleave", () => office.hover());
stage.addEventListener("click", (e) => { const p = at(e); if (p) office.click(p); });

const KEYS: Record<string, Facing> = { ArrowUp: "up", KeyW: "up", ArrowDown: "down", KeyS: "down", ArrowLeft: "left", KeyA: "left", ArrowRight: "right", KeyD: "right" };
for (const type of ["keydown", "keyup"] as const) document.addEventListener(type, (e) => {
  const down = type === "keydown", plain = !e.ctrlKey && !e.altKey && !e.metaKey;
  const way = KEYS[e.code];
  if (e.code === "Escape" && down && !$("sounds").hidden) return showSounds(false);
  if (down && !plain) return;
  if (office.zoomKey(e.code, down, e.repeat, way)) return e.preventDefault();
  if (!way) return;
  office.key(way, down);
  e.preventDefault();
});
window.addEventListener("blur", () => { for (const k of [...office.keys]) office.key(k, false); office.run.release(); });

// ------------------------------------------------------------------ the bars and buttons

const choice = (act: string, emoji: string, text: string, on = false) => `<button class="choice${on ? " on" : ""}" data-do="${act}"><span>${emoji}</span>${esc(text)}</button>`;
const withPet = (f: (k: PetKind) => void) => { const at = office.prompt; if (at?.k === "pet") f(at.pet); };
const actions: Record<string, () => void> = {
  pet: () => withPet((k) => office.carePet(k, 1)), feed: () => withPet((k) => office.carePet(k, 2)), follow: () => withPet((k) => office.callPet(k)),
  ...Object.fromEntries(ORNAMENTS.map((_, i) => [`hang${i + 1}`, () => office.hang(i + 1)])),
  gift: () => { const g = office.myGift; if (g) office.wearGift(!g.worn); else office.openGift(); },
  tune0: () => office.putOn(0), tune1: () => office.putOn(1), tune2: () => office.putOn(2), tune3: () => office.putOn(3),
  hush: () => office.muteMusic(!office.musicMuted), close: () => { office.prompt = undefined; },
  eat: () => office.eat(), toast: () => office.toast(), pull: () => office.pull(), build: () => office.build(), splash: () => office.splash(), spin: () => office.spin(), stop: () => office.stopDoing(),
};
function promptBar() {
  const at = office.prompt;
  if (!at) return "";
  let html: string;
  if (at.k === "pet") {
    const mine = office.pets.follows(at.pet) === office.me;
    html = choice("pet", "❤️", "Pet") + choice("feed", petFood(at.pet), "Feed") + choice("follow", "🐾", (mine ? petUncall : petCall)(at.pet));
  } else if (at.k === "tree") {
    const gift = office.myGift;
    html = ORNAMENTS.map((o, i) => choice(`hang${i + 1}`, o.emoji, o.name)).join("")
      + (!gift ? choice("gift", "🎁", "Open today's gift", true) : gift.kind === "cookie" ? "" : choice("gift", "🎁", `${gift.worn ? "Take off" : "Put on"} the ${GIFTS[gift.kind].short}`));
  } else {
    const on = office.tuneIn(3).tune;
    html = TUNE_LIST.map((t, i) => choice(`tune${i + 1}`, t.emoji, t.name, on === i + 1)).join("") + (on ? choice("tune0", "⏹", "Stop") : "")
      + choice("hush", office.musicMuted ? "🔇" : "🔊", office.musicMuted ? "Off for me" : "On for me");
  }
  return `${html}<button class="plain" data-do="close" title="Close" aria-label="Close">✕</button>`;
}
function doingBar() {
  const d = office.doing;
  if (!d?.arrived || office.prompt || office.screen) return "";
  const html = {
    fire: () => (d.item === "toast" ? `<b>Watch the colour…</b>${choice("eat", "😋", "Eat it")}` : choice("toast", "🍡", "Toast a marshmallow")),
    fish: () => choice("pull", "🎣", d.item === "bite" ? "Pull now!" : "Wait for a bite…", d.item === "bite"),
    castle: () => CHRISTMAS ? choice("build", "⛄️", "Add some snow") : choice("build", "🏖️", "Add some sand"),
    swim: () => choice("splash", "💦", "Splash"),
    skate: () => choice("spin", "⛸️", "Spin"),
  }[d.act]();
  return `${html}<button class="plain" data-do="stop">${d.act === "swim" ? "Get out" : "Stop"}</button>`;
}
const icon = (d: string) => `<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
const ICONS = {
  mic: icon(`<rect x="9" y="3" width="6" height="11" rx="3" fill="currentColor"/><path d="M5.5 11.5a6.5 6.5 0 0 0 13 0M12 18v3"/>`),
  muted: icon(`<rect x="9" y="3" width="6" height="11" rx="3" fill="currentColor"/><path d="M5.5 11.5a6.5 6.5 0 0 0 13 0M12 18v3M4 3l16 18"/>`),
  hand: icon(`<path d="M7 12V6.5a1.5 1.5 0 0 1 3 0V11V4.5a1.5 1.5 0 0 1 3 0V11V5.5a1.5 1.5 0 0 1 3 0V12V8.5a1.5 1.5 0 0 1 3 0V15a6 6 0 0 1-6 6h-1a6 6 0 0 1-5-2.7L4 14.5a1.5 1.5 0 0 1 2.4-1.8L7 13.500z"/>`),
  share: icon(`<rect x="3" y="4.500" width="18" height="12.500" rx="2"/><path d="M8 21h8M12 14V8M9.500 10.300L12 7.800l2.500 2.500"/>`),
  sounds: icon(`<path d="M9 18V6l10-2v12"/><circle cx="6.500" cy="18" r="2.500" fill="currentColor"/><circle cx="16.500" cy="16" r="2.500" fill="currentColor"/>`),
};
function callButtons() {
  const me = office.roster.find((p) => p.id === office.me), off = call ? "" : " disabled";
  const button = (act: string, pic: string, colour: string | false | undefined, help: string) =>
    `<button class="round ${call && colour ? colour : ""}" data-act="${act}" title="${call ? help : "Join a room first"}" aria-label="${help}"${off}>${pic}</button>`;
  return button("mute", me?.muted ? ICONS.muted : ICONS.mic, me?.muted && "orange", me?.muted ? "Unmute" : "Mute")
    + button("hand", ICONS.hand, me?.hand && "yellow", me?.hand ? "Lower your hand" : "Raise your hand to talk next")
    + button("share", ICONS.share, me?.sharing && "green", me?.sharing ? "Stop sharing" : "Share your screen")
    + `<button class="round ${$("sounds").hidden ? "" : "blue"}" data-act="sounds" title="Soundboard" aria-label="Soundboard">${ICONS.sounds}</button>`;
}
/** Only what changed is put on the page again. */
const drawn = new WeakMap<HTMLElement, string>();
function put(el: HTMLElement, html: string, hides = true) {
  if (drawn.get(el) === html) return;
  drawn.set(el, html);
  el.innerHTML = html;
  if (hides) el.hidden = !html;
}
function renderBars() {
  put($("prompt"), promptBar());
  put($("doing"), doingBar());
  put($("call"), callButtons(), false);
  put($("caption"), esc(office.caption), false);
  zoom.render(office.now());
}
$("reactions").innerHTML = REACTIONS.map((r) => `<button data-react="${r.id}" title="${r.help}" aria-label="${r.help}">${r.emoji}</button>`).join("");

// The bars change under the pointer (a fish bites!), so they answer the press, not the click.
for (const type of ["pointerdown", "click"] as const) document.addEventListener(type, (e) => {
  const el = (e.target as HTMLElement).closest<HTMLElement>("[data-do]"), mouse = e as MouseEvent;
  if (!el || mouse.button !== 0 || (type === "click" && mouse.detail > 0)) return; // detail 0: pressed with the keyboard
  actions[el.dataset.do!]();
  renderBars();
});
document.addEventListener("click", (e) => {
  const el = e.target as HTMLElement, sounds = $("sounds");
  const reaction = el.closest<HTMLElement>("[data-react]")?.dataset.react, act = el.closest<HTMLElement>("[data-act]")?.dataset.act, sb = el.closest<HTMLElement>("[data-action]");
  if (reaction) office.react(reaction as Reaction);
  if (act && act !== "sounds") tell("office-act", { act });
  if (sb) {
    const { action, id } = sb.dataset;
    if (action === "sb-fav") { toggleFavourite(id!); redrawSoundboard(sounds.querySelector<HTMLElement>(".sb-grid")!); } else tell("office-act", { act: action, id });
    return;
  }
  if (act === "sounds") showSounds(!!sounds.hidden); else if (!sounds.contains(el)) showSounds(false);
  renderBars();
});
function showSounds(on: boolean) {
  const el = $("sounds");
  if (on) el.innerHTML = soundboardCard(call);
  el.hidden = !on;
}

// ------------------------------------------------------------------ outside the app

// For a browser preview: `?demo` makes up a few teammates who do things, one of whom keeps
// changing rooms.
if (demo) void import("./officeDemo").then((d) => d.startDemo(office, (room) => { call = room; }, heard));
