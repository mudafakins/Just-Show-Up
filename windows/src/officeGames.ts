// The games in the office's rooms. Room 1 has a coin on a stand, Room 2 table tennis, four in
// a row and darts: click one, walk there, and the view zooms in to play it in place
// (officeZoom.ts). Table tennis itself is in officeTable.ts. The same as the Mac app's OfficeGames.swift,
// OfficeFour.swift and OfficeDarts.swift.

import { CHRISTMAS, COIN_STAND, type Facing, FOUR_TABLE, left, near, type P, treeSpots } from "./officePlan";
import { mix, Pix } from "./pix";

const int = Math.trunc, INK = 0x2a1a24, LINE = 0x5c4a3c;

export type Game = "coin" | "tableTennis" | "four" | "darts";
export const GAMES: Game[] = ["coin", "tableTennis", "four", "darts"];
export const gameTitle = (g: Game) => ({ coin: "Coin Flip", tableTennis: "Table Tennis", four: "Four in a Row", darts: "Darts" })[g];
export const gamesIn = (room: number): Game[] => (room === 1 ? ["coin"] : room === 2 ? ["tableTennis", "four", "darts"] : []);
export const gameRoom = (g: Game) => (g === "coin" ? 1 : 2);

/** Where people stand: the players first, then room to watch. */
export const gameSpots = (g: Game): P[] => ({
  coin: [[187, 226], [157, 230]], tableTennis: [[100, 211], [50, 170], [50, 152], [100, 130]], four: [[152, 230], [212, 230], [172, 210], [192, 210]], darts: [[42, 110], [58, 110]],
})[g].map(([x, y]) => ({ x: left(gameRoom(g)) + x, y }));

export function gameAt(p: P): Game | undefined {
  const { y } = p, a = p.x - left(1), b = p.x - left(2);
  if (a >= COIN_STAND - 1 && a < COIN_STAND + 15 && y >= 200 && y < 233) return "coin";
  if (b >= FOUR_TABLE && b < FOUR_TABLE + 45 && y >= 186 && y < 233) return "four";
  if (b >= 72 && b < 128 && y >= 134 && y < 193) return "tableTennis";
  return b >= 20 && b < 68 && y >= 9 && y < 58 ? "darts" : undefined;
}

/** Someone standing at a table's end looks at it. */
export function facingAt(p: P, room: number): Facing | undefined {
  if (room <= 0) return;
  if (treeSpots(room).some((s) => near(s, p) < 1.5)) return room === 3 ? "right" : "down";
  for (const g of gamesIn(room)) {
    const i = gameSpots(g).findIndex((s) => near(s, p) < 1.5);
    if (i >= 0) return ({ darts: ["up", "up"], coin: ["left", "right"], tableTennis: ["up", "right", "right", "down"], four: ["right", "left", "down", "down"] } as Record<Game, Facing[]>)[g][i];
  }
}

// ------------------------------------------------------------------ four in a row

/** The moves so far, as shared: who began (0 or 1), then the column of every disc. */
export class FourGame {
  static readonly columns = 7;
  static readonly rows = 6;
  readonly starter: number;
  readonly moves: number[] = [];
  /** By column from the left, then row from the bottom: 0 or 1, whose disc it is. */
  readonly stacks: number[][] = Array.from({ length: 7 }, () => []);
  /** The four (or more) in a row, once there are. */
  readonly line: { c: number; r: number }[] = [];
  constructor(starter = 0) { this.starter = starter; }

  static read(v?: number[]): FourGame | undefined {
    if (!v || (v[0] !== 0 && v[0] !== 1) || v.length > 43 || !v.every((c) => Number.isInteger(c) && c >= 0 && c < 7)) return;
    const g = new FourGame(v[0]);
    return v.slice(1).every((c) => g.drop(c)) ? g : undefined;
  }
  get shared() { return [this.starter, ...this.moves]; }
  get turn() { return (this.starter + this.moves.length) % 2; }
  get winner(): number | undefined { const at = this.line[0]; return at && this.stacks[at.c][at.r]; }
  get over() { return this.line.length > 0 || this.moves.length === 42; }

  drop(c: number): boolean {
    const stack = this.stacks[c];
    if (this.over || !stack || stack.length >= FourGame.rows) return false;
    const who = this.turn, r = stack.length;
    stack.push(who);
    this.moves.push(c);
    for (const [dx, dy] of [[1, 0], [0, 1], [1, 1], [1, -1]]) {
      const run = [{ c, r }];
      for (const s of [1, -1]) for (let x = c + dx * s, y = r + dy * s; this.stacks[x]?.[y] === who; x += dx * s, y += dy * s) run.push({ c: x, r: y });
      if (run.length >= 4) this.line.push(...run);
    }
    return true;
  }
}

// ------------------------------------------------------------------ darts

/** Where one stuck: the board's middle is (0, 0), its outer ring at 1. */
export interface Dart { x: number; y: number; at: number }
export const DART_FLIGHT = 0.22;
/** The numbers clockwise from the top. */
export const DART_NUMBERS = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5];
export function dartScore(x: number, y: number) {
  const r = Math.hypot(x, y);
  if (r <= 0.055) return 50;
  if (r <= 0.12) return 25;
  if (r > 1) return 0;
  const turn = (Math.atan2(x, -y) / (2 * Math.PI) + 1 + 0.025) % 1;
  return DART_NUMBERS[int(turn * 20) % 20] * (r >= 0.56 && r <= 0.66 ? 3 : r >= 0.9 ? 2 : 1);
}
export const dartTotal = (all: Dart[]) => all.reduce((sum, d) => sum + dartScore(d.x, d.y), 0);
/** How far a hand sways from where it points. */
export const dartSway = (t: number): P => ({ x: 0.13 * Math.sin(t * 2.3) + 0.07 * Math.sin(t * 5.1 + 1), y: 0.13 * Math.cos(t * 1.9) + 0.07 * Math.sin(t * 4.3) });

