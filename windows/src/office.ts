// The virtual office: the three rooms and a lounge with everyone online as a small
// character, the same as the Mac app's OfficeArt.swift and Office.swift. The floor plan,
// seating, looks and messages must stay identical, so everyone sees the same office.

// ------------------------------------------------------------------ floor plan

export const OW = 560, OH = 360;
const ROOM_W = 180, WALL_H = 56, FLOOR_END = 262;
const idiv = (a: number, b: number) => Math.trunc(a / b);
const left = (room: number) => 5 + (room - 1) * 185;
const center = (room: number) => left(room) + 90;

export interface P { x: number; y: number }
export interface Spot { point: P; atDesk: boolean; sits: boolean }
const DESK_W = 68, DESK_H = 32;
const DESKS = [[10, 94], [102, 94], [10, 168], [102, 168]];
const SOFAS = [[150, 284], [344, 284]];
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
const cellOf = (p: P) => (p.x >= 0 && p.y >= 0 && p.x < OW && p.y < OH ? idiv(p.y, CELL) * COLS + idiv(p.x, CELL) : -1);
const middle = (i: number): P => ({ x: (i % COLS) * CELL + 2, y: idiv(i, COLS) * CELL + 2 });
export const isOpen = (p: P) => open[cellOf(p)] === true;

function nearestOpen(p: P, limit = Infinity): P | undefined {
  if (isOpen(p)) return p;
  let best: P | undefined, distance = limit;
  open.forEach((ok, i) => {
    if (!ok) return;
    const q = middle(i), d = Math.hypot(q.x - p.x, q.y - p.y);
    if (d < distance) { best = q; distance = d; }
  });
  return best;
}
export function clearLine(a: P, b: P) {
  const steps = Math.max(1, Math.trunc(Math.hypot(b.x - a.x, b.y - a.y) / 2));
  for (let i = 0; i <= steps; i++) if (!isOpen({ x: a.x + ((b.x - a.x) * i) / steps, y: a.y + ((b.y - a.y) * i) / steps })) return false;
  return true;
}
/** Corners to walk through from `a` to `b`, ending exactly at `b` (which may be a chair). */
export function path(a: P, b: P): P[] {
  if (clearLine(a, b)) return [b];
  const start = nearestOpen(a), end = nearestOpen(b);
  if (!start || !end) return [b];
  const s = cellOf(start), e = cellOf(end), cost = new Array<number>(open.length).fill(-1), queue = [e];
  cost[e] = 0;
  const neighbours = (i: number) => {
    const c = i % COLS, r = idiv(i, COLS), out: number[] = [];
    const ok = (cc: number, rr: number) => cc >= 0 && rr >= 0 && cc < COLS && rr < ROWS && open[rr * COLS + cc];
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
    while (far > at + 1 && !clearLine(raw[at], raw[far])) far--;
    way.push(raw[far]);
    at = far;
  }
  const last = way[way.length - 1];
  if (last.x !== b.x || last.y !== b.y) way.push(b);
  return way;
}

// ------------------------------------------------------------------ people

