// The virtual office's floor plan and who sits where: the same on every screen, Mac or
// Windows, whatever version. Nothing here draws, so the panel can use it too.

// ------------------------------------------------------------------ floor plan

export const OW = 560, OH = 360;
export const ROOM_W = 180, WALL_H = 56, FLOOR_END = 262;
export const idiv = (a: number, b: number) => Math.trunc(a / b);
export const left = (room: number) => 5 + (room - 1) * 185;
export const center = (room: number) => left(room) + 90;

export interface P { x: number; y: number }
export interface Spot { point: P; atDesk: boolean; sits: boolean }
export const DESK_W = 68, DESK_H = 32;
export const DESKS = [[10, 94], [102, 94], [10, 168], [102, 168]];
export const SOFAS = [[150, 284], [344, 284]];
const SOFA_W = 66;

/** Places for people in a room (0 is the lounge): chairs first, then standing room. */
export function spots(room: number): Spot[] {
  if (room === 0) {
    const sofa = SOFAS.flatMap((s) => [11, 33, 55].map((d) => ({ point: { x: s[0] + d, y: s[1] + 19 }, atDesk: false, sits: true })));
    const stand = [[56, 322], [240, 334], [320, 334], [505, 322], [120, 342], [440, 342], [280, 316], [200, 346], [360, 346], [520, 344]];
    return [...sofa, ...stand.map(([x, y]) => ({ point: { x, y }, atDesk: false, sits: false }))];
  }
  const x0 = left(room);
  const chairs = DESKS.flatMap((d) => [17, 51].map((o) => ({ point: { x: x0 + d[0] + o, y: d[1] - 2 }, atDesk: true, sits: true })));
  const stand = [[70, 224], [110, 224], [90, 150], [50, 150], [130, 150], [90, 236]];
  return [...chairs, ...stand.map(([x, y]) => ({ point: { x: x0 + x, y }, atDesk: false, sits: false }))];
}

export const clickedRoom = (p: P) => (p.y >= FLOOR_END ? 0 : Math.min(3, Math.max(1, idiv(p.x - 2, 185) + 1)));
/** The room a point is in, or undefined in a doorway. */
export const roomAt = (p: P): number | undefined => (p.y > 266 ? 0 : p.y > 242 ? undefined : clickedRoom(p));

const CELL = 4, COLS = OW / CELL, ROWS = OH / CELL;
/** Where feet can go, as a coarse grid. */
export const open: boolean[] = (() => {
  const b: number[][] = [[0, 0, OW, WALL_H + 3], [0, 355, OW, 5], [0, 0, 1, OH], [OW - 1, 0, 1, OH], [4, 268, 44, 28], [512, 268, 44, 28]];
  for (let wall = 0; wall <= 3; wall++) b.push([wall * 185, 0, 5, FLOOR_END]);
  for (let room = 1; room <= 3; room++) {
    const x = left(room);
    for (const d of DESKS) b.push([x + d[0], d[1], DESK_W, DESK_H]);
    b.push([x, 247, 74, 15], [x + 106, 247, 74, 15], [x + 2, 226, 46, 18], [x + 132, 226, 46, 18]);
  }
  for (const s of SOFAS) b.push([s[0] - 3, s[1] + 4, SOFA_W + 6, 17]);
  const grid: boolean[] = [];
  for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) {
    const x = c * CELL + 2, y = r * CELL + 2;
    grid.push(!b.some(([bx, by, bw, bh]) => x > bx - 5 && x < bx + bw + 5 && y > by - 1 && y < by + bh + 2));
  }
  return grid;
})();
// Things in the open that people walk round. Not part of the shared floor plan, where
// older versions may still place someone, so standing there stays allowed.
export const free: boolean[] = (() => {
  const things = [[117, 290, 22, 7], [423, 285, 22, 6], [270, 316, 20, 8], [487, 332, 28, 9], ...[1, 2, 3].map((n) => [left(n) + 80, 79, 20, 5])];
  return open.map((ok, i) => {
    const x = (i % COLS) * CELL + 2, y = idiv(i, COLS) * CELL + 2;
    return ok && !things.some(([bx, by, bw, bh]) => x > bx - 5 && x < bx + bw + 5 && y > by - 1 && y < by + bh + 2);
  });
})();
const cellOf = (p: P) => (p.x >= 0 && p.y >= 0 && p.x < OW && p.y < OH ? idiv(p.y, CELL) * COLS + idiv(p.x, CELL) : -1);
const middle = (i: number): P => ({ x: (i % COLS) * CELL + 2, y: idiv(i, COLS) * CELL + 2 });
export const isOpen = (p: P) => open[cellOf(p)] === true;
export const isFree = (p: P) => free[cellOf(p)] === true;

