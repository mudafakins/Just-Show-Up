// Christmas fun: hang ornaments on a room's tree (shared, everyone sees them), open one
// small gift a day to wear, and throw snowballs at each other. The same as the Mac app's
// OfficeFestive.swift.

import type { OfficeStore } from "./office";
import { officeSounds as sounds } from "./officeFun";
import { CHRISTMAS, type Facing, type P } from "./officePlan";
import type { Pix } from "./pix";

const int = Math.trunc, INK = 0x2a1a24, RED = 0xe0404a, GOLD = 0xffd84d;

/** What a day's gift can be. Its name travels in my office message while I wear it. */
export const GIFTS = {
  scarf: { title: "a stripy scarf", short: "scarf" }, antlers: { title: "reindeer antlers", short: "antlers" }, elf: { title: "an elf hat", short: "elf hat" },
  crown: { title: "a paper crown", short: "crown" }, muffs: { title: "fluffy earmuffs", short: "earmuffs" }, cookie: { title: "a gingerbread cookie", short: "cookie" },
};
export type Gift = keyof typeof GIFTS;
export const isGift = (s?: string): s is Gift => s !== undefined && Object.hasOwn(GIFTS, s);
/** Worn in place of the Santa hat. */
export const isHat = (g: Gift) => g !== "scarf" && g !== "cookie";
export const COOKIE_SECONDS = 60;
export interface GiftOfDay { day: number; kind: Gift; worn: boolean; since: number }

const KEY = "officeGift";
export function loadGift(): GiftOfDay | undefined {
  const [day, kind, worn] = (localStorage.getItem(KEY) ?? "").split("|");
  return worn !== undefined && isGift(kind) && Number.isFinite(+day) ? { day: +day, kind, worn: worn === "1", since: 0 } : undefined;
}
export const saveGift = (g: GiftOfDay) => localStorage.setItem(KEY, `${g.day}|${g.kind}|${g.worn ? 1 : 0}`);

/** 1 to 5, as shared. */
export const ORNAMENTS = [{ emoji: "🔴", name: "Bauble" }, { emoji: "⭐️", name: "Star" }, { emoji: "🍭", name: "Candy" }, { emoji: "🔔", name: "Bell" }, { emoji: "❄️", name: "Snowflake" }];
/** How many a tree holds; after that the oldest makes room. */
export const ORNAMENT_PLACES = 12;
/** A tree's record: where the next one goes, then what hangs in each place (0 is nothing). */
export const saneTree = (v: number[]) =>
  v.length === ORNAMENT_PLACES + 1 && v.every(Number.isInteger) && v[0] < ORNAMENT_PLACES && v.slice(1).every((o) => o <= ORNAMENTS.length);

// ------------------------------------------------------------------ snowballs

interface Snowball { from: string; to: string; start: number; origin: P; landed?: number }
const airTime = (a: P, b: P) => 0.25 + Math.hypot(b.x - a.x, b.y - a.y) / 340;

export class Snow {
  balls: Snowball[] = [];
  snowedOn = new Map<string, number>();
  private readonly office: OfficeStore;
  constructor(office: OfficeStore) { this.office = office; }

  /** Only between two people in the same place, and not too many at a time. */
  add(from: string, to: string, gap: number) {
    const t = this.office.clock, a = this.office.walkers.get(from), b = this.office.walkers.get(to);
    if (!CHRISTMAS || !a || !b || from === to || a.person.room !== b.person.room || this.balls.length >= 40 || this.balls.some((s) => s.from === from && t - s.start < gap)) return false;
    this.balls.push({ from, to, start: t, origin: this.office.staged(a, t).position });
    return true;
  }

  step(t: number) {
    const me = this.office.me;
    for (const s of this.balls) {
      if (s.landed !== undefined) continue;
      const to = this.office.walkers.get(s.to);
      if (!to) { s.landed = 0; continue; }
      if (t - s.start < airTime(s.origin, this.office.staged(to, t).position)) continue;
      s.landed = t;
      this.snowedOn.set(s.to, t);
      if (s.to === me || s.from === me) sounds.puff();
      const name = this.office.walkers.get(s.from)?.person.name;
      if (s.to === me && name) this.office.say(`${name} got you with a snowball!`, 3);
    }
    this.balls = this.balls.filter((s) => (s.landed === undefined ? t - s.start <= 5 : t - s.landed <= 0.7));
    for (const [id, at] of this.snowedOn) if (t - at >= 6) this.snowedOn.delete(id);
  }

