// What everyone in the virtual office shares: the balls, which lights are on, the music,
// the scores and the whiteboards. The same messages and rules as the Mac app's
// OfficeFun.swift, OfficePlay.swift, OfficeBoard.swift, OfficeFour.swift, OfficePets.swift
// and OfficeFestive.swift, so all screens end up the same.
//
// The panel keeps one of these for as long as the app runs, and tells people who open
// their office later what they missed; the office window has its own, for drawing.

import { saneTree } from "./officeFestive";
import { FourGame, type Game } from "./officeGames";
import { isPet, petAllows, type PetKind } from "./officePets";
import { ballHome, isOpen, OH, OW, type P, roomAt, type Snack } from "./officePlan";

/** Seconds since 2001, as the Mac counts them. */
export const refNow = () => Date.now() / 1000 - 978_307_200;

export type Activity = "fire" | "fish" | "castle" | "swim" | "skate";
export const CASTLE_TOP = 12, TUNES = 3;

/** Something in the office you can click. `n` is a room (3 is the beach, 0 the boat) or a row of chairs. */
export interface Thing {
  k: "drink" | "ball" | "person" | "seat" | "sofa" | "bed" | "lamp" | "party" | "fan" | "hoop" | "pet" | "board" | "music" | "arcade" | "relax" | "coffee" | "snowball" | "tree" | "game" | "boat"
    | "snack" | "snacks" | "train" | "hearth" | "shelf" | "lowTable";
  n?: number; id?: string; act?: Activity; game?: Game; pet?: PetKind; snack?: Snack;
}
export const sameThing = (a?: Thing, b?: Thing) => !!a && !!b && a.k === b.k && a.n === b.n && a.id === b.id && a.act === b.act && a.game === b.game && a.pet === b.pet && a.snack === b.snack;

// ------------------------------------------------------------------ messages

export interface OfficeRecord { key: string; n: number; by: string; v: number[]; who?: string }
/** `p` is x, y, x, y…; with `at`, these points come after the first `at` numbers. */
export interface BoardLine { id: string; by: string; n: number; c: number; p: number[]; at?: number }
/** Lines drawn, lines rubbed out, or (with neither) a wipe. */
export interface BoardNote { room: number; wipes: number; wipedBy?: string; lines?: BoardLine[]; rubbed?: string[] }

/** One message on the team channel's "office" event: "hi", "me", "ball", "set", "board" or "snow" (a snowball `from` threw at `holder`). */
export interface OfficeSignal {
  kind: string; from: string;
  x?: number; y?: number;
  talking?: boolean; muted?: boolean; dnd?: boolean; hand?: boolean; sharing?: boolean;
  drink?: string; lie?: boolean; react?: string; reactN?: number; act?: string; item?: string; itemN?: number;
  /** "me": the gift they have on. */
  wear?: string;
  // "ball": from (fx, fy) to someone's hands, or to (x, y) on the floor; `still` means it's
  // just there. `shot` was at the hoop: 1 went in, 0 missed.
  room?: number; n?: number; by?: string; holder?: string; fx?: number; fy?: number; still?: boolean; shot?: number;
  // "hi": which changes I know of.
  balls?: number[]; records?: Record<string, number>; boards?: number[];
  record?: OfficeRecord; board?: BoardNote;
}

