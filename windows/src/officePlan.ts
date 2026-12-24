// The virtual office's floor plan and who sits where: the same on every screen, Mac or
// Windows, whatever version. Nothing here draws, so the panel can use it too.

// ------------------------------------------------------------------ floor plan

export const OW = 560, OH = 424;
/** The picture is bigger than the floor plan: sky above, sea and sand around. */
export const IW = 624, IH = 480, ILEFT = 32, ITOP = 44;
export const ROOM_W = 272, WALL_H = 72, FLOOR_END = 250;
/** Christmas everywhere. Turn off to put it all away. */
export const CHRISTMAS = true;
/** The rooms with walls: two side by side. The beach in front of them is Room 3, and a boat on the water (0) is for people in no room. */
export const INDOORS = [1, 2];
export const idiv = (a: number, b: number) => Math.trunc(a / b);
/** The beach is measured from the plan's own edge. */
export const left = (room: number) => (room === 1 || room === 2 ? 5 + (room - 1) * 278 : 0);
export const center = (room: number) => left(room) + 136;

export interface P { x: number; y: number }
export type Facing = "down" | "up" | "left" | "right";
export interface Spot { point: P; atDesk: boolean; sits: boolean; faces: Facing }
export interface Block { x: number; y: number; w: number; h: number }
const block = (x: number, y: number, w: number, h: number): Block => ({ x, y, w, h });
/** Room 1's big shared table, from the room's left edge. */
export const TABLE = block(50, 134, 172, 34);
export const TABLE_SEATS = [74, 112, 160, 198];
/** Room 2's, on the right: a sofa facing two armchairs, with a low table between and poufs
 *  behind it. The left of the room is for table tennis (see officeTable.ts). */
export const COUCH = block(238, 118, 30, 60);
export const ARMCHAIRS = [132, 170], ARMCHAIRS_LEFT = 150;
export const LOW_TABLE = block(184, 144, 48, 20);
export const POUFS = [190, 226];
export const TENNIS_TABLE = block(73, 141, 54, 49);
/** Where Room 1's coin stand and Room 2's four in a row stand, along the front wall. */
export const COIN_STAND = 165, FOUR_TABLE = 160;
/** At Christmas a fireplace stands under Room 2's board. */
export const HEARTH = block(161, 72, 64, 26);
/** The pantry counter, from a room's left edge, and where its three parts begin. */
export const PANTRY = block(1, 178, 68, 54), PANTRY_PARTS = [0, 26, 43, 68];
/** The rows of deck chairs on the beach. */
export const SOFAS = [[60, 318], [434, 276]];
const SOFA_W = 66;
export const PIER = block(374, 364, 28, 50);
export const BOAT = block(422, 352, 156, 68);
/** The way through the wall between the rooms. */
export const ARCHWAY = { from: 114, to: 162 };
/** Where a room's board hangs, for drawings. */
export const boardAt = (room: number) => block(left(room) + (room === 1 ? 154 : 146), 9, 94, 55);

/** How many of a room's seats are taken first: those that show faces, or leave elbow room. */
export const bestSeats = (room: number) => [5, 4, 6, 6][room];
const ALL_SPOTS: Spot[][] = [0, 1, 2, 3].map((room) => {
  const seat = (x: number, y: number, faces: Facing = "down", atDesk = false): Spot => ({ point: { x: left(room) + x, y }, atDesk, sits: true, faces });
  const stand = (all: number[][]): Spot[] => all.map(([x, y]) => ({ point: { x: left(room) + x, y }, atDesk: false, sits: false, faces: "down" }));
  if (room === 0) return [
    ...[[438, 388], [492, 388], [546, 388], [479, 402], [533, 402], [452, 402], [506, 402], [558, 402], [465, 388], [519, 388]].map(([x, y]) => seat(x, y)),
    ...stand([[386, 402], [394, 398], [380, 398]])];
  if (room === 1) return [
    ...TABLE_SEATS.map((x) => seat(x, TABLE.y - 2, "down", true)), ...TABLE_SEATS.map((x) => seat(x, 180, "up")),
    ...stand([[110, 206], [166, 206], [118, 114], [30, 178], [238, 178], [200, 206]])];
  if (room === 2) return [
    seat(168, ARMCHAIRS[0], "right"), seat(250, 138, "left"), seat(POUFS[0], 130), seat(POUFS[1], 130), seat(168, ARMCHAIRS[1], "right"), seat(250, 164, "left"),
    ...stand([[140, 108], [236, 108], [30, 150], [156, 200], [34, 170], [242, 198]])];
  return [
    ...SOFAS.flatMap((s) => [11, 33, 55].map((d) => seat(s[0] + d, s[1] + 19))),
    ...stand([[120, 298], [398, 306], [422, 322], [38, 306], [206, 330], [358, 350], [60, 354], [546, 314], [150, 298], [238, 358]])];
});
/** Places for people in a room: seats first, then standing room. */
export const spots = (room: number) => ALL_SPOTS[room];

