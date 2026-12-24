// Games and boards open in a small pop-up right beside the thing itself, over the office.
// The rest of the office stays in view and goes on; a click beside the pop-up, Esc or
// walking off closes it. The same as the Mac app's OfficePopup.swift.

import type { OfficeStore, Screen } from "./office";
import { inRoom, me as callMe } from "./officeCall";
import { RUN_H, RUN_W } from "./officeArcade";
import { coin, drawCoin, flipCoin } from "./officeCoin";
import { type Dart, DART_FLIGHT, DART_NUMBERS, dartScore, dartSway, dartTotal, DISCS, FourGame, gameTitle } from "./officeGames";
import { boardAt, idiv, ILEFT, ITOP, IW, left, type P } from "./officePlan";
import { BH, BOARD_COLOURS, BW } from "./officeShared";
import { C as COURT, drawTennis, type Level, PH, projection, PW, ten, tenAgain, tenB, tenColor, tenName, tenPlay, tenPlayComputer, tenPlayer, tenPointer, tenSwing, vsCPU } from "./officeTennis";
import { mix, Pix } from "./pix";

const esc = (s: string) => s.replace(/[&<>"]/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[ch]!);
const hex = (c: number) => `#${c.toString(16).padStart(6, "0")}`;
const PENS = ["White", "Yellow", "Pink", "Green", "Blue"], LEVELS: Level[] = ["Easy", "Medium", "Hard"];

// ------------------------------------------------------------------ where it opens

/** Its size, in a window as wide as the office likes to be. */
const sizeOf = (s: Screen): [number, number] => (s.k === "board" ? [444, 306] : s.k === "arcade" ? [414, 266]
  : ({ coin: [224, 268], four: [252, 334], darts: [306, 354], tennis: [372, 368] } as Record<string, [number, number]>)[s.game]);
/** What it's about, on the floor plan. */
function thingOf(s: Screen) {
  if (s.k === "board") { const b = boardAt(s.room); return { x: b.x - 3, y: b.y - 3, w: b.w + 6, h: b.h + 6 }; }
  if (s.k === "arcade") return { x: left(2) + 74, y: 58, w: 40, h: 40 };
  const x = left(s.room);
  return { coin: { x: x + 48, y: 198, w: 40, h: 34 }, four: { x: x + 48, y: 188, w: 82, h: 44 }, darts: { x: x + 20, y: 9, w: 48, h: 48 }, tennis: { x: 222, y: 270, w: 116, h: 92 } }[s.game];
}
/** Right beside it, on the side with more space, and always wholly in the picture. `k` is how big it is drawn. */
export function placeOf(s: Screen, W: number, H: number) {
  const [w0, h0] = sizeOf(s), k = Math.min(1.4, Math.max(0.6, W / 936)), w = w0 * k, h = h0 * k, zoom = W / IW, r = thingOf(s), gap = 8;
  const from = (r.x + ILEFT) * zoom, to = (r.x + r.w + ILEFT) * zoom, middle = (r.y + r.h / 2 + ITOP) * zoom;
  const x = W - to > from ? to + gap : from - gap - w;
  return { x: Math.max(gap, Math.min(W - w - gap, x)), y: Math.max(gap, Math.min(H - h - gap, middle - h / 2)), w: w0, h: h0, k };
}

// ------------------------------------------------------------------ finer pictures

/** The four in a row table at four times the detail, with the disc that's falling and the one in my hand. */
function fourClose(m: Pix, g: FourGame, hover: number | undefined, age: number, t: number) {
  const top = 32, at = (c: number, r: number): [number, number] => [8 + c * 24 + 12, top + 10 + (FourGame.rows - 1 - r) * 21 + 9];
  const disc = (x: number, y: number, side: number) => { m.ellipse(x, y, 9, 9, DISCS[side]); m.ellipse(x, y, 6, 6, mix(DISCS[side], 0x401020, 0.2)); m.ellipse(x, y, 5, 5, DISCS[side]); };
  m.g.clearRect(0, 0, m.w, m.h);
  for (const x of [12, 152]) { m.rect(x, top + 118, 20, 50, 0x1c1a3a); m.rect(x + 2, top + 118, 16, 48, 0xffc53d); m.rect(x - 8, top + 160, 36, 14, 0x1c1a3a); m.rect(x - 6, top + 162, 32, 10, 0xffc53d); }
  m.soft(0, top, 184, 148, 0x1c1a3a); m.soft(2, top + 2, 180, 144, 0x2f55d4); m.rect(6, top + 3, 172, 3, 0x7fa6ff); m.rect(3, top + 136, 178, 9, 0x20409f);
  for (let c = 0; c < FourGame.columns; c++) for (let r = 0; r < FourGame.rows; r++) { const [x, y] = at(c, r); m.ellipse(x, y, 10, 10, 0x20409f); m.ellipse(x, y, 9, 9, 0x111c4a); }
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
  m.ellipse(96, 96, 95, 95, 0x2a1a24); m.ellipse(96, 96, 92, 92, 0xffc53d); m.ellipse(96, 96, 86, 86, 0x1c1a3a);
  for (let y = 20; y < 172; y++) for (let x = 20; x < 172; x++) {
    const dx = (x - c) / R, dy = (y - c) / R, r = Math.hypot(dx, dy);
    if (r > 1) continue;
    const odd = Math.trunc(((Math.atan2(dx, -dy) / (2 * Math.PI) + 1.025) % 1) * 20) % 2 === 0;
    const ring = (r >= 0.56 && r <= 0.66) || r >= 0.9;
    m.rect(x, y, 1, 1, r <= 0.055 ? 0xe0404a : r <= 0.12 ? 0x3f9c60 : ring ? (odd ? 0xe0404a : 0x3f9c60) : odd ? 0x3a3440 : 0xf2e6c8);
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

// ------------------------------------------------------------------ the pop-up

const icon = (d: string) => `<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
const RUBBER = icon(`<path d="M8 20h12M5 15.500L14.500 6a2 2 0 0 1 2.800 0l2.700 2.700a2 2 0 0 1 0 2.800L12 19.500H9z"/>`), BIN = icon(`<path d="M4 7h16M9 7V4.500h6V7M6.500 7l1 13h9l1-13"/>`);
const pill = (act: string, text: string, primary = false) => `<button class="pill${primary ? " primary" : ""}" data-pop="${act}">${esc(text)}</button>`;

export class OfficePopup {
  private key = "";
  /** The pen I draw with; undefined is the rubber. */
  private pen: number | undefined = 0;
  private sureToWipe = false;
  /** Choosing how good the computer is. */
  private choosing = false;
  /** Where my pointer is over the game, as parts of its width and height. */
  private pointer?: P;
  private readonly run = new Pix(RUN_W, RUN_H);
  private readonly table = new Pix(184, 182);
  private readonly drawn = new WeakMap<HTMLElement, string>();
  private readonly office: OfficeStore;
  private readonly area: HTMLElement;

  constructor(office: OfficeStore, area: HTMLElement) {
    this.office = office;
    this.area = area;
    area.addEventListener("click", (e) => {
      const el = e.target as HTMLElement, act = el.closest<HTMLElement>("[data-pop]")?.dataset.pop, colour = el.closest<HTMLElement>("[data-pen]")?.dataset.pen;
      if (colour !== undefined) this.pen = colour ? Number(colour) : undefined;
      if (act) this.press(act);
      this.render();
    });
    // Tennis: a right click is a lob, not a menu, wherever it is.
    document.addEventListener("contextmenu", (e) => { if (office.atGame("tennis") && tenPlayer()) { e.preventDefault(); tenSwing(true); } });
  }

  private press(act: string) {
    const s = this.office.screen;
    if (act !== "computer") this.choosing = false;
    if (LEVELS.includes(act as Level)) return tenPlayComputer(act as Level);
    ({
      close: () => this.office.closeScreen(),
      sure: () => { this.sureToWipe = true; }, keep: () => { this.sureToWipe = false; },
      wipe: () => { if (s?.k === "board") this.office.wipe(s.room); this.sureToWipe = false; },
      flip: flipCoin, sit: () => this.office.sitAtFour(), new: () => this.office.newFour(),
      play: tenPlay, again: tenAgain, computer: () => { this.choosing = !this.choosing; },
    } as Record<string, () => void>)[act]?.();
  }

  private put(selector: string, html: string) {
    const el = this.area.querySelector<HTMLElement>(selector);
    if (!el || this.drawn.get(el) === html) return;
    this.drawn.set(el, html);
    el.innerHTML = html;
  }

  /** Puts the right pop-up in the right place, and its words up to date. */
  render() {
    const s = this.office.screen, key = JSON.stringify(s ?? ""), what = s && (s.k === "game" ? s.game : s.k);
    if (key !== this.key) {
      this.key = key;
      this.sureToWipe = this.choosing = false;
      this.pointer = undefined;
      this.area.innerHTML = s ? `<div class="popup-at"><div class="popup ${what}"><header></header>${what === "tennis" ? `<div class="players"></div>` : ""}<div class="play"><canvas></canvas>${
        what === "arcade" ? `<div class="points"></div><div class="over"></div>` : ""}</div>${what === "board" || what === "arcade" ? "" : `<div class="under"></div>`}</div></div>` : "";
      const play = this.area.querySelector<HTMLElement>(".play");
      if (play) this.listen(play);
    }
    if (!s) return;
    const at = placeOf(s, this.area.clientWidth, this.area.clientHeight), box = this.area.firstElementChild as HTMLElement;
    Object.assign(box.style, { width: `${at.w}px`, height: `${at.h}px`, transform: `translate(${at.x}px, ${at.y}px) scale(${at.k})` });
    this.put("header", this.header(s));
    if (what === "arcade") this.arcadeWords();
    if (what === "coin") this.put(".under", `<b>${coin.by ? `${esc(coin.by)} flipped${coin.landed ? `: ${coin.heads ? "Heads" : "Tails"}` : "…"}` : "Heads or tails?"}</b>${pill("flip", "Flip", true)}`);
    if (what === "four") this.put(".under", this.fourWords());
    if (what === "darts") this.put(".under", `<b>${this.dartWords()}</b>`);
    if (what === "tennis") { this.put(".players", this.seatName(tenB() ? ten.b : ten.a) + this.seatName(tenB() ? ten.a : ten.b)); this.put(".under", this.tennisWords()); }
  }

  private header(s: Screen) {
    const leave = this.office.playingGame ? "Leave the game (Esc)" : "Close (Esc)";
    const close = `<button class="dot" data-pop="close" title="${leave}" aria-label="${leave}">✕</button>`;
    if (s.k === "board") return this.sureToWipe
      ? `<b>Wipe the whole board for everyone?</b><i></i>${pill("keep", "Cancel")}<button class="danger" data-pop="wipe">Wipe Board</button>`
      : `<b>Whiteboard</b><i></i>${
        BOARD_COLOURS.map((c, n) => `<button class="pen${this.pen === n ? " on" : ""}" data-pen="${n}" title="${PENS[n]} pen" aria-label="${PENS[n]} pen"><span style="background:${hex(c)}"></span></button>`).join("")
      }<button class="dot${this.pen === undefined ? " on" : ""}" data-pen="" title="Rub out a line" aria-label="Rub out a line">${RUBBER}</button><button class="dot" data-pop="sure" title="Wipe the whole board" aria-label="Wipe the whole board">${BIN}</button>${close}`;
    const best = s.k === "arcade" ? "arcade" : s.game === "darts" ? "darts" : undefined, b = best && this.office.best(best);
    const words = best ? `<small>${b ? `Team best: ${b.score}${b.name ? ` by ${esc(b.name)}` : ""}` : "No team best yet"}</small>` : "";
    return `<b>${s.k === "arcade" ? "Rooftop Run" : gameTitle(s.game)}</b><i></i>${words}${close}`;
  }

  private arcadeWords() {
    const r = this.office.run, over = this.area.querySelector<HTMLElement>(".over")!;
    this.put(".points", `<span>${r.score}</span><span>★ ${r.stars}</span>`);
    this.put(".over", r.phase === "running" ? "" : r.phase === "ready" ? "Jump from roof to roof<small>Click or press space, hold to jump higher</small>"
      : `${this.office.beatBest ? `New team best: ${r.score}!` : `You got ${r.score}`}<small>Click or press space to play again</small>`);
    over.hidden = r.phase === "running";
  }

  private fourWords() {
    const o = this.office, g = o.four, mine = o.myFourSide, full = !!o.fourSeat(0) && !!o.fourSeat(1);
    const name = (side: number) => { const id = o.fourSeat(side); return !id ? "Empty seat" : id === o.me ? "You" : esc(o.walkers.get(id)?.person.name ?? "Teammate"); };
    const seat = (side: number) => `<span class="seat${o.fourSeat(side) ? "" : " empty"}"><i style="background:${hex(DISCS[side])}"></i>${name(side)}</span>`;
    const status = g.winner !== undefined ? (g.winner === mine ? "You win!" : `${name(g.winner)} wins!`) : g.over ? "A draw"
      : !full ? (mine === undefined ? "Four in a row wins" : "Waiting for someone to join…") : g.turn === mine ? "Your turn" : `${name(g.turn)}'s turn`;
    return `<div class="players">${seat(0)}${seat(1)}</div><div class="line"><b>${status}</b>${mine !== undefined && g.over ? pill("new", "Play again", true) : mine === undefined && !full ? pill("sit", "Play", true) : ""}</div>`;
  }

  private dartWords() {
    const all = this.office.darts, total = dartTotal(all);
    if (all.length === 3 && this.office.clock - all[2].at > 0.5) return `${this.office.beatDarts ? `New team best: ${total}!` : `You got ${total}.`} Click to play again`;
    return all.length ? `${all.map((d) => dartScore(d.x, d.y)).join(" + ")} = ${total}` : "Click to throw, three darts";
  }

  private seatName(id?: string) { return id ? `<span class="seat"><i style="background:${esc(tenColor(id))}"></i>${esc(tenName(id))}</span>` : `<span class="seat empty">Empty seat</span>`; }
  private tennisWords() {
    const both = !!ten.a && !!ten.b, here = inRoom(), mine = tenPlayer();
    const status = ten.phase === "over" && ten.winner ? (ten.winner === callMe() ? "You win! 🎾" : `${esc(tenName(ten.winner))} wins!`)
      : !both ? (mine ? "Waiting for someone to join…" : ten.a ? `${esc(tenName(ten.a))} is waiting` : here ? "Play a teammate" : "The call is connecting")
      : !mine ? "Watching" : ten.phase === "serving" && ten.server === callMe() ? "Your serve: click to serve" : `Click: shot · right click: lob · first to ${COURT.win}`;
    if (this.choosing && !ten.a && !ten.b) return `<small>How good?</small>${LEVELS.map((l) => pill(l, l)).join("")}`;
    const buttons = mine ? (ten.phase === "over" && both ? pill("again", "Play again", true) : "")
      : (here && (!both || vsCPU()) ? pill("play", "Play", true) : "") + (!ten.a && !ten.b ? pill("computer", "Computer") : "");
    return `<small>${status}</small>${buttons}`;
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
  private listen(el: HTMLElement) {
    const o = this.office, part = (e: PointerEvent): P => { const r = el.getBoundingClientRect(); return { x: (e.clientX - r.left) / r.width, y: (e.clientY - r.top) / r.height }; };
    const mark = (e: PointerEvent) => {
      const s = o.screen;
      if (s?.k !== "board") return;
      // Every step of a quick stroke, not only one a frame.
      for (const each of e.getCoalescedEvents?.().length ? e.getCoalescedEvents() : [e]) {
        const p = part(each);
        if (this.pen === undefined) o.rub(s.room, p.x * BW, p.y * BH); else o.draw(s.room, p.x * BW, p.y * BH, this.pen);
      }
    };
    el.addEventListener("pointermove", (e) => {
      this.pointer = part(e);
      if (o.screen?.k === "board" && e.buttons & 1) mark(e);
      if (o.atGame("tennis")) tenPointer(projection(PW, PH, tenB()).ground(this.pointer.x * PW, this.pointer.y * PH));
    });
    el.addEventListener("pointerdown", (e) => {
      const s = o.screen;
      if (e.button !== 0 || !s) return;
      this.pointer = part(e);
      if (s.k === "board") { try { el.setPointerCapture(e.pointerId); } catch { /* a made-up event */ } return mark(e); }
      if (s.k === "arcade") return o.arcadePress();
      if (s.game === "coin") flipCoin();
      if (s.game === "tennis") tenSwing(e.shiftKey);
      if (s.game === "four") { const c = this.column(); if (c !== undefined) o.dropFour(c); }
      if (s.game === "darts") { const a = this.aim(o.lastStep); if (a) o.throwDart(a.x, a.y); }
    });
    for (const type of ["pointerup", "pointercancel"] as const) el.addEventListener(type, () => { o.endLine(); o.run.release(); });
    el.addEventListener("pointerleave", () => { this.pointer = undefined; o.run.release(); });
  }

  /** The game or the board itself, drawn after the office. */
  draw(t: number) {
    const s = this.office.screen, c = this.area.querySelector("canvas");
    if (!s || !c || JSON.stringify(s) !== this.key) return;
    const g = c.getContext("2d")!, whole = (w: number, h: number) => { if (c.width !== w || c.height !== h) { c.width = w; c.height = h; } g.setTransform(1, 0, 0, 1, 0, 0); g.imageSmoothingEnabled = false; g.clearRect(0, 0, w, h); };
    if (s.k === "arcade") {
      const me = this.office.roster.find((p) => p.id === this.office.me);
      this.office.run.draw(this.run, this.office.me, me?.shirt ?? 0xff5c8a, t);
      whole(RUN_W, RUN_H);
      return g.drawImage(this.run.canvas, 0, 0);
    }
    if (s.k === "game" && s.game === "tennis") { whole(PW, PH); return drawTennis(g, PW, PH); }
    if (s.k === "game" && s.game === "four") {
      const o = this.office, f = o.four, may = o.myFourSide === f.turn && !f.over && o.fourSeat(0) && o.fourSeat(1);
      fourClose(this.table, f, may ? this.column() : undefined, t - o.fourSince, t);
      whole(184, 182);
      return g.drawImage(this.table.canvas, 0, 0);
    }
    // The rest are drawn as fine as the screen allows.
    const W = c.clientWidth, H = c.clientHeight, k = (c.getBoundingClientRect().width / W) * (window.devicePixelRatio || 1);
    whole(Math.round(W * k), Math.round(H * k));
    g.setTransform(k, 0, 0, k, 0, 0);
    if (s.k === "game" && s.game === "coin") return drawCoin(g, W, H);
    if (s.k === "game") { g.imageSmoothingEnabled = true; g.drawImage(dartsClose().canvas, 0, 0, W, H); return drawDarts(g, this.office.darts, this.aim(t), W / 2, (W * 68) / 192, t); }
    const sx = W / BW, sy = H / BH;
    g.lineWidth = Math.max(2, 6 * sx);
    g.lineCap = g.lineJoin = "round";
    for (const line of this.office.shared.boards[s.room].ordered) {
      g.strokeStyle = hex(BOARD_COLOURS[line.c]);
      g.beginPath();
      g.moveTo(line.p[0] * sx, line.p[1] * sy);
      if (line.p.length === 2) g.lineTo(line.p[0] * sx + 0.1, line.p[1] * sy);
      for (let i = 2; i < line.p.length; i += 2) g.lineTo(line.p[i] * sx, line.p[i + 1] * sy);
      g.stroke();
    }
  }
}