export interface Person {
  id: string; name: string; shirt: number; room: number;
  talking?: boolean; muted?: boolean; dnd?: boolean; hand?: boolean; sharing?: boolean;
  /** A spot they chose themselves; without one they're in their own chair. */
  target?: P;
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

type Facing = "down" | "up" | "left" | "right";
interface Walker {
  person: Person; position: P; goal: P; path: P[]; facing: Facing;
  sits: boolean; atDesk: boolean; walked: number; walking: boolean;
}
const seated = (w: Walker) => w.sits && !w.path.length && !w.walking;
const same = (a: P, b: P) => a.x === b.x && a.y === b.y;
const facingOf = (dx: number, dy: number): Facing => (Math.abs(dx) >= Math.abs(dy) ? (dx < 0 ? "left" : "right") : dy < 0 ? "up" : "down");
const SPEED = 105, KEY_SPEED = 90;

export const office = {
  walkers: new Map<string, Walker>(),
  light: [1, 0, 0, 0],
  myTarget: undefined as P | undefined,
  hovered: undefined as number | undefined,
  keys: new Set<Facing>(),
  roster: [] as Person[],
  me: "",
  /** Asks the panel to join a room, or leave mine (0). */
  go: (_room: number) => {},
};
let lastStep = -Infinity;
/** The panel takes a moment to answer; until then, I'm in the room I asked for. */
let pending: { room: number; until: number } | undefined;

function goTo(room: number, now: number) {
  pending = { room, until: now + 1500 };
  office.go(room);
}

/** Moves everyone on to `now` (milliseconds). */
export function stepOffice(now: number) {
  const gap = (now - lastStep) / 1000, fresh = gap > 1.5 || gap < 0, dt = Math.min(0.1, Math.max(0, gap));
  lastStep = now;
  moveMe(dt, now);
  const people = office.roster.map((p) => ({ ...p }));
  const mine = people.find((p) => p.id === office.me);
  if (mine) {
    if (pending && (pending.room === mine.room || now > pending.until)) pending = undefined;
    if (pending) mine.room = pending.room;
    // I went to another room some other way: my old spot no longer counts.
    const zone = office.myTarget && roomAt(office.myTarget);
    if (zone !== undefined && zone !== mine.room) office.myTarget = undefined;
    mine.target = office.myTarget;
  }
  const seats = places(people), here = new Set(people.map((p) => p.id));
  for (const id of [...office.walkers.keys()]) if (!here.has(id)) office.walkers.delete(id);
  for (const person of people) {
    const place = seats.get(person.id)!;
    let w = office.walkers.get(person.id);
    // Someone who comes online walks in through the lounge.
    if (!w) office.walkers.set(person.id, (w = { person, position: { x: 14, y: 328 }, goal: { x: -1, y: -1 }, path: [], facing: "down", sits: false, atDesk: false, walked: 0, walking: false }));
    w.person = person;
    if (fresh) Object.assign(w, { position: place.point, goal: place.point, path: [], walking: false, sits: place.sits, atDesk: place.atDesk, facing: "down" });
    else if (person.id === office.me && office.keys.size) Object.assign(w, { goal: place.point, path: [], sits: false });
    else {
      if (!same(w.goal, place.point)) Object.assign(w, { goal: place.point, sits: place.sits, atDesk: place.atDesk, path: same(w.position, place.point) ? [] : path(w.position, place.point) });
      walk(w, SPEED * dt);
    }
  }
  for (let room = 1; room <= 3; room++) {
    const on = office.hovered === room || people.some((p) => p.room === room);
    office.light[room] = fresh ? (on ? 1 : 0) : Math.min(1, Math.max(0, office.light[room] + (on ? dt : -dt) * 2.5));
  }
}

function walk(w: Walker, distance: number) {
  let rest = distance;
  w.walking = w.path.length > 0;
  while (rest > 0 && w.path.length) {
    const next = w.path[0], dx = next.x - w.position.x, dy = next.y - w.position.y, d = Math.hypot(dx, dy);
    if (d > 0.5) w.facing = facingOf(dx, dy);
    if (d <= rest) { w.position = next; w.path = w.path.slice(1); rest -= d; w.walked += d; }
    else { w.position = { x: w.position.x + (dx / d) * rest, y: w.position.y + (dy / d) * rest }; w.walked += rest; rest = 0; }
  }
  if (!w.path.length && w.sits) w.facing = "down";
}

/** Walks me with the keys. Crossing a doorway joins that room, or leaves mine. */
function moveMe(dt: number, now: number) {
  const w = office.walkers.get(office.me), k = office.keys;
  if (!w || !k.size) return;
  const dx = (k.has("right") ? 1 : 0) - (k.has("left") ? 1 : 0), dy = (k.has("down") ? 1 : 0) - (k.has("up") ? 1 : 0);
  w.walking = dx !== 0 || dy !== 0;
  if (!w.walking) return;
  // Getting up from a chair: step to the nearest bit of floor first.
  if (!isOpen(w.position)) w.position = nearestOpen(w.position) ?? w.position;
  const d = (KEY_SPEED * dt) / Math.hypot(dx, dy);
  w.facing = facingOf(dx, dy);
  // Sliding along walls: try each direction on its own.
  const sideways = { x: w.position.x + dx * d, y: w.position.y };
  if (isOpen(sideways)) w.position = sideways;
  const along = { x: w.position.x, y: w.position.y + dy * d };
  if (isOpen(along)) w.position = along;
  w.walked += KEY_SPEED * dt;
  w.path = [];
  w.sits = false;
  office.myTarget = w.position;
  const zone = roomAt(w.position);
  if (zone !== undefined && zone !== w.person.room) { w.person.room = zone; goTo(zone, now); }
}

/** A click: walk there, and join the room it's in (the lounge means leaving mine). */
export function clickOffice(p: P, now: number) {
  const w = office.walkers.get(office.me);
  if (!w) return;
  const zone = clickedRoom(p), others = [...office.walkers].filter(([id]) => id !== office.me).map(([, o]) => o.goal);
  const chair = spots(zone).filter((s) => s.sits).map((s) => ({ at: s.point, d: Math.hypot(s.point.x - p.x, s.point.y - 6 - p.y) }))
    .filter((c) => c.d < 14 && !others.some((o) => Math.hypot(o.x - c.at.x, o.y - c.at.y) < 1.5))
    .sort((a, b) => a.d - b.d)[0]?.at;
  let floor = nearestOpen(p, 16);
  if (floor && roomAt(floor) !== zone) floor = undefined;
  if (zone === w.person.room) office.myTarget = chair ?? floor ?? office.myTarget;
  else { office.myTarget = chair ?? floor; goTo(zone, now); }
}

// ------------------------------------------------------------------ pixels

function mix(a: number, b: number, t: number) {
  const m = (s: number) => Math.trunc(((a >> s) & 255) * (1 - t) + ((b >> s) & 255) * t) << s;
  return m(16) | m(8) | m(0);
}
const FONT: Record<string, string[]> = {
  R: ["##.", "#.#", "##.", "#.#", "#.#"], O: ["###", "#.#", "#.#", "#.#", "###"], M: ["#.#", "###", "###", "#.#", "#.#"],
  L: ["#..", "#..", "#..", "#..", "###"], U: ["#.#", "#.#", "#.#", "#.#", "###"], N: ["##.", "#.#", "#.#", "#.#", "#.#"],
  G: ["###", "#..", "#.#", "#.#", "###"], E: ["###", "#..", "##.", "#..", "###"],
  "1": [".#.", "##.", ".#.", ".#.", "###"], "2": ["###", "..#", "###", "#..", "###"], "3": ["###", "..#", ".##", "..#", "###"],
  z: ["###", "..#", ".#.", "#..", "###"],
};

/** A small picture made of whole pixels. Colours are 0xRRGGBB. */
class Pix {
  readonly canvas = document.createElement("canvas");
  readonly g: CanvasRenderingContext2D;
  readonly w: number;
  readonly h: number;
  constructor(w: number, h: number) {
    this.w = w;
    this.h = h;
    this.canvas.width = w;
    this.canvas.height = h;
    this.g = this.canvas.getContext("2d")!;
    this.g.imageSmoothingEnabled = false;
  }
  rect(x: number, y: number, w: number, h: number, c: number, alpha = 1) {
    if (w <= 0 || h <= 0) return;
    this.g.globalAlpha = Math.max(0, alpha);
    this.g.fillStyle = "#" + c.toString(16).padStart(6, "0");
    this.g.fillRect(x, y, w, h);
    this.g.globalAlpha = 1;
  }
  soft(x: number, y: number, w: number, h: number, c: number, alpha = 1) {
    this.rect(x + 1, y, w - 2, 1, c, alpha);
    this.rect(x, y + 1, w, h - 2, c, alpha);
    this.rect(x + 1, y + h - 1, w - 2, 1, c, alpha);
  }
  ellipse(cx: number, cy: number, rx: number, ry: number, c: number, alpha = 1) {
    for (let dy = -ry; dy <= ry; dy++) {
      const half = Math.trunc(rx * Math.sqrt(1 - (dy / ry) ** 2));
      this.rect(cx - half, cy + dy, half * 2, 1, c, alpha);
    }
  }
  text(s: string, x: number, y: number, c: number) {
    [...s].forEach((ch, i) => this.stamp(FONT[ch] ?? [], x + i * 4, y, c));
  }
  stamp(rows: string[], x: number, y: number, c: number) {
    rows.forEach((row, r) => [...row].forEach((cell, k) => { if (cell === "#") this.rect(x + k, y + r, 1, 1, c); }));
  }
  /** Puts a dark line round everything drawn so far. */
  outlined(c: number): Pix {
    const { w, h } = this, from = this.g.getImageData(0, 0, w, h), out = this.g.getImageData(0, 0, w, h);
    const full = (x: number, y: number) => x >= 0 && y >= 0 && x < w && y < h && from.data[(y * w + x) * 4 + 3] > 0;
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++)
      if (!full(x, y) && (full(x - 1, y) || full(x + 1, y) || full(x, y - 1) || full(x, y + 1))) out.data.set([c >> 16, (c >> 8) & 255, c & 255, 255], (y * w + x) * 4);
    this.g.putImageData(out, 0, 0);
    return this;
  }
}