export const isIn = (b: Block, p: P) => p.x >= b.x && p.x < b.x + b.w && p.y >= b.y && p.y < b.y + b.h;
export const isBoat = (p: P) => isIn(BOAT, p);
export const isPier = (p: P) => isIn(PIER, p) && p.y >= 370;
/** The room a point is in, without doorways, for clicks. */
export const clickedRoom = (p: P) => (p.y >= FLOOR_END ? (isBoat(p) ? 0 : 3) : p.x < 280 ? 1 : 2);
/** The same: 0 for the boat and the end of the pier, undefined in a doorway or further up the pier. */
export function roomAt(p: P): number | undefined {
  if (isBoat(p)) return 0;
  if (isPier(p)) return p.y > 396 ? 0 : undefined;
  if (p.y > 254) return 3;
  return p.y > 232 ? undefined : clickedRoom(p);
}
/** Where the snow ends and the water begins: a bay on the right, for the boat. */
export function shore(x: number) {
  const q = Math.min(1, Math.max(0, (x - 392) / 50)), bay = 34 * q * q * (3 - 2 * q);
  return 378 - bay - 50 * Math.pow(Math.min(1.05, Math.abs(x - 280) / 312), 14);
}
export const isSea = (p: P) => p.y > shore(p.x) - 5 && !isBoat(p) && !isPier(p);

/** What feet can't cross. */
export const BLOCKS: Block[] = (() => {
  const b = [block(0, 0, OW, WALL_H + 3), block(0, 0, 5, FLOOR_END), block(555, 0, 5, FLOOR_END),
    block(277, 0, 6, ARCHWAY.from), block(277, ARCHWAY.to, 6, FLOOR_END - ARCHWAY.to)];
  for (const room of INDOORS) {
    const x = left(room);
    // The front wall, either side of the doorway, and what stands along it.
    b.push(block(x, 235, 120, 15), block(x + 152, 235, 120, 15));
    b.push(block(x, 214, 69, 21), block(x + (room === 1 ? 196 : 232), 214, room === 1 ? 76 : 40, 21));
  }
  const x1 = left(1), x2 = left(2);
  b.push(block(x1 + TABLE.x, TABLE.y, TABLE.w, 52), block(x1 + 20, 72, 52, 24), block(x1 + 138, 72, 96, 26), block(x1 + 238, 72, 14, 25));
  for (const f of [COUCH, LOW_TABLE, TENNIS_TABLE, block(ARMCHAIRS_LEFT, 114, 30, 68), ...(CHRISTMAS ? [HEARTH] : [])]) b.push(block(x2 + f.x, f.y, f.w, f.h));
  b.push(block(x2 + 74, 72, 40, 25));
  // The beach
  for (const s of SOFAS) b.push(block(s[0] - 3, s[1] + 4, SOFA_W + 6, 17));
  b.push(block(4, 256, 44, 28), block(0, 0, 1, OH), block(OW - 1, 0, 1, OH));
  // The water, but for the pier
  b.push(block(0, 367, 372, 57), block(0, 356, 26, 20), block(404, 336, 156, 88), block(524, 320, 36, 20), block(372, 410, 32, 14));
  return b;
})();

