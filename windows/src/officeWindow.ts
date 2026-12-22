// The Virtual Office window: the picture, the small bars over it, the whiteboard, the
// arcade machine and the call's buttons.
//
// The panel (main.ts) knows the team and owns the call: it tells this window who's here and
// what teammates do, and passes on what I do.

import { emitTo, listen } from "@tauri-apps/api/event";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { OfficeStore } from "./office";
import { RUN_H, RUN_W } from "./officeArcade";
import { drawOffice, onPlan } from "./officeDraw";
import { type Reaction, REACTIONS } from "./officeFun";
import { TUNE_LIST } from "./officeMusic";
import type { Facing, Person } from "./officePlan";
import { BH, BOARD_COLOURS, BW, type OfficeSignal, refNow } from "./officeShared";
import { Pix } from "./pix";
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
  if (office.screen?.k === "arcade") office.arcadeStep(refNow());
  renderBars();
  dirty = true;
}
setInterval(step, 1000 / 30);

// ------------------------------------------------------------------ the picture

const stage = $<HTMLCanvasElement>("stage"), g = stage.getContext("2d")!;
let dirty = false;
function fit(c: HTMLCanvasElement) {
  const r = c.getBoundingClientRect(), k = window.devicePixelRatio || 1, w = Math.round(r.width * k), h = Math.round(r.height * k);
  if (c.width !== w || c.height !== h) { c.width = w; c.height = h; }
  return { W: r.width, H: r.height, k };
}
function frame() {
  requestAnimationFrame(frame);
  if (!dirty) return;
  dirty = false;
  const { W, H, k } = fit(stage);
  g.setTransform(k, 0, 0, k, 0, 0);
  drawOffice(office, g, W, H, office.lastStep);
  drawScreen();
}
requestAnimationFrame(frame);