const INK = 0x1a1830;
const THEMES = [
  { wall: 0x6a6da8, floor: 0x3a4578, rug: 0x4f62a8, accent: 0x8fb4ff },
  { wall: 0x4f8c8c, floor: 0x2f5a66, rug: 0x3f8579, accent: 0x7fe0c0 },
  { wall: 0x95608f, floor: 0x573a66, rug: 0x8a4f86, accent: 0xffa9c6 },
];

const HAIRS = [0x3b2a26, 0x6b3f26, 0xa8602f, 0xd9a441, 0x2a2d45, 0x8a3b4c], SKINS = [0xf6d0b1, 0xe8b48c, 0xc98d63, 0x9c6644, 0x74492f];
export function lookOf(id: string, shirt: number) {
  const h = hashID(id);
  return { hair: h % 6, hairColour: HAIRS[idiv(h, 7) % 6], skin: SKINS[idiv(h, 53) % 5], shirt };
}
interface Pose { facing: Facing; step: number; blink: boolean; mouthOpen: boolean; sitting: boolean }
const people = new Map<string, Pix>();
/** A person, 22 × 31 pixels. Feet at the bottom, middle at x = 11. */
function personSprite(id: string, shirt: number, p: Pose): Pix {
  const key = [id, shirt, p.facing, p.step, p.blink, p.mouthOpen, p.sitting].join();
  let hit = people.get(key);
  if (!hit) people.set(key, (hit = drawPerson(lookOf(id, shirt), p)));
  return hit;
}
function drawPerson(l: ReturnType<typeof lookOf>, p: Pose): Pix {
  const g = new Pix(22, 31);
  const side = p.facing === "left" || p.facing === "right", back = p.facing === "up";
  const dark = 0x1d1a2f;
  const shirtDark = mix(l.shirt, 0x201a40, 0.32), shirtLight = mix(l.shirt, 0xffffff, 0.25);
  const hair = l.hairColour, hairLight = mix(hair, 0xffffff, 0.22), hairDark = mix(hair, 0x140f24, 0.35);
  const skinDark = mix(l.skin, 0x7a3040, 0.25);
  const trousers = 0x3c4468, shoes = 0x26283d;

  // Long hair falls behind the body.
  if (l.hair === 4 && !back) { g.soft(4, 10, 14, 11, hairDark); }

  // Legs
  if (p.sitting) {
    g.rect(6, 25, 4, 3, trousers); g.rect(12, 25, 4, 3, trousers);
    g.rect(6, 28, 4, 2, shoes); g.rect(12, 28, 4, 2, shoes);
  } else if (side) {
    const spread = p.step === 1 ? 3 : p.step === 2 ? -1 : 1;
    g.rect(9 - spread, 24, 4, 4, mix(trousers, 0, 0.25)); g.rect(9 - spread, 28, 5, 2, shoes);
    g.rect(9 + spread, 24, 4, 4, trousers); g.rect(9 + spread, 28, 5, 2, shoes);
  } else {
    const l1 = p.step === 1 ? 2 : 0, l2 = p.step === 2 ? 2 : 0;
    g.rect(7, 24, 3, 4 - l1, trousers); g.rect(7, 28 - l1, 3, 2, shoes);
    g.rect(12, 24, 3, 4 - l2, trousers); g.rect(12, 28 - l2, 3, 2, shoes);
  }

  // Body and arms
  g.soft(6, 16, 10, 9, l.shirt);
  g.rect(6, 22, 10, 2, shirtDark);
  g.rect(7, 16, 8, 1, shirtLight);
  if (side) {
    const swing = p.step === 1 ? -2 : p.step === 2 ? 2 : 0;
    g.rect(9 + swing, 18, 4, 5, shirtDark); g.rect(9 + swing, 23, 4, 2, l.skin);
  } else {
    const a1 = p.step === 1 ? 1 : 0, a2 = p.step === 2 ? 1 : 0;
    g.rect(4, 17, 2, 5 - a1, shirtDark); g.rect(4, 22 - a1, 2, 2, l.skin);
    g.rect(16, 17, 2, 5 - a2, shirtDark); g.rect(16, 22 - a2, 2, 2, l.skin);
    if (!back) { g.rect(9, 16, 4, 1, skinDark); g.rect(10, 17, 2, 1, skinDark); }
  }

  // Head (drawn facing right when sideways, then mirrored for left)
  g.soft(4, 5, 14, 12, l.skin);
  g.rect(5, 16, 12, 1, skinDark);
  if (side) {
    g.rect(4, 4, 7, 8, hair);
    g.rect(14, 10, 2, p.blink ? 1 : 3, dark);
    if (!p.blink) { g.rect(14, 10, 1, 1, 0xffffff); }
    g.rect(11, 13, 2, 1, 0xf08c8c, 0.6);
    g.rect(15, 14, 2, p.mouthOpen ? 2 : 1, 0x8a3b3b);
  } else if (!back) {
    for (const x of [7, 13]) {
      g.rect(x, p.blink ? 12 : 10, 2, p.blink ? 1 : 3, dark);
      if (!p.blink) { g.rect(x, 10, 1, 1, 0xffffff); }
    }
    g.rect(5, 13, 2, 1, 0xf08c8c, 0.6); g.rect(15, 13, 2, 1, 0xf08c8c, 0.6);
    g.rect(10, 14, 2, p.mouthOpen ? 2 : 1, 0x8a3b3b);
  }

  // Hair
  const cap = l.hair === 5;
  const top = cap ? l.shirt : hair, topLight = cap ? shirtLight : hairLight;
  g.soft(4, 3, 14, 5, top);
  g.rect(6, 2, 10, 1, top);
  g.rect(7, 3, 6, 1, topLight);
  if (back) {
    g.soft(4, 4, 14, l.hair === 1 || l.hair === 4 ? 13 : 10, cap ? shirtDark : hair);
    g.rect(6, 5, 8, 1, topLight);
    if (cap) { g.rect(5, 12, 12, 3, hair); }
  } else if (!cap) {
    // A fringe
    g.rect(4, 7, 3, 3, hair);
    if (!side) { g.rect(15, 7, 3, 3, hair); g.rect(8, 8, 3, 1, hair); }
  }
  switch (l.hair) {
  case 1: // bob
    g.rect(3, 6, 2, 10, hair);
    if (!side) { g.rect(17, 6, 2, 10, hair); }
   break;
  case 2: // spikes
    for (const x of [5, 9, 13]) { g.rect(x, 1, 3, 2, hair); g.rect(x + 1, 0 + 1, 1, 1, hairLight); }
   break;
  case 3: // two buns
    for (const x of side ? [3] : [2, 15]) { g.soft(x, 1, 5, 5, hair); g.rect(x + 1, 2, 2, 1, hairLight); }
   break;
  case 4: // long
    g.rect(3, 6, 2, 13, hair);
    if (!side) { g.rect(17, 6, 2, 13, hair); }
    if (back) { g.soft(4, 6, 14, 15, hair); g.rect(8, 8, 1, 11, hairDark); g.rect(13, 8, 1, 11, hairDark); }
   break;
  case 5: // beanie
    g.rect(4, 7, 14, 2, shirtDark); g.soft(9, 1, 4, 2, shirtLight);
   break;
  }

  g.outlined(dark);
  if (p.facing !== "left") return g;
  const mirrored = new Pix(22, 31);
  mirrored.g.setTransform(-1, 0, 0, 1, 22, 0);
  mirrored.g.drawImage(g.canvas, 0, 0);
  return mirrored;
}