const CELL = 4, COLS = OW / CELL, ROWS = OH / CELL;
/** Where feet can go, as a coarse grid. */
const reaches = (all: Block[], i: number) => {
  // People are about 10 wide at the feet.
  const x = (i % COLS) * CELL + 2, y = idiv(i, COLS) * CELL + 2;
  return all.some((b) => x > b.x - 5 && x < b.x + b.w + 5 && y > b.y - 1 && y < b.y + b.h + 2);
};
export const open: boolean[] = Array.from({ length: COLS * ROWS }, (_, i) => !reaches(BLOCKS, i));
// Things in the open that people walk round. Not part of the shared floor plan, where
// older versions may still place someone, so standing there stays allowed.
export const free: boolean[] = (() => {
  const things = [block(86, 279, 20, 7), block(352, 324, 22, 6), block(148, 320, 20, 8), block(466, 314, 28, 8), // snowman, music, fire, castle
    block(512, 294, 40, 7), block(356, 291, 26, 5), // hammock, signpost
    block(left(1) + COIN_STAND + 2, 227, 10, 4), block(left(2) + FOUR_TABLE + 3, 226, 38, 5)]; // coin, four in a row
  if (CHRISTMAS) things.push(block(187, 280, 18, 7));
  return open.map((ok, i) => ok && !reaches(things, i));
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

/** Where each room's ball lies at first. */
export const ballHome = (zone: number): P =>
  zone === 0 ? { x: 390, y: 402 } : zone === 3 ? { x: 206, y: 358 } : { x: left(zone) + (zone === 1 ? 108 : 136), y: zone === 1 ? 218 : 200 };
/** The hammock. */
export const BED: P = { x: 532, y: 288 };
/** Where to stand for a drink, best first. */
export const drinkSpots = (zone: number): P[] =>
  zone === 3 ? [{ x: 58, y: 278 }, { x: 58, y: 294 }] : [{ x: left(zone) + 78, y: 226 }, { x: left(zone) + 92, y: 226 }];
export const atDrinks = (p: P, zone: number) => drinkSpots(zone).some((s) => near(s, p) < 2);
export function drinksAt(p: P): number | undefined {
  if (isIn(block(0, 240, 50, 46), p)) return 3;
  return pantryPart(p, 1);
}
/** The room, if a point is on the `part`th part of its pantry. */
function pantryPart(p: P, part: number) {
  const room = INDOORS.find((n) => isIn({ ...PANTRY, x: left(n) + PANTRY.x }, p));
  if (room === undefined) return undefined;
  const x = Math.trunc(p.x) - left(room) - PANTRY.x;
  return (x < PANTRY_PARTS[1] ? 0 : x < PANTRY_PARTS[2] ? 1 : 2) === part ? room : undefined;
}
export const coffeeAt = (p: P) => pantryPart(p, 0);
/** What's on the rack, from the top shelf down. What someone nibbles travels as their `drink`. */
export type Snack = "chips" | "cookies" | "popcorn";
export const SNACKS: Snack[] = ["chips", "cookies", "popcorn"];
export function snackAt(p: P): { room: number; snack: Snack } | undefined {
  const room = pantryPart(p, 2);
  return room === undefined ? undefined : { room, snack: p.y < 191 ? "chips" : p.y < 201 ? "cookies" : "popcorn" };
}
export const isBed = (p: P) => isIn(block(506, 262, 52, 40), p);
/** Where a room's mirror ball hangs. */
export const mirrorBallX = (room: number) => left(room) + (room === 1 ? 114 : 122);
/** Where to stand to decorate a room's tree, best first. */
export const treeSpots = (room: number): P[] =>
  room === 3 ? [{ x: 178, y: 282 }, { x: 178, y: 266 }] : [{ x: left(room) + 226, y: 194 }, { x: left(room) + 210, y: 194 }];
/** The tree's top left corner. */
export const tree = (room: number): P => (room === 3 ? { x: 184, y: 247 } : { x: left(room) + 234, y: 172 });
export const treeAt = (p: P) => (CHRISTMAS ? [1, 2, 3].find((n) => isIn(block(tree(n).x, tree(n).y, n === 3 ? 24 : 38, n === 3 ? 40 : 62), p)) : undefined);
/** Which row of deck chairs a point is on. */
export function sofaAt(p: P): number | undefined {
  const i = SOFAS.findIndex(([x, y]) => isIn(block(x - 3, y - 6, 72, 30), p));
  return i < 0 ? undefined : i;
}
export const near = (a: P, b: P) => Math.hypot(a.x - b.x, a.y - b.y);
export const same = (a: P, b: P) => a.x === b.x && a.y === b.y;

// ------------------------------------------------------------------ people

/** Shirt colours matching the panel's, the same as the Mac's. */
export const SHIRTS = [0xff5c8a, 0xff9f43, 0x4cc26a, 0x3fb8c4, 0x4d8dff, 0xa46bf5, 0xf7d046, 0xf2545b];

export interface Person {
  id: string; name: string; shirt: number; room: number;
  talking?: boolean; muted?: boolean; dnd?: boolean; hand?: boolean; sharing?: boolean;
  /** A spot they chose themselves; without one they're in their own chair. */
  target?: P;
  /** "water", "mug" or "coffee" (a coconut) while they have a drink, or a snack: "chips", "cookies" or "popcorn". */
  drink?: string; lie?: boolean;
  /** A reaction, and a count so the same one can be sent twice. */
  react?: string; reactN?: number;
  /** An activity, and what they have in hand. */
  act?: string; item?: string; itemN?: number;
  /** What came out of today's gift, if they have it on. */
  wear?: string;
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
        else out.set(p.id, { point: BED, atDesk: false, sits: true, faces: "down" });
        continue;
      }
      const i = all.findIndex((s) => s.sits && Math.hypot(s.point.x - t.x, s.point.y - t.y) < 1.5);
      if (i >= 0 && !taken.has(i)) { taken.add(i); out.set(p.id, all[i]); }
      else if (i < 0 && isOpen(t)) out.set(p.id, { point: t, atDesk: false, sits: false, faces: "down" });
      else rest.push(p);
    }
    for (const p of rest) {
      const best = bestSeats(room), first = hashID(p.id) % best, order: number[] = [];
      for (let k = 0; k < best; k++) order.push((first + k) % best);
      for (let k = best; k < all.length; k++) order.push(k);
      const free = order.find((k) => !taken.has(k)) ?? chairs;
      taken.add(free);
      out.set(p.id, all[free]);
    }
  }
  return out;
}