const at = (e: MouseEvent) => { const r = stage.getBoundingClientRect(); return onPlan((e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height); };
stage.addEventListener("mousemove", (e) => office.hover(at(e)));
stage.addEventListener("mouseleave", () => office.hover());
stage.addEventListener("click", (e) => { const p = at(e); if (p) office.click(p); });

const KEYS: Record<string, Facing> = { ArrowUp: "up", KeyW: "up", ArrowDown: "down", KeyS: "down", ArrowLeft: "left", KeyA: "left", ArrowRight: "right", KeyD: "right" };
for (const type of ["keydown", "keyup"] as const) document.addEventListener(type, (e) => {
  const down = type === "keydown", plain = !e.ctrlKey && !e.altKey && !e.metaKey;
  if (e.code === "Escape" && down) { if (!$("sounds").hidden) showSounds(false); else if (office.screen) office.closeScreen(); return; }
  if (office.screen) {
    if (office.screen.k !== "arcade" || !["Space", "ArrowUp", "KeyW"].includes(e.code)) return;
    if (!down) office.run.release(); else if (plain && !e.repeat) office.arcadePress();
    return e.preventDefault();
  }
  const way = KEYS[e.code];
  if (!way || (down && !plain)) return;
  if (down) office.keys.add(way); else office.keys.delete(way);
  e.preventDefault();
});
window.addEventListener("blur", () => { office.keys.clear(); office.run.release(); });

// ------------------------------------------------------------------ the bars and buttons

const choice = (act: string, emoji: string, text: string, on = false) => `<button class="choice${on ? " on" : ""}" data-do="${act}"><span>${emoji}</span>${esc(text)}</button>`;
const actions: Record<string, () => void> = {
  pet: () => office.carePet(1), feed: () => office.carePet(2), follow: () => office.callPet(),
  tune0: () => office.putOn(0), tune1: () => office.putOn(1), tune2: () => office.putOn(2), tune3: () => office.putOn(3),
  hush: () => office.muteMusic(!office.musicMuted), close: () => { office.prompt = undefined; },
  eat: () => office.eat(), toast: () => office.toast(), pull: () => office.pull(), build: () => office.build(), splash: () => office.splash(), stop: () => office.stopDoing(),
};
function promptBar() {
  if (!office.prompt) return "";
  let html: string;
  if (office.prompt === "pet") html = choice("pet", "❤️", "Pet") + choice("feed", "🦴", "Feed") + choice("follow", "🐾", office.petFollows === office.me ? "Stop following" : "Follow me");
  else {
    const on = office.tuneIn(office.musicZone).tune;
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
    castle: () => choice("build", "🏖️", "Add some sand"),
    swim: () => choice("splash", "💦", "Splash"),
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
  renderScreen();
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

// ------------------------------------------------------------------ the whiteboard and the arcade machine

const screenEl = $("screen"), hex = (c: number) => `#${c.toString(16).padStart(6, "0")}`, PENS = ["White", "Yellow", "Pink", "Green", "Blue"];
let screenKey = "";
/** The pen I draw with; undefined is the rubber. */
let pen: number | undefined = 0;
let sureToWipe = false;
const run = new Pix(RUN_W, RUN_H);

function renderScreen() {
  const s = office.screen, key = s ? (s.k === "board" ? `board${s.room}` : "arcade") : "";
  if (key !== screenKey) {
    screenKey = key;
    sureToWipe = false;
    screenEl.hidden = !s;
    screenEl.innerHTML = s ? `<div class="card"><header></header><div class="play ${s.k}"><canvas></canvas>${s.k === "arcade" ? `<div class="points"></div><div class="over" hidden></div>` : ""}</div></div>` : "";
    const play = screenEl.querySelector<HTMLElement>(".play");
    if (play && s) (s.k === "board" ? boardPointer : arcadePointer)(play);
  }
  if (!s) return;
  const header = screenEl.querySelector("header")!, close = `<button class="dot" data-screen="close" title="Close (Esc)" aria-label="Close">✕</button>`;
  if (s.k === "board") return put(header, sureToWipe
    ? `<b>Wipe the whole board for everyone?</b><small></small><button class="choice" data-screen="keep">Cancel</button><button class="danger" data-screen="wipe">Wipe Board</button>`
    : `<b>Room ${s.room} whiteboard</b><small>Everyone in the office can see it</small>${
      BOARD_COLOURS.map((c, i) => `<button class="pen${pen === i ? " on" : ""}" data-pen="${i}" title="${PENS[i]} pen" aria-label="${PENS[i]} pen"><i style="background:${hex(c)}"></i></button>`).join("")
    }<button class="dot${pen === undefined ? " on" : ""}" data-pen="" title="Rub out a line" aria-label="Rub out a line">${icon(`<path d="M8 20h12M5 15.500L14.500 6a2 2 0 0 1 2.800 0l2.700 2.700a2 2 0 0 1 0 2.800L12 19.500H9z"/>`)}</button><button class="dot" data-screen="sure" title="Wipe the whole board" aria-label="Wipe the whole board">${icon(`<path d="M4 7h16M9 7V4.500h6V7M6.500 7l1 13h9l1-13"/>`)}</button>${close}`, false);
  const best = office.arcadeBest, r = office.run;
  put(header, `<b>Rooftop Run</b><small>${best ? `Team best: ${best.score}${best.name ? ` by ${esc(best.name)}` : ""}` : "No team best yet"}</small>${close}`, false);
  put(screenEl.querySelector<HTMLElement>(".points")!, `<span>${r.score}</span><span>★ ${r.stars}</span>`, false);
  put(screenEl.querySelector<HTMLElement>(".over")!, r.phase === "running" ? "" : r.phase === "ready"
    ? "Jump from roof to roof<small>Click or press space to jump, hold to jump higher</small>"
    : `${office.beatBest ? `New team best: ${r.score}!` : `You got ${r.score}`}<small>Click or press space to play again</small>`);
}
screenEl.addEventListener("click", (e) => {
  const el = e.target as HTMLElement, act = el.closest<HTMLElement>("[data-screen]")?.dataset.screen, colour = el.closest<HTMLElement>("[data-pen]")?.dataset.pen, s = office.screen;
  if (el === screenEl || act === "close") office.closeScreen();
  if (act === "sure" || act === "keep") sureToWipe = act === "sure";
  if (act === "wipe" && s?.k === "board") { office.wipe(s.room); sureToWipe = false; }
  if (colour !== undefined) pen = colour ? Number(colour) : undefined;
  renderScreen();
});

function boardPointer(el: HTMLElement) {
  const mark = (e: PointerEvent) => {
    const s = office.screen, r = el.getBoundingClientRect();
    if (s?.k !== "board") return;
    // Every step of a quick stroke, not only one a frame.
    for (const p of e.getCoalescedEvents?.().length ? e.getCoalescedEvents() : [e]) {
      const x = ((p.clientX - r.left) / r.width) * BW, y = ((p.clientY - r.top) / r.height) * BH;
      if (pen === undefined) office.rub(s.room, x, y); else office.draw(s.room, x, y, pen);
    }
  };
  el.addEventListener("pointerdown", (e) => { if (e.button === 0) { try { el.setPointerCapture(e.pointerId); } catch { /* a made-up event */ } mark(e); } });
  el.addEventListener("pointermove", (e) => { if (e.buttons & 1) mark(e); });
  for (const type of ["pointerup", "pointercancel"] as const) el.addEventListener(type, () => office.endLine());
}
function arcadePointer(el: HTMLElement) {
  el.addEventListener("pointerdown", (e) => { if (e.button === 0) office.arcadePress(); });
  for (const type of ["pointerup", "pointercancel", "pointerleave"] as const) el.addEventListener(type, () => office.run.release());
}

/** The big board or the game, drawn after the office. */
function drawScreen() {
  const s = office.screen, c = screenEl.querySelector("canvas");
  if (!s || !c) return;
  if (s.k === "arcade") {
    const me = office.roster.find((p) => p.id === office.me);
    office.run.draw(run, office.me, me?.shirt ?? 0xff5c8a, office.lastStep);
    if (c.width !== RUN_W) { c.width = RUN_W; c.height = RUN_H; }
    c.getContext("2d")!.drawImage(run.canvas, 0, 0);
    return;
  }
  const { W, H, k } = fit(c), b = c.getContext("2d")!, scale = W / BW;
  b.setTransform(k, 0, 0, k, 0, 0);
  b.clearRect(0, 0, W, H);
  b.lineWidth = Math.max(2, 5 * scale);
  b.lineCap = b.lineJoin = "round";
  for (const line of office.shared.boards[s.room].ordered) {
    b.strokeStyle = hex(BOARD_COLOURS[line.c]);
    b.beginPath();
    b.moveTo(line.p[0] * scale, line.p[1] * scale);
    if (line.p.length === 2) b.lineTo(line.p[0] * scale + 0.1, line.p[1] * scale);
    for (let i = 2; i < line.p.length; i += 2) b.lineTo(line.p[i] * scale, line.p[i + 1] * scale);
    b.stroke();
  }
}

// ------------------------------------------------------------------ outside the app

// For a browser preview: `?demo` makes up a few teammates who do things, one of whom keeps
// changing rooms.
if (demo) void import("./officeDemo").then((d) => d.startDemo(office, (room) => { call = room; }));