function paintRoom(m: Pix, room: number) {
  const t = THEMES[room - 1]!, x = left(room), w = ROOM_W, wall = WALL_H;
  // Floor tiles
  m.rect(x, wall, w, FLOOR_END - wall, t.floor);
  for (let r = 0; r < 11; r++) {
    for (let c = 0; c < 9; c++) if ((r + c) % 2 === 0) { m.rect(x + c * 20, wall + r * 20, 20, Math.min(20, FLOOR_END - wall - r * 20), 0xffffff, 0.035); }
  }
  m.rect(x, wall, w, 5, 0x0a0820, 0.35);
  m.rect(x, wall + 5, w, 3, 0x0a0820, 0.18);
  m.rect(x, wall, 3, FLOOR_END - wall, 0x0a0820, 0.25);
  // Rug by the door
  m.ellipse(x + 90, 222, 36, 13, mix(t.rug, 0, 0.3));
  m.ellipse(x + 90, 221, 34, 12, t.rug);
  m.ellipse(x + 90, 221, 27, 8, mix(t.rug, 0xffffff, 0.12));
  // Sunlight falling from the window
  for (let row = 0; row < 120; row++) { m.rect(x + 12 + idiv(row, 3), wall + row, 58 + idiv(row, 8), 1, 0xfff2c8, 0.13 * (1 - (row) / 120)); }

  // Wall
  m.rect(x, 0, w, wall, t.wall);
  for (let i = 0; i < w; i += 12) { m.rect(x + i, 4, 1, wall - 8, 0, 0.05); }
  m.rect(x, 0, w, 4, mix(t.wall, 0, 0.55));
  m.rect(x, 4, w, 2, 0, 0.18);
  m.rect(x, wall - 5, w, 5, mix(t.wall, 0xffffff, 0.3));
  m.rect(x, wall - 1, w, 1, INK);

  // Window: sky, a cloud and a skyline
  m.rect(x + 10, 9, 62, 38, INK); m.rect(x + 11, 10, 60, 36, 0xe8e2f0);
  for (let i = 0; i < 32; i++) { m.rect(x + 13, 12 + i, 56, 1, mix(0x74c4ea, 0xd6f3ea, (i) / 32)); }
  m.soft(x + 20 + room * 6, 18, 16, 4, 0xffffff); m.soft(x + 24 + room * 6, 15, 8, 4, 0xffffff);
  for (const [i, h] of [9, 14, 7, 17, 11, 6, 13].entries()) {
    const height = (h + room * 3) % 14 + 5;
    m.rect(x + 13 + i * 8, 44 - height, 8, height, i % 2 === 0 ? 0x7ba6c4 : 0x6a93b5);
    for (let k = 46 - height; k < 43; k += 4) { m.rect(x + 15 + i * 8, k, 2, 1, 0xd9eef5); }
  }
  m.rect(x + 40, 12, 2, 32, 0xe8e2f0); m.rect(x + 13, 27, 56, 1, 0xe8e2f0);
  m.rect(x + 8, 46, 66, 3, 0xf6f2fa); m.rect(x + 8, 49, 66, 1, INK, 0.5);

  // Sign, with a clock or picture under it
  m.soft(x + 75, 9, 30, 11, INK); m.soft(x + 76, 10, 28, 9, 0xf4efe2);
  m.text(`ROOM ${room}`, x + 79, 12, 0x2a2745);
  switch (room) {
  case 1:
    m.ellipse(x + 90, 34, 9, 8, INK); m.ellipse(x + 90, 34, 7, 6, 0xffffff);
    m.rect(x + 90, 29, 1, 6, INK); m.rect(x + 90, 34, 4, 1, 0xd9455f);
   break;
  case 2:
    m.rect(x + 81, 25, 18, 18, INK); m.rect(x + 82, 26, 16, 16, 0xf3e3bd);
    m.ellipse(x + 90, 36, 6, 4, 0x4c9a6a); m.rect(x + 82, 37, 16, 5, 0x3c7d8c); m.ellipse(x + 94, 30, 2, 2, 0xf08a4b);
   break;
  default:
    for (const [i, c] of [0xffd166, 0xef6f8f, 0x7fd6c2, 0xffffff].entries()) {
      m.rect(x + 81 + i % 2 * 10, 25 + idiv(i, 2) * 10, 9, 9, INK, 0.35); m.rect(x + 80 + i % 2 * 10, 24 + idiv(i, 2) * 10, 9, 9, c);
      m.rect(x + 82 + i % 2 * 10, 27 + idiv(i, 2) * 10, 5, 1, INK, 0.4);
    }
  }
  // Wall screen (its picture is drawn live)
  m.soft(x + 112, 8, 60, 38, INK); m.rect(x + 114, 10, 56, 33, 0x2b2f4d);
  m.rect(x + 114, 44, 56, 1, 0x4a4e73);
}

