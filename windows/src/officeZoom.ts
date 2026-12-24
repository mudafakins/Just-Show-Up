// What lies over the picture while I'm zoomed in on a game or a board: the thing itself in
// fine detail, a slim bar with names, scores and buttons, and small notes at the top. Esc, a
// click beside it or walking off glides back out. The same as the Mac app's OfficeZoom.swift.

import type { OfficeStore, Screen } from "./office";
import { inRoom, me as callMe } from "./officeCall";
import { RUN_H, RUN_W } from "./officeArcade";
import { placeIn, thingAt } from "./officeCamera";
import { coin, drawCoin, flipCoin } from "./officeCoin";
import { nearPlayer } from "./officeDraw";
import { type Dart, DART_FLIGHT, DART_NUMBERS, dartScore, dartSway, dartTotal, DISCS, FourGame } from "./officeGames";
import { type Block, CHRISTMAS, idiv, type P } from "./officePlan";
import { BH, BOARD_COLOURS, BW } from "./officeShared";
import { CLOSE, drawClose, isPlayer, isSideB, K, type Level, LEVELS, overTable, PONG, pong, pongAgain, pongColor, pongName, pongPlay, pongPlayComputer, pongPointer, pongSwing, vsComputer } from "./officeTable";
import { mix, Pix } from "./pix";