// ------------------------------------------------------------------ pictures

/** 14 × 28: a stand with a cushion; the coin is drawn live. */
export function stand(): Pix {
  const m = new Pix(14, 28);
  m.rect(5, 14, 4, 11, 0xab8659); m.rect(5, 14, 1, 11, 0xd6b588); m.rect(2, 24, 10, 3, 0x8a6d4c);
  m.soft(1, 10, 12, 5, 0x6c8562); m.rect(2, 10, 10, 1, 0x9db592);
  return m.outlined(LINE);
}

/** 46 × 44: a big one that stands on the floor; the discs are drawn live. */
export function fourTable(): Pix {
  const m = new Pix(46, 44), c = 0xd6b588;
  for (const x of [3, 38]) { m.rect(x, 30, 5, 12, 0xab8659); m.rect(x - 2, 40, 9, 3, 0xab8659); }
  m.soft(1, 1, 44, 36, c); m.rect(3, 1, 40, 1, 0xebd4ae); m.rect(1, 34, 44, 3, 0xab8659);
  if (CHRISTMAS) { m.rect(1, 34, 44, 3, 0xa8323a); for (let x = 3; x < 44; x += 6) m.rect(x, 34, 3, 3, 0xfbf1df); }
  return m.outlined(LINE);
}
export const DISCS = [0xd9623f, 0xf4d68a];
export function fourLive(m: Pix, x: number, top: number, g: FourGame, one: boolean, t: number) {
  for (let c = 0; c < 7; c++) for (let r = 0; r < 6; r++) {
    const won = int(t * 3) % 2 === 0 && g.line.some((s) => s.c === c && s.r === r), disc = g.stacks[c][r];
    m.rect(x + 3 + c * 6, top + 3 + (5 - r) * 5, 4, 4, disc === undefined ? 0x5c4a3c : won ? 0xffffff : DISCS[disc]);
  }
  if (one) drawWaiting(m, x + 23, top - 13, 0xff6b66, t);
}

/** 48 × 48: a dartboard on the wall, in a round surround. */
export function dartboard(): Pix {
  const m = new Pix(48, 48);
  m.ellipse(24, 24, 23, 23, 0xebd4ae); m.ellipse(24, 24, 20, 20, 0x4a433d); m.ellipse(24, 24, 17, 17, 0xf2e6c8);
  for (let y = 6; y < 43; y++) for (let x = 6; x < 43; x++) {
    const dx = x - 23.5, dy = y - 23.5, d = Math.hypot(dx, dy);
    if (d > 17) continue;
    const odd = int((Math.atan2(dy, dx) + Math.PI) / (Math.PI / 10) + 0.5) % 2 === 0, ring = d > 15 || (d > 8.5 && d < 10.5);
    if (ring) m.rect(x, y, 1, 1, odd ? 0xb5524a : 0x6c8562); else if (odd) m.rect(x, y, 1, 1, 0x3a3440);
  }
  m.ellipse(24, 24, 3, 3, 0x6c8562); m.rect(23, 23, 2, 2, 0xb5524a);
  if (CHRISTMAS) for (let i = 0; i < 16; i++) { const a = (i * Math.PI) / 8; m.ellipse(24 + Math.round(Math.cos(a) * 21), 24 + Math.round(Math.sin(a) * 21), 1, 1, i % 2 === 0 ? 0xa8323a : 0x2f6b47); }
  m.rect(29, 16, 3, 1, 0xffb03a); m.rect(32, 14, 2, 2, 0xffffff);
  return m.outlined(LINE);
}

/** The coin over its stand; `q` is how far a flip has come, 0 to 1. */
export function drawStandCoin(m: Pix, x: number, top: number, q?: number) {
  let up = 0, wide = 4;
  if (q !== undefined && q >= 0 && q < 1) {
    up = int(24 * 4 * q * (1 - q));
    wide = Math.max(1, Math.round(4 * Math.abs(Math.cos(q * 26))));
  }
  const cx = x + 7, cy = top + 6 - up;
  m.ellipse(cx, cy, wide + 1, 5, INK); m.ellipse(cx, cy, wide, 4, 0xc9d2de);
  if (wide > 2) { m.rect(cx - 1, cy - 2, 1, 4, 0x7f8ba0); m.rect(cx - 2, cy - 3, 2, 1, 0xffffff); }
}

/** The score, on a little board. */
export function drawCourtScore(m: Pix, cx: number, y: number, a: number, b: number) {
  const l = `${a}`, r = `${b}`, wide = (l.length + r.length) * 4 + 7, x = cx - int(wide / 2);
  m.soft(x, y, wide, 9, 0x22284a);
  m.text(l, x + 2, y + 2, 0xffd84d); m.rect(x + 3 + l.length * 4, y + 4, 2, 1, 0xffffff); m.text(r, x + 6 + l.length * 4, y + 2, 0xffd84d);
}
/** Someone wants to play: a ball bouncing in a bubble. */
export function drawWaiting(m: Pix, cx: number, y: number, c: number, t: number) {
  m.soft(cx - 7, y, 14, 11, INK); m.soft(cx - 6, y + 1, 12, 9, 0xffffff); m.rect(cx - 1, y + 10, 2, 2, INK);
  m.rect(cx - 1, y + 6 - int(4 * Math.abs(Math.sin(t * 4))), 3, 3, mix(c, 0x804000, 0.2));
}