function paintLounge(m: Pix) {
  const y0 = FLOOR_END;
  for (let r = 0; r < 13; r++) {
    m.rect(2, y0 + r * 8, OW - 4, 8, r % 2 === 0 ? 0x94664a : 0x8c5f45);
    m.rect(2, y0 + r * 8, OW - 4, 1, 0x744b38);
    for (let c = 0; c < 7; c++) { m.rect(c * 90 + (r * 37) % 90, y0 + r * 8, 1, 8, 0x744b38); }
  }
  m.rect(2, y0, OW - 4, 4, 0x140a18, 0.3);
  // Rugs under the sofas, and a mat at each door
  for (const s of SOFAS) {
    m.soft(s[0] - 14, 300, 94, 38, 0x3f3763); m.soft(s[0] - 12, 302, 90, 34, 0x5a4f8c);
    for (let i = 0; i < 11; i++) { m.rect(s[0] - 8 + i * 8, 305, 4, 2, 0x8478bd); m.rect(s[0] - 8 + i * 8, 331, 4, 2, 0x8478bd); }
  }
  for (let room = 1; room <= 3; room++) {
    const x = center(room), t = THEMES[room - 1]!;
    m.rect(x - 16, 246, 32, 18, mix(t.floor, 0, 0.25));
    m.soft(x - 13, 266, 26, 9, mix(t.rug, 0, 0.35)); m.soft(x - 12, 267, 24, 7, t.rug);
  }
  m.text("LOUNGE", 269, 346, 0xc79a72);
  m.rect(0, 0, 2, OH, INK); m.rect(OW - 2, 0, 2, OH, INK); m.rect(0, OH - 3, OW, 3, INK);
}