  draw(m: Pix, t: number) {
    for (const s of this.balls) {
      const w = this.office.walkers.get(s.to), to = w && this.office.staged(w, t);
      if (!to) continue;
      const end = { x: to.position.x, y: to.position.y - (to.sits && !to.path.length && !to.walking ? 14 : 18) };
      if (s.landed !== undefined) { drawPuff(m, int(end.x), int(end.y), t - s.landed); continue; }
      const q = Math.min(1, (t - s.start) / airTime(s.origin, to.position)), from = { x: s.origin.x, y: s.origin.y - 20 };
      const arc = 8 + Math.hypot(end.x - from.x, end.y - from.y) * 0.16;
      drawSnowball(m, int(from.x + (end.x - from.x) * q), int(from.y + (end.y - from.y) * q - 4 * arc * q * (1 - q)));
    }
  }
}

// ------------------------------------------------------------------ pictures

// Where ornaments hang on the 24 × 40 tree, from the top down.
// And on the rooms' 38 × 62 one.
const BIG_PLACES = [[18, 14], [14, 21], [21, 23], [11, 29], [25, 31], [16, 31], [8, 38], [21, 37], [28, 38], [11, 46], [18, 46], [25, 45]];
const PLACES = [[11, 10], [8, 15], [13, 14], [10, 19], [16, 19], [6, 20], [8, 25], [14, 24], [18, 27], [4, 28], [11, 28], [15, 28]];

export function drawOrnaments(m: Pix, x: number, top: number, all: number[], big = false) {
  (big ? BIG_PLACES : PLACES).forEach((p, i) => {
    const px = x + p[0], py = top + p[1];
    switch (all[i]) {
      case 1: m.rect(px - 1, py, 4, 3, RED); m.rect(px, py - 1, 2, 5, RED); m.rect(px, py, 1, 1, 0xffffff); break;
      case 2: m.rect(px - 1, py, 5, 2, GOLD); m.rect(px + 1, py - 1, 1, 5, GOLD); m.rect(px + 1, py, 1, 1, 0xffffff); break;
      case 3: m.rect(px, py - 1, 3, 1, 0xffffff); m.rect(px, py, 1, 1, RED); m.rect(px + 2, py, 1, 4, 0xffffff); m.rect(px + 2, py + 1, 1, 1, RED); m.rect(px + 2, py + 3, 1, 1, RED); break;
      case 4: m.rect(px, py - 1, 2, 1, GOLD); m.rect(px - 1, py, 4, 2, GOLD); m.rect(px - 2, py + 2, 6, 1, 0xe0a030); m.rect(px, py + 3, 2, 1, INK); break;
      case 5: m.rect(px - 1, py + 1, 5, 1, 0xe8f6ff); m.rect(px + 1, py - 1, 1, 5, 0xe8f6ff); m.rect(px, py, 1, 1, 0x9fd8ff); m.rect(px + 2, py, 1, 1, 0x9fd8ff); m.rect(px, py + 2, 1, 1, 0x9fd8ff); m.rect(px + 2, py + 2, 1, 1, 0x9fd8ff);
    }
  });
}