const LEVEL_NAMES = Object.keys(LEVELS) as Level[];
const esc = (s: string) => s.replace(/[&<>"]/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[ch]!);
const hex = (c: number) => `#${c.toString(16).padStart(6, "0")}`;
const PENS = ["White", "Yellow", "Pink", "Green", "Blue"];

// ------------------------------------------------------------------ finer pictures

/** The four in a row table at four times the detail, with the disc that's falling and the one in my hand. */
function fourClose(m: Pix, g: FourGame, hover: number | undefined, age: number, t: number) {
  const top = 32, at = (c: number, r: number): [number, number] => [8 + c * 24 + 12, top + 10 + (FourGame.rows - 1 - r) * 21 + 9];
  const disc = (x: number, y: number, side: number) => { m.ellipse(x, y, 9, 9, DISCS[side]); m.ellipse(x, y, 6, 6, mix(DISCS[side], 0x401020, 0.2)); m.ellipse(x, y, 5, 5, DISCS[side]); };
  m.g.clearRect(0, 0, m.w, m.h);
  for (const x of [12, 152]) { m.rect(x, top + 118, 20, 50, 0x5c4a3c); m.rect(x + 2, top + 118, 16, 48, 0xab8659); m.rect(x - 8, top + 160, 36, 14, 0x5c4a3c); m.rect(x - 6, top + 162, 32, 10, 0xab8659); }
  m.soft(0, top, 184, 148, 0x5c4a3c); m.soft(2, top + 2, 180, 144, 0xd6b588); m.rect(6, top + 3, 172, 3, 0xebd4ae); m.rect(3, top + 136, 178, 9, 0xab8659);
  for (let c = 0; c < FourGame.columns; c++) for (let r = 0; r < FourGame.rows; r++) { const [x, y] = at(c, r); m.ellipse(x, y, 10, 10, 0xab8659); m.ellipse(x, y, 9, 9, 0x4a3a2e); }
  const last = g.moves[g.moves.length - 1];
  g.stacks.forEach((stack, c) => stack.forEach((side, r) => {
    const [x, y] = at(c, r), fallen = 16 + 620 * age * age;
    if (c === last && r === stack.length - 1 && fallen < y) {
      // On its way down: seen through the holes.
      if (fallen < top) return disc(x, Math.trunc(fallen), side);
      const holes = Array.from({ length: FourGame.rows }, (_, k) => at(c, k)[1]);
      return disc(x, holes.reduce((a, b) => (Math.abs(b - fallen) < Math.abs(a - fallen) ? b : a)), side);
    }
    disc(x, y, side);
  }));
  if (age > 0.5 && Math.trunc(t * 4) % 2 === 0) for (const s of g.line) { const [x, y] = at(s.c, s.r); m.ellipse(x, y, 9, 9, 0xffffff); m.ellipse(x, y, 6, 6, DISCS[g.stacks[s.c][s.r]]); }
  if (hover !== undefined && g.stacks[hover].length < FourGame.rows) disc(at(hover, 0)[0], 16 + Math.round(2 * Math.sin(t * 5)), g.turn);
}

/** The dartboard at four times the detail, with its numbers. */
let dartsPicture: Pix | undefined;
function dartsClose(): Pix {
  if (dartsPicture) return dartsPicture;
  const m = (dartsPicture = new Pix(192, 192)), c = 95.5, R = 68;
  m.ellipse(96, 96, 95, 95, 0x2a1a24); m.ellipse(96, 96, 92, 92, 0xebd4ae); m.ellipse(96, 96, 86, 86, 0x4a433d);
  for (let y = 20; y < 172; y++) for (let x = 20; x < 172; x++) {
    const dx = (x - c) / R, dy = (y - c) / R, r = Math.hypot(dx, dy);
    if (r > 1) continue;
    const odd = Math.trunc(((Math.atan2(dx, -dy) / (2 * Math.PI) + 1.025) % 1) * 20) % 2 === 0;
    const ring = (r >= 0.56 && r <= 0.66) || r >= 0.9;
    m.rect(x, y, 1, 1, r <= 0.055 ? 0xb5524a : r <= 0.12 ? 0x6c8562 : ring ? (odd ? 0xb5524a : 0x6c8562) : odd ? 0x3a3440 : 0xf2e6c8);
  }
  DART_NUMBERS.forEach((n, i) => {
    const a = (i / 20) * 2 * Math.PI, s = `${n}`;
    m.text(s, Math.round(c + Math.sin(a) * 77) - idiv(s.length * 4 - 1, 2), Math.round(c - Math.cos(a) * 77) - 2, 0xffffff);
  });
  return m;
}

/** The darts in the board, and my aim, on a board `R` wide each way round `c`. */
function drawDarts(g: CanvasRenderingContext2D, darts: Dart[], aim: P | undefined, c: number, R: number, t: number) {
  g.lineCap = "round";
  for (const d of darts) {
    const q = Math.min(1, Math.max(0, (t - d.at) / DART_FLIGHT)), big = ((1 + (1 - q) * 2.2) * R) / 176;
    const x = c + d.x * R, y = c + d.y * R + (((1 - q) * 150 - Math.sin(Math.PI * q) * 26) * R) / 176;
    for (const [wide, colour] of [[8, "#1f1a33"], [4.5, "#d9e0f2"]] as const) {
      g.lineWidth = wide * big; g.strokeStyle = colour;
      g.beginPath(); g.moveTo(x, y); g.lineTo(x + 14 * big, y + 21 * big); g.stroke();
    }
    g.beginPath(); g.moveTo(x + 13 * big, y + 19 * big); g.lineTo(x + 30 * big, y + 28 * big); g.lineTo(x + 20 * big, y + 40 * big); g.closePath();
    g.fillStyle = "#ff8c33"; g.fill(); g.lineWidth = 1.5; g.strokeStyle = "#1f1a33"; g.stroke();
  }
  if (!aim || darts.length >= 3) return;
  const x = c + aim.x * R, y = c + aim.y * R;
  for (const [wide, colour] of [[5.5, "rgba(0,0,0,0.7)"], [2.5, "#ffd60a"]] as const) { g.lineWidth = wide; g.strokeStyle = colour; g.beginPath(); g.arc(x, y, 11, 0, Math.PI * 2); g.stroke(); }
  g.fillStyle = "#ffd60a"; g.beginPath(); g.arc(x, y, 2.5, 0, Math.PI * 2); g.fill();
}

/** The coin's stand at four times the detail: 56 × 112. */
let standPicture: Pix | undefined;
function standClose(): Pix {
  if (standPicture) return standPicture;
  const m = new Pix(56, 112), wood = CHRISTMAS ? 0x9a5f38 : 0xab8659, light = mix(wood, 0xffffff, 0.3), cloth = CHRISTMAS ? 0xa8323a : 0x6c8562;
  m.rect(21, 58, 14, 40, wood); m.rect(22, 58, 3, 40, light); m.ellipse(28, 74, 10, 5, wood); m.ellipse(26, 72, 5, 2, light); m.rect(18, 90, 20, 5, wood);
  m.soft(6, 95, 44, 13, mix(wood, 0x201008, 0.25)); m.rect(8, 96, 40, 2, light);
  m.soft(3, 40, 50, 20, cloth); m.ellipse(28, 45, 24, 6, mix(cloth, 0xffffff, 0.28)); m.ellipse(28, 46, 19, 4, mix(cloth, 0x200810, 0.2));
  m.rect(3, 54, 50, 2, 0xe8b84a); for (let x = 5; x < 52; x += 5) m.rect(x, 56, 2, 5, 0xe8b84a);
  return (standPicture = m.outlined(0x3e2a20));
}

/** The arcade machine at four times the detail: 160 × 160, with a dark hole for the game. */
let arcadePicture: Pix | undefined;
function arcadeClose(): Pix {
  if (arcadePicture) return arcadePicture;
  const m = new Pix(160, 160), dark = 0x4a433d, trim = CHRISTMAS ? 0xa8323a : 0xcc8765, other = CHRISTMAS ? 0x2f6b47 : 0x93ab87;
  m.soft(3, 3, 154, 153, 0xd6b588); m.rect(4, 4, 5, 150, 0xebd4ae); m.rect(150, 4, 5, 150, 0xab8659);
  m.soft(6, 6, 148, 20, dark); m.rect(8, 8, 144, 16, 0x22284a);
  [..."ROOFTOP RUN"].forEach((ch, i) => { const one = new Pix(4, 5); one.text(ch, 0, 0, [0xffd84d, 0xff8fae, 0x7fe0c0][i % 3]); m.blit(one.bigger(2), 37 + i * 8, 11); });
  for (let i = 0; i < 4; i++) { m.rect(14 + i * 5, 15, 3, 3, [0xff5c8a, 0xffd84d][i % 2]); m.rect(128 + i * 5, 15, 3, 3, [0xffd84d, 0xff5c8a][i % 2]); }
  m.rect(6, 28, 148, 86, 0x1c1a22); m.rect(6, 28, 148, 2, 0x5f574f);
  m.rect(3, 115, 154, 22, trim); m.rect(3, 115, 154, 3, mix(trim, 0xffffff, 0.35)); m.rect(3, 134, 154, 3, mix(trim, 0x200810, 0.35));
  m.ellipse(34, 128, 10, 4, 0x35302f); m.rect(32, 112, 4, 15, 0xc4cbe0); m.ellipse(34, 110, 6, 6, 0x3e2a20); m.ellipse(34, 110, 5, 5, 0xffd84d); m.rect(31, 107, 2, 2, 0xffffff);
  for (const [x, c] of [[104, other], [124, 0xffd84d]]) { m.ellipse(x, 126, 8, 5, 0x3e2a20); m.ellipse(x, 124, 7, 4, c); m.ellipse(x - 2, 123, 2, 1, 0xffffff); }
  m.rect(60, 142, 40, 12, 0xab8659); m.rect(74, 145, 12, 6, dark); m.rect(79, 146, 2, 4, 0xe8b84a);
  return (arcadePicture = m.outlined(0x3e2a20));
}

// ------------------------------------------------------------------ over the picture

const icon = (d: string) => `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
const RUBBER = icon(`<path d="M8 20h12M5 15.500L14.500 6a2 2 0 0 1 2.800 0l2.700 2.700a2 2 0 0 1 0 2.800L12 19.500H9z"/>`), BIN = icon(`<path d="M4 7h16M9 7V4.500h6V7M6.500 7l1 13h9l1-13"/>`);
const pill = (act: string, text: string, primary = false) => `<button class="pill${primary ? " primary" : ""}" data-zoom="${act}">${esc(text)}</button>`;

export class OfficeZoom {
  private key = "";
  private sureToWipe = false;
  /** Choosing how good the computer is. */
  private choosing = false;
  /** Where my pointer is over the thing, as parts of its width and height. */
  private pointer?: P;
  private readonly run = new Pix(RUN_W, RUN_H);
  private readonly four = new Pix(184, 208);
  private readonly table = new Pix(CLOSE.w * K, CLOSE.h * K);
  private readonly drawn = new WeakMap<HTMLElement, string>();
  private readonly office: OfficeStore;
  private readonly area: HTMLElement;
  private readonly notices: HTMLElement;

  constructor(office: OfficeStore, area: HTMLElement, notices: HTMLElement) {
    this.office = office;
    this.area = area;
    this.notices = notices;
    area.addEventListener("click", (e) => {
      const el = e.target as HTMLElement, act = el.closest<HTMLElement>("[data-zoom]")?.dataset.zoom, colour = el.closest<HTMLElement>("[data-pen]")?.dataset.pen;
      if (colour !== undefined) office.pen = colour ? Number(colour) : undefined;
      if (act) this.press(act);
      this.render(office.lastStep);
    });
    notices.addEventListener("click", (e) => { if ((e.target as HTMLElement).closest("[data-invite]")) office.watchFlip(); });
  }

  private press(act: string) {
    const s = this.office.screen;
    if (act !== "computer") this.choosing = false;
    if (LEVEL_NAMES.includes(act as Level)) return pongPlayComputer(act as Level);
    ({
      close: () => this.office.closeScreen(),
      sure: () => { this.sureToWipe = true; }, keep: () => { this.sureToWipe = false; },
      wipe: () => { if (s?.k === "board") this.office.wipe(s.room); this.sureToWipe = false; },
      flip: flipCoin, sit: () => this.office.sitAtFour(), new: () => this.office.newFour(),
      play: pongPlay, again: pongAgain, computer: () => { this.choosing = !this.choosing; },
    } as Record<string, () => void>)[act]?.();
  }

  private put(el: HTMLElement | null, html: string) {
    if (!el || this.drawn.get(el) === html) return;
    this.drawn.set(el, html);
    el.innerHTML = html;
  }

  /** What's shown: still there while the view glides out. */
  private seen(t: number): Screen | undefined { return this.office.screen ?? (this.office.camera.near(t) > 0.01 ? this.office.camera.on : undefined); }

  /** The right things over the picture, and their words up to date. */
  render(t: number) {
    const s = this.seen(t), key = JSON.stringify(s ?? "");
    if (key !== this.key) {
      this.key = key;
      this.sureToWipe = this.choosing = false;
      this.pointer = undefined;
      const what = s && (s.k === "game" ? s.game : s.k);
      this.area.innerHTML = s ? `<canvas></canvas><div class="play ${what}">${what === "arcade" ? `<div class="game"><div class="points"></div><div class="over"></div></div>` : ""}</div><div class="slim"></div>` : "";
      const play = this.area.querySelector<HTMLElement>(".play");
      if (play) this.listen(play);
    }
    this.put(this.notices, this.notes());
    if (!s) return;
    this.put(this.area.querySelector(".slim"), this.bar(s));
    if (s.k === "arcade") this.arcadeWords();
  }

  /** At the top: a coin a teammate is flipping, and who's talking or has a hand up while I'm zoomed in. */
  private notes() {
    const o = this.office, note = (emoji: string, text: string) => `<span>${emoji}</span>${esc(text)}`;
    return (o.coinInvite ? `<button class="note" data-invite>${note("🪙", `${o.coinInvite} is flipping the coin · click to watch`)}</button>` : "")
      + (o.screen ? o.heardNow.map((h) => `<div class="note">${note(h.hand ? "✋" : "💬", `${h.name}${h.hand ? " has a hand up" : " is talking"}`)}</div>`).join("") : "");
  }

  private bar(s: Screen) {
    const leave = this.office.playingGame ? "Leave the game (Esc)" : "Zoom out (Esc)";
    return `${this.words(s)}<button class="dot" data-zoom="close" title="${leave}" aria-label="${leave}">✕</button>`;
  }
  private words(s: Screen): string {
    const best = (b?: { score: number; name?: string }) => `<small>${b ? `Team best: ${b.score}${b.name ? ` by ${esc(b.name)}` : ""}` : "No team best yet"}</small>`;
    if (s.k === "board") return this.sureToWipe
      ? `<b>Wipe the whole board for everyone?</b>${pill("keep", "Cancel")}<button class="danger" data-zoom="wipe">Wipe Board</button>`
      : `<b>Whiteboard</b>${
        BOARD_COLOURS.map((c, n) => `<button class="pen${this.office.pen === n ? " on" : ""}" data-pen="${n}" title="${PENS[n]} pen" aria-label="${PENS[n]} pen"><span style="background:${hex(c)}"></span></button>`).join("")
      }<button class="dot${this.office.pen === undefined ? " on" : ""}" data-pen="" title="Rub out a line" aria-label="Rub out a line">${RUBBER}</button><button class="dot" data-zoom="sure" title="Wipe the whole board" aria-label="Wipe the whole board">${BIN}</button>`;
    if (s.k === "arcade") return `<b>Rooftop Run</b>${best(this.office.best("arcade"))}`;
    if (s.game === "coin") return `<b>${coin.by ? `${esc(coin.by)} flipped${coin.landed ? `: ${coin.heads ? "Heads" : "Tails"}` : "…"}` : "Heads or tails?"}</b>${pill("flip", "Flip", true)}`;
    if (s.game === "darts") return `<b>${this.dartWords()}</b>${best(this.office.best("darts"))}`;
    return s.game === "four" ? this.fourWords() : this.tableWords();
  }

  private arcadeWords() {
    const r = this.office.run, over = this.area.querySelector<HTMLElement>(".over")!;
    this.put(this.area.querySelector(".points"), `<span>${r.score}</span><span>★ ${r.stars}</span>`);
    this.put(over, r.phase === "running" ? "" : r.phase === "ready" ? "Jump from roof to roof<small>Click or press space, hold to jump higher</small>"
      : `${this.office.beatBest ? `New team best: ${r.score}!` : `You got ${r.score}`}<small>Click or press space to play again</small>`);
    over.hidden = r.phase === "running";
  }

  private fourWords() {
    const o = this.office, g = o.four, mine = o.myFourSide, full = !!o.fourSeat(0) && !!o.fourSeat(1);
    const name = (side: number) => { const id = o.fourSeat(side); return !id ? "Empty seat" : id === o.me ? "You" : esc(o.walkers.get(id)?.person.name ?? "Teammate"); };
    const seat = (side: number) => `<span class="seat${o.fourSeat(side) ? "" : " empty"}"><i style="background:${hex(DISCS[side])}"></i>${name(side)}</span>`;
    const status = g.winner !== undefined ? (g.winner === mine ? "You win!" : `${name(g.winner)} wins!`) : g.over ? "A draw"
      : !full ? (mine === undefined ? "Four in a row wins" : "Waiting for someone to join…") : g.turn === mine ? "Your turn" : `${name(g.turn)}'s turn`;
    return `${seat(0)}${seat(1)}<small>${status}</small>${mine !== undefined && g.over ? pill("new", "Play again", true) : mine === undefined && !full ? pill("sit", "Play", true) : ""}`;
  }

  private dartWords() {
    const all = this.office.darts, total = dartTotal(all);
    if (all.length === 3 && this.office.clock - all[2].at > 0.5) return `${this.office.beatDarts ? `New team best: ${total}!` : `You got ${total}.`} Click to play again`;
    return all.length ? `${all.map((d) => dartScore(d.x, d.y)).join(" + ")} = ${total}` : "Click to throw, three darts";
  }

  private tableWords() {
    const both = !!pong.a && !!pong.b, here = inRoom(), mine = isPlayer(), turned = isSideB();
    const seat = (id: string) => `<span class="seat"><i style="background:${esc(pongColor(id))}"></i>${esc(pongName(id))}</span>`;
    // Mine on the left, as my end is nearest.
    const [near, far, a, b] = turned ? [pong.b, pong.a, pong.scoreB, pong.scoreA] : [pong.a, pong.b, pong.scoreA, pong.scoreB];
    const names = both ? `${seat(near!)}<b class="score">${a} : ${b}</b>${seat(far!)}` : "";
    const status = pong.phase === "over" && pong.winner ? (pong.winner === callMe() ? "You win! 🏓" : `${esc(pongName(pong.winner))} wins!`)
      : !both ? (mine ? "Waiting for someone to join…" : pong.a ? `${esc(pongName(pong.a))} is waiting` : here ? "Play a teammate" : "The call is connecting")
      : !mine ? "Watching" : pong.phase === "serving" && pong.server ? (pong.server === callMe() ? "Your serve: click" : `${esc(pongName(pong.server))} serves`)
      : `Move the mouse, click to hit · first to ${PONG.win}`;
    if (this.choosing && !pong.a && !pong.b) return `<small>How good?</small>${LEVEL_NAMES.map((l) => pill(l, l)).join("")}`;
    const buttons = mine ? (pong.phase === "over" && both ? pill("again", "Play again", true) : "")
      : (here && (!both || vsComputer()) ? pill("play", "Play", true) : "") + (!pong.a && !pong.b ? pill("computer", "Computer") : "");
    return `${names}<small>${status}</small>${buttons}`;
  }

  // ---------------------------------------------------------------- playing

  /** The hand sways round the pointer. */
  private aim(t: number): P | undefined {
    const s = dartSway(t), p = this.pointer;
    return p && { x: ((p.x - 0.5) * 192) / 68 + s.x, y: ((p.y - 0.5) * 192) / 68 + s.y };
  }
  private column(): number | undefined {
    const c = this.pointer ? Math.floor((this.pointer.x * 184 - 8) / 24) : -1;
    return c >= 0 && c < FourGame.columns ? c : undefined;
  }
  /** Where the thing is over the picture just now. */
  private place(s: Screen, t: number): Block { return placeIn(this.office.camera.view(t), thingAt(s), this.area.clientWidth); }

  private listen(el: HTMLElement) {
    const o = this.office;
    const part = (e: PointerEvent): P | undefined => {
      if (!o.screen) return;
      const box = this.area.getBoundingClientRect(), r = this.place(o.screen, o.now());
      return { x: (e.clientX - box.left - r.x) / r.w, y: (e.clientY - box.top - r.y) / r.h };
    };
    const mark = (e: PointerEvent) => {
      const s = o.screen;
      if (s?.k !== "board") return;
      // Every step of a quick stroke, not only one a frame.
      for (const each of e.getCoalescedEvents?.().length ? e.getCoalescedEvents() : [e]) {
        const p = part(each)!;
        if (o.pen === undefined) o.rub(s.room, p.x * BW, p.y * BH); else o.draw(s.room, p.x * BW, p.y * BH, o.pen);
      }
    };
    el.addEventListener("pointermove", (e) => {
      const p = (this.pointer = part(e));
      if (o.screen?.k === "board" && e.buttons & 1) mark(e);
      if (p && o.atGame("tableTennis")) pongPointer(overTable({ x: CLOSE.x + p.x * CLOSE.w, y: CLOSE.y + p.y * CLOSE.h }, isSideB()));
    });
    el.addEventListener("pointerdown", (e) => {
      const s = o.screen;
      if (e.button !== 0 || !s) return;
      this.pointer = part(e);
      if (s.k === "board") { try { el.setPointerCapture(e.pointerId); } catch { /* a made-up event */ } return mark(e); }
      if (s.k === "arcade") return o.arcadePress();
      if (s.game === "coin") flipCoin();
      // Anywhere hits; someone who isn't playing zooms out, unless there's a match to watch.
      if (s.game === "tableTennis") { if (isPlayer()) pongSwing(); else if (!pong.a || !pong.b) o.closeScreen(); }
      if (s.game === "four") { const c = this.column(); if (c !== undefined) o.dropFour(c); }
      if (s.game === "darts") { const a = this.aim(o.now()); if (a) o.throwDart(a.x, a.y); }
    });
    for (const type of ["pointerup", "pointercancel"] as const) el.addEventListener(type, () => { o.endLine(); o.run.release(); });
    el.addEventListener("pointerleave", () => { this.pointer = undefined; o.run.release(); });
  }

  /** The thing itself, drawn as finely as the screen allows, right on top of its small self. */
  draw(t: number) {
    const s = this.seen(t), c = this.area.querySelector("canvas"), shown = this.office.camera.shown(t);
    this.area.style.opacity = `${shown}`;
    this.area.classList.toggle("live", !!this.office.screen && shown > 0.5);
    if (!s || !c || shown === 0 || JSON.stringify(s) !== this.key) return;
    const W = this.area.clientWidth, H = this.area.clientHeight, k = window.devicePixelRatio || 1, r = this.place(s, t), g = c.getContext("2d")!;
    // A tossed coin goes well over its stand, and all of the view plays table tennis.
    const all = { x: 0, y: 0, w: W, h: H }, px = r.w / 14, what = s.k === "game" ? s.game : s.k;
    const over = what === "coin" ? all : r, hit = what === "tableTennis" ? all : what === "coin" ? { x: r.x - 14 * px, y: r.y - 14 * px, w: r.w + 28 * px, h: r.h + 28 * px } : r;
    for (const [el, b] of [[c, over], [this.area.querySelector<HTMLElement>(".play")!, hit]] as const) Object.assign(el.style, { left: `${b.x}px`, top: `${b.y}px`, width: `${b.w}px`, height: `${b.h}px` });
    const w = Math.round(over.w * k), h = Math.round(over.h * k);
    if (c.width !== w || c.height !== h) { c.width = w; c.height = h; }
    g.setTransform(k, 0, 0, k, 0, 0);
    g.clearRect(0, 0, over.w, over.h);
    g.imageSmoothingEnabled = false;
    if (s.k === "arcade") {
      const me = this.office.roster.find((p) => p.id === this.office.me), q = r.w / 160;
      this.office.run.draw(this.run, this.office.me, me?.shirt ?? 0xff5c8a, t);
      g.drawImage(arcadeClose().canvas, 0, 0, r.w, r.h);
      return g.drawImage(this.run.canvas, 8 * q, 30.35 * q, 144 * q, 81.3 * q);
    }
    if (s.k === "board") return this.drawBoard(g, s.room, r.w, r.h);
    if (s.game === "tableTennis") { drawClose(this.table, nearPlayer(this.office, t)); return g.drawImage(this.table.canvas, 0, 0, r.w, r.h); }
    if (s.game === "four") {
      const o = this.office, f = o.four, may = o.myFourSide === f.turn && !f.over && o.fourSeat(0) && o.fourSeat(1);
      fourClose(this.four, f, may ? this.column() : undefined, t - o.fourSince, t);
      return g.drawImage(this.four.canvas, 0, 0, r.w, r.h);
    }
    if (s.game === "coin") {
      const size = 12 * px;
      g.drawImage(standClose().canvas, r.x, r.y, r.w, r.h);
      // Its lower edge is on the cushion.
      g.translate(r.x + r.w / 2 - W / 2, r.y + 12 * px - size * 1.03 - H / 2);
      g.imageSmoothingEnabled = true;
      return drawCoin(g, W, H, size);
    }
    g.drawImage(dartsClose().canvas, 0, 0, r.w, r.h);
    drawDarts(g, this.office.darts, this.aim(t), r.w / 2, (r.w * 68) / 192, t);
  }

  private drawBoard(g: CanvasRenderingContext2D, room: number, W: number, H: number) {
    const sx = W / BW, sy = H / BH;
    g.fillStyle = "#151a30";
    g.fillRect(0, 0, W, H);
    g.lineWidth = Math.max(2, 6 * sx);
    g.lineCap = g.lineJoin = "round";
    for (const line of this.office.shared.boards[room].ordered) {
      g.strokeStyle = hex(BOARD_COLOURS[line.c]);
      g.beginPath();
      g.moveTo(line.p[0] * sx, line.p[1] * sy);
      if (line.p.length === 2) g.lineTo(line.p[0] * sx + 0.1, line.p[1] * sy);
      for (let i = 2; i < line.p.length; i += 2) g.lineTo(line.p[i] * sx, line.p[i + 1] * sy);
      g.stroke();
    }
  }
}