function made(w: number, h: number, draw: (m: Pix) => void, line = true) {
  const m = new Pix(w, h);
  draw(m);
  return line ? m.outlined(INK) : m;
}
const desk = (seed: number) => made(70, 38, (m) => {
    const wood = 0xd19a62;
    m.rect(3, 21, 64, 13, 0x8d5d42);
    m.rect(3, 21, 64, 2, 0x6d4535);
    m.rect(34, 23, 2, 11, 0x7a4f3a);
    m.rect(3, 34, 4, 3, 0x5d3b30); m.rect(63, 34, 4, 3, 0x5d3b30);
    m.soft(1, 5, 68, 16, wood);
    m.rect(2, 5, 66, 2, 0xe6b57c); m.rect(1, 19, 68, 2, 0xb27b4c);
    for (const [i, x] of [18, 52].entries()) {
      // Laptop, seen from behind
      m.soft(x - 8, 8, 16, 10, 0x3d4263); m.soft(x - 7, 8, 14, 8, 0x7f88b3);
      m.rect(x - 6, 8, 12, 1, 0xaab2d6); m.rect(x - 1, 11, 2, 2, 0xe9ecff);
      m.rect(x - 9, 17, 18, 1, 0x2d3150);
      switch ((seed + i * 3) % 5) {
      case 0: m.rect(x + 10, 10, 4, 5, 0xf1f1f6); m.rect(x + 14, 11, 1, 3, 0xf1f1f6); m.rect(x + 11, 10, 2, 1, 0x6b4028); break;
      case 1: m.rect(x - 15, 9, 6, 8, 0xf6f3e8); m.rect(x - 14, 11, 4, 1, 0xa9a5b8); m.rect(x - 14, 13, 3, 1, 0xa9a5b8); break;
      case 2: m.rect(x + 9, 6, 6, 3, 0xd9556b); m.rect(x + 9, 9, 6, 3, 0x4d8fd1); m.rect(x + 9, 12, 6, 3, 0xf2c14e); break;
      case 3: m.rect(x - 14, 11, 4, 4, 0xb5593c); m.rect(x - 15, 6, 6, 5, 0x55a868); m.rect(x - 13, 5, 2, 3, 0x7cc98a); break;
      default: m.soft(x + 10, 11, 4, 4, 0x7fd6c2); m.rect(x + 11, 8, 1, 3, 0xf2c14e); m.rect(x + 13, 7, 1, 4, 0xd9556b);
      }
    }
});
const lowWall = (room: number) => made(74, 19, (m) => {
    const c = THEMES[room - 1]!.wall;
    m.rect(0, 0, 74, 19, INK);
    m.rect(0, 1, 74, 4, mix(c, 0xffffff, 0.35));
    m.rect(0, 5, 74, 13, mix(c, 0, 0.25));
    m.rect(0, 5, 74, 2, 0, 0.2); m.rect(0, 15, 74, 3, mix(c, 0, 0.45));
}, false);
const plant = (big: boolean) => made(24, 40, (m) => {
    m.rect(7, 28, 10, 9, 0xb4573d); m.rect(6, 27, 12, 3, 0xd0704f); m.rect(8, 36, 8, 2, 0x8d3f2f);
    const a = 0x2f7d57, b = 0x46a56c, c = 0x79cf8a;
    if (big) {
      m.ellipse(12, 17, 9, 9, a); m.ellipse(7, 12, 5, 5, b); m.ellipse(16, 11, 5, 6, b); m.ellipse(12, 7, 5, 5, b); m.ellipse(12, 19, 6, 4, b);
      for (const [x, y] of [[5, 10], [11, 5], [16, 8], [10, 14], [15, 17], [7, 19]]) { m.rect(x, y, 3, 1, c); }
      m.rect(6, 15, 2, 2, 0xf26d6d); m.rect(17, 14, 2, 2, 0xf26d6d);
    } else {
      m.rect(11, 14, 2, 14, a);
      for (const [x, y, w] of [[3, 18, 8], [13, 15, 8], [5, 11, 7], [12, 9, 7], [9, 6, 6]]) { m.soft(x, y, w, 5, b); m.rect(x + 1, y + 1, w - 3, 1, c); }
    }
});
const chair = () => made(18, 22, (m) => {
  m.soft(2, 2, 14, 13, 0x3b3f66); m.soft(3, 3, 12, 10, 0x555b8e); m.rect(4, 3, 10, 1, 0x7279b0);
  m.rect(7, 15, 4, 5, 0x2c2f4d);
});
const cabinet = () => made(24, 39, (m) => {
  m.rect(2, 12, 20, 25, 0x6f769f); m.rect(2, 12, 20, 3, 0x9aa1c9);
  for (const y of [17, 24, 31]) { m.rect(4, y, 16, 5, 0x5a608a); m.rect(10, y + 2, 4, 1, 0xdfe3f7); }
  m.rect(5, 7, 9, 5, 0x343a5c); m.rect(6, 5, 7, 3, 0xf2f2f7); m.rect(16, 8, 3, 4, 0xf2c14e);
});
const shelf = () => made(24, 39, (m) => {
  m.rect(2, 6, 20, 31, 0x7a4c37); m.rect(2, 6, 20, 2, 0xb07a54);
  const books = [0xd9556b, 0x4d8fd1, 0xf2c14e, 0x55a868, 0xa07fd6, 0xf1f1f6];
  for (const [r, y] of [9, 19, 29].entries()) {
    m.rect(3, y, 18, 8, 0x4e2f27);
    for (let i = 0; i < 6; i++) { const h = 5 + (i * 3 + r) % 3; m.rect(4 + i * 3, y + 8 - h, 2, h, books[(i + r * 2) % 6]); }
  }
});
const cooler = () => made(24, 39, (m) => {
  m.soft(6, 3, 12, 13, 0x8fd3f0); m.rect(8, 5, 2, 8, 0xd8f3ff); m.rect(6, 11, 12, 1, 0x64b4da);
  m.rect(5, 16, 14, 21, 0xe9ecf6); m.rect(5, 16, 14, 2, 0xffffff); m.rect(5, 33, 14, 4, 0xb8bed4);
  m.rect(8, 21, 3, 3, 0x4d8fd1); m.rect(13, 21, 3, 3, 0xd9556b); m.rect(7, 26, 10, 2, 0x9298b5);
});
const arcade = () => made(24, 39, (m) => {
  m.rect(3, 3, 18, 34, 0x5b3fa0); m.rect(3, 3, 18, 5, 0xf2c14e); m.rect(6, 5, 12, 1, 0xd9556b);
  m.rect(5, 10, 14, 10, 0x15182f); m.rect(7, 12, 3, 2, 0x7fe0c0); m.rect(12, 15, 4, 2, 0xff8fab); m.rect(9, 18, 2, 1, 0xffffff);
  m.rect(3, 22, 18, 4, 0x7d5fc7); m.rect(6, 21, 2, 3, 0xd9556b); m.rect(13, 23, 2, 1, 0x7fe0c0); m.rect(16, 23, 2, 1, 0xf2c14e);
  m.rect(9, 30, 6, 4, 0x33235f);
});
const sofa = () => made(72, 30, (m) => {
  m.soft(4, 2, 64, 16, 0xc95d63); m.rect(6, 2, 60, 2, 0xe88a86);
  for (const x of [25, 46]) { m.rect(x, 4, 1, 12, 0x9d434f); }
  m.soft(5, 15, 62, 9, 0xe07a78); m.rect(6, 22, 60, 4, 0xa94b56);
  for (const x of [25, 46]) { m.rect(x, 15, 1, 8, 0xa94b56); }
  m.soft(1, 9, 6, 17, 0xb9525b); m.soft(65, 9, 6, 17, 0xb9525b); m.rect(2, 9, 4, 1, 0xe88a86); m.rect(66, 9, 4, 1, 0xe88a86);
  m.rect(4, 26, 4, 2, 0x5d3b30); m.rect(64, 26, 4, 2, 0x5d3b30);
});
const coffeeBar = () => made(44, 36, (m) => {
  m.rect(1, 14, 42, 8, 0xe9dcc6); m.rect(1, 14, 42, 1, 0xffffff); m.rect(1, 22, 42, 12, 0x5f6b8f); m.rect(1, 22, 42, 2, 0x444d6e);
  m.rect(15, 24, 1, 10, 0x444d6e); m.rect(29, 24, 1, 10, 0x444d6e);
  m.soft(5, 3, 13, 14, 0x3a3e5c); m.rect(7, 5, 9, 3, 0xd9556b); m.rect(9, 10, 5, 5, 0x1f2238); m.rect(10, 12, 3, 3, 0xffffff);
  m.rect(23, 11, 4, 5, 0xffffff); m.rect(29, 11, 4, 5, 0xf2c14e); m.rect(35, 9, 5, 7, 0x7fd6c2);
});
const snackBar = () => made(44, 36, (m) => {
  m.rect(4, 1, 26, 33, 0xd9556b); m.rect(4, 1, 26, 3, 0xf48a94); m.rect(7, 6, 15, 20, 0x22284a);
  const snacks = [0xf2c14e, 0x7fd6c2, 0xff8fab, 0x8fb4ff, 0xffffff, 0x55a868];
  for (let r = 0; r < 3; r++) { for (let c = 0; c < 4; c++) { m.rect(8 + c * 3 + idiv(c, 2), 8 + r * 6, 2, 4, snacks[(r * 2 + c) % 6]) } }
  m.rect(24, 8, 4, 6, 0xffe08a); m.rect(7, 28, 15, 3, 0x7c2739);
  m.rect(33, 24, 8, 10, 0x6c7590); m.rect(32, 22, 10, 3, 0x9aa3bd);
});