/** Someone's gift, over their 22 × 31 picture with its top left at (x, y). */
export function drawWear(m: Pix, x: number, y: number, gift: Gift, facing: Facing) {
  switch (gift) {
    case "scarf": {
      m.rect(x + 4, y + 15, 14, 5, INK); m.rect(x + 5, y + 16, 12, 3, RED);
      for (let i = 0; i < 3; i++) m.rect(x + 7 + i * 4, y + 16, 2, 3, 0xffffff);
      if (facing === "up") return;
      const tail = x + (facing === "left" ? 6 : 12);
      m.rect(tail - 1, y + 19, 5, 6, INK); m.rect(tail, y + 19, 3, 5, RED); m.rect(tail, y + 21, 3, 1, 0xffffff); m.rect(tail, y + 23, 3, 1, 0xffffff);
      return;
    }
    case "antlers":
      for (const [a, s] of [[x + 6, -1], [x + 15, 1]]) {
        m.rect(a - 1, y - 6, 3, 10, INK); m.rect(a + s * 2 - 1, y - 7, 3, 6, INK); m.rect(a + s * 3 - 1, y - 2, 3, 3, INK);
        m.rect(a, y - 5, 1, 9, 0xb98050); m.rect(a + s, y - 2, 1, 1, 0xb98050); m.rect(a + s * 2, y - 6, 1, 4, 0xb98050); m.rect(a + s * 2, y - 1, 2, 1, 0xb98050);
      }
      m.rect(x + 4, y + 4, 14, 2, RED);
      return;
    case "elf": {
      const c = 0x3fae6a;
      m.rect(x + 3, y + 3, 16, 4, INK); m.rect(x + 5, y, 12, 4, INK); m.rect(x + 7, y - 4, 8, 5, INK); m.rect(x + 9, y - 7, 4, 4, INK);
      m.rect(x + 6, y + 1, 10, 3, c); m.rect(x + 8, y - 3, 6, 4, c); m.rect(x + 10, y - 5, 2, 3, c); m.rect(x + 8, y - 2, 2, 5, 0x7fd89a);
      m.rect(x + 4, y + 4, 14, 2, RED); m.rect(x + 10, y - 8, 3, 3, GOLD);
      return;
    }
    case "crown":
      m.rect(x + 3, y + 1, 16, 6, INK);
      for (let i = 0; i < 4; i++) m.rect(x + 3 + i * 4, y - 3, 4, 5, INK);
      m.rect(x + 4, y + 2, 14, 4, 0xc05bd8); for (let i = 0; i < 4; i++) m.rect(x + 4 + i * 4, y - 2, 2, 4, 0xc05bd8);
      m.rect(x + 4, y + 5, 14, 1, GOLD); m.rect(x + 7, y + 3, 1, 1, GOLD); m.rect(x + 11, y + 3, 1, 1, GOLD); m.rect(x + 15, y + 3, 1, 1, GOLD);
      return;
    case "muffs":
      m.rect(x + 4, y, 14, 3, INK); m.rect(x + 5, y + 1, 12, 1, 0xff9cc4); m.rect(x + 3, y + 2, 2, 7, INK); m.rect(x + 17, y + 2, 2, 7, INK);
      for (const cx of [x + 4, x + 17]) { m.ellipse(cx, y + 11, 3, 4, INK); m.ellipse(cx, y + 11, 2, 3, 0xff5c9a); m.rect(cx - 1, y + 9, 1, 2, 0xffffff); }
  }
}

/** A gingerbread man, his middle at (x, y). */
export function drawCookie(m: Pix, x: number, y: number) {
  for (const [g, c] of [[1, INK], [0, 0xc07a3c]]) { m.rect(x - 1 - g, y - 4 - g, 3 + 2 * g, 3 + 2 * g, c); m.rect(x - 3 - g, y - 1 - g, 7 + 2 * g, 2 + 2 * g, c); m.rect(x - 1 - g, y - g, 3 + 2 * g, 3 + 2 * g, c); m.rect(x - 2 - g, y + 2 - g, 2 + 2 * g, 2 + 2 * g, c); m.rect(x + 1 - g, y + 2 - g, 2 + 2 * g, 2 + 2 * g, c); }
  m.rect(x - 1, y - 3, 1, 1, 0xffffff); m.rect(x + 1, y - 3, 1, 1, 0xffffff); m.rect(x, y, 1, 1, RED); m.rect(x, y + 2, 1, 1, 0xffffff);
}

function drawSnowball(m: Pix, x: number, y: number) {
  m.ellipse(x, y, 4, 4, 0x5a7aa8); m.ellipse(x, y, 3, 3, 0xffffff); m.rect(x, y + 2, 2, 1, 0xc9dcf2);
}
function drawPuff(m: Pix, x: number, y: number, age: number) {
  if (age < 0 || age >= 0.7) return;
  const fade = 1 - age / 0.7;
  for (let i = 0; i < 12; i++) {
    const a = i * 0.5236 + 0.2, far = 4 + age * (26 + ((i * 7) % 5) * 5), size = i % 3 === 0 ? 3 : 2;
    const px = x + int(Math.cos(a) * far), py = y + int(Math.sin(a) * far * 0.8 + age * age * 30);
    m.rect(px - 1, py - 1, size + 2, size + 2, 0x7f9cc4, fade * 0.7); m.rect(px, py, size, size, 0xffffff, fade);
  }
}

/** Snow left on someone's shoulders and hair, melting. */
export function drawSnowed(m: Pix, x: number, y: number, age: number) {
  const fade = Math.min(1, (6 - age) / 2);
  m.rect(x + 5, y + 15, 4, 2, 0xffffff, fade); m.rect(x + 13, y + 16, 4, 2, 0xffffff, fade); m.rect(x + 4, y + 8, 3, 2, 0xffffff, fade); m.rect(x + 14, y + 6, 4, 2, 0xffffff, fade); m.rect(x + 9, y + 18, 3, 2, 0xffffff, fade);
}