/** With `clear`, also off the furniture standing in the open. */
export function nearestOpen(p: P, limit = Infinity, clear = false): P | undefined {
  if (clear ? isFree(p) : isOpen(p)) return p;
  let best: P | undefined, distance = limit;
  (clear ? free : open).forEach((ok, i) => {
    if (!ok) return;
    const q = middle(i), d = Math.hypot(q.x - p.x, q.y - p.y);
    if (d < distance) { best = q; distance = d; }
  });
  return best;
}
export function clearLine(a: P, b: P, clear = false) {
  const steps = Math.max(1, Math.trunc(Math.hypot(b.x - a.x, b.y - a.y) / 2));
  for (let i = 0; i <= steps; i++) {
    const p = { x: a.x + ((b.x - a.x) * i) / steps, y: a.y + ((b.y - a.y) * i) / steps };
    if (!(clear ? isFree(p) : isOpen(p))) return false;
  }
  return true;
}
/** Corners to walk through from `a` to `b`, ending exactly at `b` (which may be a chair). */
export function path(a: P, b: P, clear = false): P[] {
  if (clearLine(a, b, clear)) return [b];
  const grid = clear ? free : open, start = nearestOpen(a, Infinity, clear), end = nearestOpen(b, Infinity, clear);
  if (!start || !end) return [b];
  const s = cellOf(start), e = cellOf(end), cost = new Array<number>(grid.length).fill(-1), queue = [e];
  cost[e] = 0;
  const neighbours = (i: number) => {
    const c = i % COLS, r = idiv(i, COLS), out: number[] = [];
    const ok = (cc: number, rr: number) => cc >= 0 && rr >= 0 && cc < COLS && rr < ROWS && grid[rr * COLS + cc];
    for (const [dc, dr] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) if (ok(c + dc, r + dr)) out.push((r + dr) * COLS + c + dc);
    for (const [dc, dr] of [[1, 1], [-1, 1], [1, -1], [-1, -1]]) if (ok(c + dc, r + dr) && ok(c + dc, r) && ok(c, r + dr)) out.push((r + dr) * COLS + c + dc);
    return out;
  };
  for (let head = 0; head < queue.length && cost[s] < 0; head++) for (const n of neighbours(queue[head])) if (cost[n] < 0) { cost[n] = cost[queue[head]] + 1; queue.push(n); }
  if (cost[s] < 0) return [b];
  const raw = [start];
  for (let i = s; i !== e; ) {
    const next = neighbours(i).filter((n) => cost[n] >= 0).reduce((x, y) => (cost[y] < cost[x] ? y : x));
    if (cost[next] >= cost[i]) break;
    i = next;
    raw.push(middle(i));
  }
  raw.push(end);
  // Pull the string tight: skip corners you can see past.
  const way = [start];
  for (let at = 0; at < raw.length - 1; ) {
    let far = raw.length - 1;
    while (far > at + 1 && !clearLine(raw[at], raw[far], clear)) far--;
    way.push(raw[far]);
    at = far;
  }
  const last = way[way.length - 1];
  if (last.x !== b.x || last.y !== b.y) way.push(b);
  return way;
}

// ------------------------------------------------------------------ things to use

/** Where each room's ball lies at first (0 is the beach's). */
export const ballHome = (zone: number): P => (zone === 0 ? { x: 100, y: 344 } : { x: left(zone) + 118, y: 234 });
/** The hammock in room 3. */
export const BED: P = { x: left(3) + 154, y: 232 };
/** Where to stand for a drink, best first. */
export const drinkSpots = (zone: number): P[] =>
  zone === 0 ? [{ x: 58, y: 290 }, { x: 58, y: 306 }] : [{ x: left(zone) + 58, y: 238 }, { x: left(zone) + 58, y: 224 }];