/** Something with height: `y` is where it meets the floor, for drawing in order. */
interface Prop { pic: Pix; x: number; top: number; y: number }
let scenery: { ground: Pix; props: Prop[]; canvas: Pix } | undefined;
function buildScenery() {
  const ground = new Pix(OW, OH), props: Prop[] = [];
  ground.rect(0, 0, OW, OH, INK);
  for (let room = 1; room <= 3; room++) paintRoom(ground, room);
  paintLounge(ground);
  const add = (pic: Pix, x: number, top: number, y: number) => props.push({ pic, x, top, y });
  const seat = chair();
  for (let room = 1; room <= 3; room++) {
    const x = left(room);
    DESKS.forEach((d, i) => {
      add(desk(room * 4 + i), x + d[0] - 1, d[1] - 5, d[1] + DESK_H);
      for (const s of [17, 51]) add(seat, x + d[0] + s - 9, d[1] - 18, d[1] - 4);
    });
    for (const wx of [x, x + 106]) add(lowWall(room), wx, 243, 262);
    add(plant(room === 2), x + 3, 206, 244);
    add(plant(room !== 2), x + 153, 206, 244);
    add(room === 1 ? cabinet() : room === 2 ? cooler() : arcade(), x + 25, 206, 243);
    add(room === 3 ? cabinet() : shelf(), x + 130, 206, 243);
  }
  for (const s of SOFAS) add(sofa(), s[0] - 3, s[1] - 6, s[1] + 17);
  add(coffeeBar(), 4, 262, 297);
  add(snackBar(), 512, 262, 297);
  props.sort((a, b) => a.y - b.y);
  return { ground, props, canvas: new Pix(OW, OH) };
}

// ------------------------------------------------------------------ the picture

const HAND = ["...#.#...", ".#.#.#.#.", ".#.#.#.#.", ".#.#.#.#.", ".#######.", "########.", "########.", ".######..", "..####..."];
const MIC = ["..###..", "..###..", "..###..", "#.###.#", "#.###.#", ".#...#.", "..###..", "...#...", "..###.."];
const drop = (w: Walker) => (seated(w) ? (w.atDesk ? 8 : 5) : 0);

function drawWalker(m: Pix, w: Walker, t: number) {
  const seed = hashID(w.person.id) % 1000, talking = !!w.person.talking;
  const step = w.walking ? [0, 1, 0, 2][Math.trunc(w.walked / 6) % 4] : 0;
  const pose: Pose = { facing: w.facing, step, blink: (t + seed) % 3.7 < 0.13, mouthOpen: talking && Math.trunc(t * 7 + seed) % 2 === 0, sitting: seated(w) };
  const bob = w.walking ? (step === 0 ? 0 : -1) : talking ? -Math.trunc((t * 5 + seed) % 2) : Math.trunc((t * 0.9 + seed) % 2);
  const x = Math.round(w.position.x), y = Math.round(w.position.y) + drop(w);
  if (!seated(w)) m.ellipse(x, y, 7, 2, 0x0a0820, 0.35);
  m.g.drawImage(personSprite(w.person.id, w.person.shirt, pose).canvas, x - 11, y - 30 + bob);
}