const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
type Check = (v: unknown) => boolean;
const num: Check = (v) => typeof v === "number" && Number.isFinite(v), whole: Check = (v) => Number.isSafeInteger(v), text: Check = (v) => typeof v === "string", yes: Check = (v) => typeof v === "boolean";
const uuid: Check = (v) => typeof v === "string" && UUID.test(v), list = (c: Check): Check => (v) => Array.isArray(v) && v.every(c);
const shape = (must: Record<string, Check>, may: Record<string, Check> = {}): Check => (v) => {
  if (!v || typeof v !== "object" || Array.isArray(v)) return false;
  const o = v as Record<string, unknown>;
  return Object.entries(must).every(([k, c]) => c(o[k])) && Object.entries(may).every(([k, c]) => o[k] === undefined || o[k] === null || c(o[k]));
};
const signalShape = shape({ kind: text, from: uuid }, {
  x: num, y: num, talking: yes, muted: yes, dnd: yes, hand: yes, sharing: yes, drink: text, lie: yes, react: text, reactN: whole, act: text, item: text, itemN: whole, wear: text,
  room: whole, n: whole, by: uuid, holder: uuid, fx: num, fy: num, still: yes, shot: whole,
  balls: list(whole), records: (v) => !!v && typeof v === "object" && Object.values(v).every(whole), boards: list(whole),
  record: shape({ key: text, n: whole, by: uuid, v: list(num) }, { who: uuid }),
  board: shape({ room: whole, wipes: whole }, { wipedBy: uuid, rubbed: list(text), lines: list(shape({ id: text, by: uuid, n: whole, c: whole, p: list(whole) }, { at: whole })) }),
});

/** A message from the team as we use it: ids in lower case, nothing of the wrong kind. */
export function readSignal(raw: unknown): OfficeSignal | undefined {
  if (!signalShape(raw)) return undefined;
  const s = JSON.parse(JSON.stringify(raw), (_, v) => v ?? undefined) as OfficeSignal, low = (id?: string) => id?.toLowerCase();
  s.from = s.from.toLowerCase();
  s.by = low(s.by); s.holder = low(s.holder);
  if (s.record) { s.record.by = s.record.by.toLowerCase(); s.record.who = low(s.record.who); }
  if (s.board) { s.board.wipedBy = low(s.board.wipedBy); s.board.lines?.forEach((l) => (l.by = l.by.toLowerCase())); }
  return s;
}
/** A point in a message, if it's on the floor plan. */
export const pointIn = (x?: number, y?: number): P | undefined =>
  x !== undefined && y !== undefined && x >= 0 && y >= 0 && x < OW && y < OH ? { x, y } : undefined;

// ------------------------------------------------------------------ whiteboards

export const BW = 1000, BH = 590, BOARD_COLOURS = [0xffffff, 0xffd84d, 0xff6b8f, 0x5fe08a, 0x6bb8ff];
export const MOST_LINES = 500, MOST_POINTS = 300;

const saneLine = (l: BoardLine) => l.id.length > 0 && l.id.length <= 40 && l.n >= 0 && l.n < 1e9 && l.c >= 0 && l.c < BOARD_COLOURS.length
  && l.p.length % 2 === 0 && l.p.length >= 2 && l.p.length <= MOST_POINTS * 2 + 2 && (l.at ?? 0) >= 0 && l.p.every((v, i) => v >= 0 && v <= (i % 2 ? BH : BW));

/** A room's whiteboard: the lines drawn since it was last wiped, less those rubbed out, so it doesn't matter in which order messages arrive. */
export class Board {
  wipes = 0;
  wipedBy?: string;
  lines = new Map<string, BoardLine>();
  /** Lines rubbed out, and by whom. */
  rubbed = new Map<string, string>();
  /** Goes up with every change here, for redrawing. */
  version = 0;

  get seen() { return this.lines.size + this.rubbed.size; }
  get ordered() { return [...this.lines.values()].sort((a, b) => a.n - b.n || (a.id < b.id ? -1 : 1)); }