export const atDrinks = (p: P, zone: number) => drinkSpots(zone).some((s) => near(s, p) < 2);
export function drinksAt(p: P): number | undefined {
  if (p.y >= 250) return p.x < 50 && p.y < 298 ? 0 : undefined;
  if (p.y < 206 || p.y >= 246) return undefined;
  return [1, 2, 3].find((n) => p.x >= left(n) + 28 && p.x < left(n) + 47);
}
export const isBed = (p: P) => p.x >= BED.x - 25 && p.x < BED.x + 26 && p.y >= 208 && p.y < 246;
/** Which row of deck chairs a point is on. */
export function sofaAt(p: P): number | undefined {
  const i = SOFAS.findIndex(([x, y]) => p.x >= x - 3 && p.x < x + 69 && p.y >= y - 6 && p.y < y + 24);
  return i < 0 ? undefined : i;
}
export const near = (a: P, b: P) => Math.hypot(a.x - b.x, a.y - b.y);
export const same = (a: P, b: P) => a.x === b.x && a.y === b.y;
export type Facing = "down" | "up" | "left" | "right";

// ------------------------------------------------------------------ people

/** Shirt colours matching the panel's, the same as the Mac's. */
export const SHIRTS = [0xff5c8a, 0xff9f43, 0x4cc26a, 0x3fb8c4, 0x4d8dff, 0xa46bf5, 0xf7d046, 0xf2545b];

export interface Person {
  id: string; name: string; shirt: number; room: number;
  talking?: boolean; muted?: boolean; dnd?: boolean; hand?: boolean; sharing?: boolean;
  /** A spot they chose themselves; without one they're in their own chair. */
  target?: P;
  /** "water" or "coffee" (a coconut) while they have a drink. */
  drink?: string; lie?: boolean;
  /** A reaction, and a count so the same one can be sent twice. */
  react?: string; reactN?: number;
  /** An activity, and what they have in hand. */
  act?: string; item?: string; itemN?: number;
}

/** Worked out from the id in upper case, like the Mac, so looks and seats match. */
export function hashID(id: string) {
  let h = 2166136261;
  for (const ch of id.toUpperCase()) h = Math.imul(h ^ ch.charCodeAt(0), 16777619) >>> 0;
  return h;
}

/** Who goes where: chosen spots first, then a chair picked from each person's id. */
export function places(people: Person[]): Map<string, Spot> {
  const out = new Map<string, Spot>();
  const ordered = [...people].sort((a, b) => (a.id.toUpperCase() < b.id.toUpperCase() ? -1 : 1));
  for (let room = 0; room <= 3; room++) {
    const all = spots(room), chairs = all.filter((s) => s.sits).length, taken = new Set<number>(), rest: Person[] = [];
    for (const p of ordered) {
      if (p.room !== room) continue;
      const t = p.target;
      if (!t || (roomAt(t) ?? room) !== room) { rest.push(p); continue; }
      if (p.lie && room === 3 && near(t, BED) < 1.5) {
        // One at a time in the hammock.
        if ([...out.values()].some((s) => same(s.point, BED))) rest.push(p);
        else out.set(p.id, { point: BED, atDesk: false, sits: true });
        continue;
      }
      const i = all.findIndex((s) => s.sits && Math.hypot(s.point.x - t.x, s.point.y - t.y) < 1.5);
      if (i >= 0 && !taken.has(i)) { taken.add(i); out.set(p.id, all[i]); }
      else if (i < 0 && isOpen(t)) out.set(p.id, { point: t, atDesk: false, sits: false });
      else rest.push(p);
    }
    for (const p of rest) {
      const first = hashID(p.id) % chairs;
      let free = -1;
      for (let k = 0; k < chairs && free < 0; k++) if (!taken.has((first + k) % chairs)) free = (first + k) % chairs;
      for (let k = chairs; k < all.length && free < 0; k++) if (!taken.has(k)) free = k;
      if (free < 0) free = chairs;
      taken.add(free);
      out.set(p.id, all[free]);
    }
  }
  return out;
}