function drawIcons(m: Pix, w: Walker, t: number) {
  const { hand, talking, dnd, muted } = w.person, quiet = muted && !talking;
  let x = Math.round(w.position.x) - idiv([hand, talking, dnd, quiet].filter(Boolean).length * 14, 2);
  const y = Math.round(w.position.y) - 31 + drop(w) - 11;
  if (hand) {
    const up = Math.trunc(t * 2) % 2;
    m.soft(x, y - up, 13, 13, INK); m.soft(x + 1, y + 1 - up, 11, 11, 0xffd60a);
    m.stamp(HAND, x + 2, y + 2 - up, INK);
    x += 14;
  }
  if (talking) {
    m.soft(x, y, 13, 10, INK); m.soft(x + 1, y + 1, 11, 8, 0xffffff); m.rect(x + 5, y + 10, 3, 1, INK); m.rect(x + 6, y + 9, 1, 1, 0xffffff);
    for (let i = 0; i < 3; i++) m.rect(x + 3 + i * 3, y + 4 - (Math.trunc(t * 6) % 3 === i ? 1 : 0), 2, 2, 0x3aa86b);
    x += 14;
  }
  if (dnd) {
    const lift = Math.trunc(((t * 0.8) % 1) * 4);
    m.text("z", x + 2, y + 6 - lift, 0xcfd6ff); m.text("z", x + 6, y + 1 - lift, 0xffffff);
    x += 14;
  }
  if (quiet) {
    m.soft(x, y - 1, 13, 13, INK); m.soft(x + 1, y, 11, 11, 0x4a4468);
    m.stamp(MIC, x + 3, y + 1, 0xffffff);
    for (let i = 0; i < 9; i++) m.rect(x + 2 + i, y + 1 + i, 2, 1, 0xff4d5e);
  }
}

/** The screen on a room's wall: busy while someone there is sharing. */
function wallScreen(m: Pix, room: number, t: number) {
  const x = left(room) + 114, y = 10, accent = THEMES[room - 1].accent;
  if ([...office.walkers.values()].some((w) => w.person.room === room && w.person.sharing)) {
    m.rect(x, y, 56, 33, 0x123b36);
    m.rect(x + 3, y + 3, 30, 2, 0x7dffb0); m.rect(x + 3, y + 7, 20, 1, 0x4fae86);
    for (let i = 0; i < 7; i++) { const h = 6 + Math.trunc(7 * (1 + Math.sin(t * 1.7 + i * 0.9))); m.rect(x + 4 + i * 7, y + 31 - h, 5, h, i % 2 === 0 ? 0x7dffb0 : accent); }
  } else for (let i = 0; i < 56; i++) {
    const h = 13 + Math.trunc(4 * Math.sin(t * 0.6 + i * 0.16 + room)), half = idiv(h, 2);
    m.rect(x + i, y + 33 - h, 1, h, accent, 0.28); m.rect(x + i, y + 33 - half, 1, half, accent, 0.28);
  }
}

/** Draws the whole office, names included, into a W × H area. */
export function drawOffice(g: CanvasRenderingContext2D, W: number, H: number, now: number) {
  scenery ??= buildScenery();
  const { ground, props, canvas: m } = scenery, t = now / 1000, scale = W / OW;
  m.g.drawImage(ground.canvas, 0, 0);
  for (let room = 1; room <= 3; room++) wallScreen(m, room, t);
  // Furniture and people from back to front.
  const crowd = [...office.walkers.values()].sort((a, b) => a.position.y - b.position.y || (a.person.id < b.person.id ? -1 : 1));
  let next = 0;
  for (const prop of props) {
    while (next < crowd.length && crowd[next].position.y < prop.y) drawWalker(m, crowd[next++], t);
    m.g.drawImage(prop.pic.canvas, prop.x, prop.top);
  }
  while (next < crowd.length) drawWalker(m, crowd[next++], t);
  for (const w of crowd) if (w.person.sharing && seated(w) && w.atDesk) {
    const x = Math.trunc(w.position.x), y = Math.trunc(w.position.y);
    m.ellipse(x, y + 9, 15, 9, 0x7dffb0, (0.35 + 0.2 * Math.sin(t * 4)) * 0.5);
    m.soft(x - 7, y + 5, 14, 8, 0x4be08a); m.rect(x - 1, y + 8, 2, 2, 0xffffff);
  }
  for (const w of crowd) drawIcons(m, w, t);

  g.imageSmoothingEnabled = false;
  g.drawImage(m.canvas, 0, 0, W, H);
  // Nobody in a room: lights off.
  for (let room = 1; room <= 3; room++) if (office.light[room] < 1) {
    g.fillStyle = `rgba(8, 5, 26, ${0.5 * (1 - office.light[room])})`;
    g.fillRect(left(room) * scale, 0, ROOM_W * scale, FLOOR_END * scale);
  }
  const size = Math.max(8, 6.4 * scale);
  g.font = `600 ${size}px "Segoe UI Variable", "Segoe UI", system-ui, sans-serif`;
  g.textAlign = "center";
  g.textBaseline = "middle";
  for (const w of crowd) {
    const mine = w.person.id === office.me, name = mine ? "You" : w.person.name, wide = g.measureText(name).width + 10, tall = size * 1.2 + 2;
    const x = w.position.x * scale, y = (w.position.y + (seated(w) ? (w.atDesk ? 25 : 12) : 7)) * scale;
    g.fillStyle = mine ? "#fff" : "rgba(0,0,0,0.6)";
    g.beginPath(); g.roundRect(x - wide / 2, y - tall / 2, wide, tall, 4); g.fill();
    g.fillStyle = mine ? "#000" : "#fff";
    g.fillText(name, x, y + size * 0.06);
  }
}