  add(line: BoardLine) {
    if (!saneLine(line) || this.rubbed.has(line.id)) return;
    const old = this.lines.get(line.id);
    if (line.at) {
      if (!old || old.by !== line.by || old.p.length !== line.at || line.at + line.p.length > MOST_POINTS * 2 + 2) return;
      this.lines.set(line.id, { ...old, p: [...old.p, ...line.p] });
    } else {
      if (old ? old.by !== line.by || line.p.length <= old.p.length : this.lines.size >= MOST_LINES) return;
      const { id, by, n, c, p } = line;
      this.lines.set(id, { id, by, n, c, p: [...p] });
    }
    this.version++;
  }
  rub(ids: string[], by: string) {
    for (const id of ids) if (id.length <= 40 && !this.rubbed.has(id) && this.rubbed.size < MOST_LINES * 4) { this.rubbed.set(id, by); this.lines.delete(id); this.version++; }
  }
  /** True unless this comes from before my last wipe. A board wiped more often than mine starts afresh. */
  follow(wipes: number, by?: string) {
    if (wipes > this.wipes) { this.wipes = wipes; this.wipedBy = by; this.lines.clear(); this.rubbed.clear(); this.version++; }
    return wipes === this.wipes;
  }
  /** The lines within reach of the rubber. */
  touched(x: number, y: number, reach = 14): string[] {
    return [...this.lines.values()].filter(({ p }) => {
      if (p.length === 2) return Math.hypot(p[0] - x, p[1] - y) < reach;
      for (let i = 0; i < p.length - 2; i += 2) {
        const [ax, ay, bx, by] = p.slice(i, i + 4), long = (bx - ax) ** 2 + (by - ay) ** 2;
        const q = long === 0 ? 0 : Math.max(0, Math.min(1, ((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / long));
        if (Math.hypot(ax + (bx - ax) * q - x, ay + (by - ay) * q - y) < reach) return true;
      }
      return false;
    }).map((l) => l.id);
  }
}

// ------------------------------------------------------------------ all of it

/** A room's ball (nobody uses 0's). Whoever moves it adds one to `n`; the highest wins. */
export interface Ball {
  zone: number; n: number; by?: string; holder?: string;
  /** Where its last move started, and where it lies when nobody has it. */
  from: P; rest: P;
  /** When that move started on this screen; undefined when it's simply there. */
  start?: number; shot?: number;
}

const saneRecord = ({ key, n, v, who }: OfficeRecord) => {
  if (n <= 0 || n >= 1e9 || !v.every((x) => x >= 0 && x < 1e10)) return false;
  const count = (most: number) => v.length === 2 && v[0] <= most && Number.isInteger(v[0]);
  if (/^light[123]$/.test(key)) return v.length === 3;
  if (/^music[0123]$/.test(key)) return count(TUNES);
  if (/^hoop[123]$/.test(key)) return v.length === 2 && v[0] < 100_000;
  if (key === "castle") return count(CASTLE_TOP);
  if (key === "arcade") return v.length === 1 && v[0] === n && n < 1_000_000 && !!who;
  if (key === "darts") return v.length === 1 && v[0] === n && n <= 180 && !!who;
  if (key === "four") return !!FourGame.read(v);
  if (key === "fourA" || key === "fourB") return v.length === 1 && v[0] === (who ? 1 : 0);
  if (/^tree[123]$/.test(key)) return saneTree(v);
  return isPet(key) && v.length === 4 && v[3] <= 2 && petAllows(key, { x: v[1], y: v[2] });
};
const tenth = (v: number) => Math.round(v * 10) / 10;

export class Shared {
  balls: Ball[] = [0, 1, 2, 3].map((zone) => ({ zone, n: 0, from: ballHome(zone), rest: ballHome(zone) }));
  /** One small record per thing; each change adds one to its `n`, and the highest wins. */
  records = new Map<string, OfficeRecord>();
  boards = [0, 1, 2, 3].map(() => new Board());
  clock = refNow;
  /** Told of each change; `still` when it's old news. */
  onRecord: (r: OfficeRecord, still: boolean) => void = () => {};

  ballSignal(b: Ball, from: string, still: boolean): OfficeSignal {
    return { kind: "ball", from, x: tenth(b.rest.x), y: tenth(b.rest.y), room: b.zone, n: b.n, by: b.by, holder: b.holder, fx: tenth(b.from.x), fy: tenth(b.from.y), still: still || undefined, shot: b.shot };
  }
  keep(r: OfficeRecord, still: boolean) {
    this.records.set(r.key, r);
    this.onRecord(r, still);
  }

  receive(s: OfficeSignal) {
    if (s.kind === "ball") this.receiveBall(s);
    else if (s.kind === "set" && s.record && saneRecord(s.record)) {
      const r = s.record, old = this.records.get(r.key);
      if (!old || r.n > old.n || (r.n === old.n && r.by < old.by)) this.keep(r, s.still === true);
    } else if (s.kind === "board" && s.board) {
      const { room, wipes, wipedBy, lines, rubbed } = s.board;
      if (room < 1 || room > 3 || wipes < 0 || wipes >= 1e9 || !this.boards[room].follow(wipes, wipedBy ?? s.from)) return;
      lines?.slice(0, MOST_LINES).forEach((l) => this.boards[room].add(l));
      this.boards[room].rub(rubbed ?? [], s.from);
    }
  }
  private receiveBall(s: OfficeSignal) {
    const b = this.balls[s.room ?? -1], rest = pointIn(s.x, s.y), by = s.by ?? s.from;
    if (!b || b.zone === 0 || s.n === undefined || !rest || !isOpen(rest) || roomAt(rest) !== b.zone) return;
    if (!(s.n > b.n || (s.n === b.n && b.by !== undefined && by < b.by))) return;
    const from = pointIn(s.fx, s.fy);
    Object.assign(b, { n: s.n, by, holder: s.holder, rest, shot: b.zone === 1 && !s.holder ? s.shot : undefined, from: from ?? rest, start: s.still || !from ? undefined : this.clock() });
  }

  /** What I know of, for "hi". */
  known(): Pick<OfficeSignal, "balls" | "records" | "boards"> {
    return {
      balls: this.balls.map((b) => b.n),
      records: Object.fromEntries([...this.records].map(([k, r]) => [k, r.n])),
      boards: [1, 2, 3].flatMap((n) => [this.boards[n].wipes, this.boards[n].seen]),
    };
  }
  /**
   * What someone who just said "hi" has missed and should hear from me: my own changes, and
   * those of people who have gone (or of the asker, after a restart).
   */
  missed(hi: OfficeSignal, me: string, isOnline: (id: string) => boolean): OfficeSignal[] {
    return this.since(hi, me, (by) => !!by && (by === me || by === hi.from || !isOnline(by)));
  }
  /** All of it, to catch up a window that was closed. */
  everything(me: string): OfficeSignal[] {
    return this.since({ kind: "hi", from: me, balls: [0, 0, 0, 0], records: {}, boards: [0, 0, 0, 0, 0, 0] }, me, () => true);
  }
  private since(hi: OfficeSignal, me: string, mine: (by?: string) => boolean): OfficeSignal[] {
    const moved = this.balls.filter((b, i) => hi.balls && i < hi.balls.length && b.n > hi.balls[i] && mine(b.by)).map((b) => this.ballSignal(b, me, true));
    const known = hi.records;
    if (!known) return moved;
    return [...moved, ...this.missedBoards(hi.boards ?? [], me, mine),
      ...[...this.records.values()].filter((r) => r.n > (known[r.key] ?? 0) && mine(r.by)).map((record) => ({ kind: "set", from: me, still: true, record }))];
  }
  /** In pieces that aren't too big. */
  private missedBoards(known: number[], me: string, mine: (by?: string) => boolean): OfficeSignal[] {
    if (known.length !== 6) return [];
    return [1, 2, 3].flatMap((room) => {
      const b = this.boards[room], wipes = known[room * 2 - 2], seen = known[room * 2 - 1];
      if (!(b.wipes > wipes || (b.wipes === wipes && b.seen > seen))) return [];
      const notes: OfficeSignal[] = [], note = (lines?: BoardLine[], rubbed?: string[]) => notes.push({ kind: "board", from: me, board: { room, wipes: b.wipes, wipedBy: b.wipedBy, lines, rubbed } });
      let batch: BoardLine[] = [], size = 0;
      for (const line of b.ordered) if (mine(line.by)) {
        batch.push(line);
        size += line.p.length;
        if (size > 3000) { note(batch); batch = []; size = 0; }
      }
      if (batch.length) note(batch);
      const gone = [...b.rubbed].filter(([, by]) => mine(by)).map(([id]) => id).sort();
      for (let i = 0; i < gone.length; i += 200) note(undefined, gone.slice(i, i + 200));
      if (!notes.length && b.wipes > wipes && mine(b.wipedBy)) note();
      return notes;
    });
  }
}
