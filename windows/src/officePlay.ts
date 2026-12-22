// More of the virtual office: lamps, party lights and fans, the basketball hoop, the music
// players, the arcade machine and the dog. Only the pictures and the dog's habits; the same
// as the Mac app's OfficePlay.swift.

import { drawNotes } from "./officeFun";
import { idiv, left, type P } from "./officePlan";
import { made, Pix } from "./pix";

const INK = 0x1a1830, int = Math.trunc, { sin, cos, abs } = Math;

// Lamp: 14 × 42, standing at y 76. The shade's light is drawn live.
export const lamp = () => made(14, 42, (m) => {
  m.rect(6, 1, 2, 38, 0x8a5a34); m.rect(3, 38, 8, 3, 0x6e4228); m.soft(2, 3, 10, 11, 0xc7a878); m.rect(2, 6, 10, 1, 0x9a7648); m.rect(2, 10, 10, 1, 0x9a7648);
});
export function lampLight(m: Pix, x: number, top: number) {
  for (let dy = -12; dy <= 12; dy++) { // a glow, stopping at the wall
    const half = int(13 * Math.sqrt(1 - (dy * dy) / 144)), from = Math.max(x, x + 7 - half);
    m.rect(from, top + 8 + dy, x + 7 + half - from, 1, 0xffe08a, 0.22);
  }
  m.soft(x + 2, top + 3, 10, 11, 0xffcf6b); m.rect(x + 2, top + 6, 10, 1, 0xe0a040); m.rect(x + 2, top + 10, 10, 1, 0xe0a040); m.rect(x + 5, top + 4, 4, 8, 0xfff3c0);
}

// Fan: 18 × 42, standing at y 76, blades live.
export const fan = () => made(18, 42, (m) => {
  m.ellipse(9, 9, 8, 7, 0xdfe5f2); m.ellipse(9, 9, 6, 5, 0x8c99b8); m.rect(8, 17, 2, 21, 0xb8bed4); m.rect(4, 38, 10, 3, 0x7f88a8);
});
export function blades(m: Pix, x: number, top: number, on: boolean, t: number) {
  const cx = x + 8, cy = top + 9;
  for (let k = 0; k < 3; k++) {
    const a = (on ? t * 13 : 0.5) + k * 2.094;
    for (let r = 1; r < 5; r++) m.rect(cx + Math.round(cos(a) * r), cy + Math.round(sin(a) * r), 2, 1, 0xf4fbff);
  }
  m.rect(cx, cy, 2, 1, 0xe8505b);
  if (on) for (let i = 0; i < 3; i++) { // a breeze
    const q = (t * 1.1 + i * 0.33) % 1;
    m.rect(cx - 10 - int(q * 26), cy + 4 + i * 6, 7, 1, 0xffffff, 0.4 * (1 - q));
  }
}

/** The mirror ball by the sign: tucked up small, or let down on its string. */
export function mirrorBall(m: Pix, x: number, on: boolean, lit: boolean, t: number) {
  const y = on ? 29 : 9, r = on ? 5 : 3;
  m.rect(x, 0, 1, y - r, 0xc4cbe0);
  m.ellipse(x, y, r + 1, r + 1, lit ? 0xffffff : INK); m.ellipse(x, y, r, r, 0xaab4d4);
  for (let dy = -r + 1; dy < r; dy += 2) for (let dx = -r + 1; dx < r - 1; dx += 2) {
    if (dx * dx + dy * dy >= r * r) continue;
    const k = (dx + dy * 3 + (on ? int(t * 5) % 5 : 0) + 40) % 5;
    m.rect(x + dx, y + dy, 1, 1, on ? [0xffffff, 0xff8fd0, 0x7fe0ff, 0xffe066, 0x8d97ba][k] : [0xffffff, 0x8d97ba, 0xd8def0, 0x8d97ba, 0xd8def0][k]);
  }
}

// Hoop: 34 × 66, standing at y 297.
export const hoop = () => made(34, 66, (m) => {
  const trim = 0xe8505b;
  m.rect(15, 26, 4, 36, 0x9a6238); m.rect(9, 61, 16, 4, 0x6e4228); m.rect(9, 61, 16, 1, 0x9a6238);
  m.soft(3, 9, 28, 18, trim); m.rect(5, 11, 24, 14, 0xfff0d0); m.rect(12, 15, 10, 1, trim); m.rect(12, 15, 1, 8, trim); m.rect(21, 15, 1, 8, trim);
  m.soft(8, 1, 18, 9, 0x22284a);
  m.rect(10, 27, 14, 2, 0xff7a2f);
  for (let y = 0; y < 7; y++) for (let x = idiv(y, 3) + (y % 2); x < 13 - idiv(y, 3); x += 2) m.rect(11 + x, 29 + y, 1, 1, 0xffffff);
});
export function drawScore(m: Pix, x: number, top: number, points: number) {
  const s = `${Math.min(9999, points)}`;
  m.text(s, x + 17 - idiv(s.length * 4 - 1, 2), top + 3, 0xffd84d);
}

// Music player: a radio on a barrel, 26 × 36; its lights are drawn live.
export const boombox = () => made(26, 36, (m) => {
  m.soft(5, 20, 16, 15, 0x9a6238); m.rect(5, 23, 16, 2, 0x5f3722); m.rect(5, 30, 16, 2, 0x5f3722);
  m.rect(6, 3, 14, 2, 0xc4d2dc); m.soft(2, 6, 22, 14, 0x3fa0c8); m.rect(3, 6, 20, 2, 0x8cd3ea); m.rect(10, 9, 6, 4, 0x22284a);
  m.ellipse(6, 14, 3, 4, 0x22284a); m.ellipse(20, 14, 3, 4, 0x22284a); m.rect(9, 15, 8, 2, 0xfff4e0);
});
export function playing(m: Pix, x: number, top: number, on: boolean, t: number) {
  if (!on) return;
  const c = [0xff5c8a, 0xffd84d, 0x4be08a, 0x5fb8ea, 0xc58bff], beat = int(t * 3);
  for (let i = 0; i < 3; i++) { const h = 1 + int(1.6 * (1 + sin(t * 9 + i * 2))); m.rect(x + 10 + i * 2, top + 13 - h, 1, h, c[(i + beat) % 5]); }
  for (const s of [6, 20]) m.ellipse(x + s, top + 14, 1 + (beat % 2), 1 + (beat % 2), 0xffd84d);
  drawNotes(m, x + 13, top - 4, t);
}

export const arcade = () => made(24, 39, (m) => {
  m.rect(2, 2, 20, 35, 0x9a6238); m.rect(2, 2, 20, 8, 0xf2c14e); m.rect(3, 3, 18, 6, 0x22284a);
  m.rect(4, 11, 16, 11, 0x15182f); m.rect(2, 23, 20, 4, 0x3fa0c8); m.rect(5, 22, 2, 3, 0xe8505b); m.rect(13, 24, 2, 1, 0x7fe0c0); m.rect(16, 24, 2, 1, 0xf2c14e); m.rect(8, 30, 8, 4, 0x5f3722);
});
/** The machine's little picture, running while someone plays, and the best score on top. */
export function machine(m: Pix, x: number, top: number, busy: boolean, best: number | undefined, t: number) {
  const at = busy ? int(t * 14) % 27 : 0;
  m.rect(x + 4, top + 11, 16, 11, 0x1c2250);
  for (let i = 0; i < 3; i++) {
    const k = ((i * 9 + 27 - at) % 27) - 5;
    for (let q = 0; q < 6; q++) if (k + q >= 0 && k + q < 16) m.rect(x + 4 + k + q, top + 19 - (i % 2), 1, 3 + (i % 2), 0x7fe0c0);
  }
  m.rect(x + 8, top + 15 - (busy ? int(3 * abs(sin(t * 4))) : 0), 2, 3, 0xff8fab);
  if (best === undefined) for (let i = 0; i < 4; i++) m.rect(x + 5 + i * 4, top + 5, 2, 2, int(t * 2) % 4 === i ? 0xff5c8a : 0x4a5490);
  else { const s = `${Math.min(9999, best)}`; m.text(s, x + 12 - idiv(s.length * 4 - 1, 2), top + 3, 0xffd84d); }
}

// ------------------------------------------------------------------ the dog

export const SLOT_SECONDS = 24;
/** Where it likes to go. */
export const HAUNTS: P[] = [
  ...[1, 2, 3].flatMap((r) => [{ x: left(r) + 90, y: 226 }, { x: left(r) + 90, y: 140 }, { x: left(r) + 30, y: 150 }]),
  { x: 280, y: 296 }, { x: 60, y: 336 }, { x: 236, y: 306 }, { x: 330, y: 316 }, { x: 390, y: 346 }, { x: 460, y: 312 },
];
/** The same for everyone, so all see it go to the same places. */
function roll(slot: number) {
  let h = Math.imul(slot >>> 0, 2_654_435_761) >>> 0;
  h = (h ^ (h >>> 15)) >>> 0; h = Math.imul(h, 2_246_822_519) >>> 0; h = (h ^ (h >>> 13)) >>> 0;
  return h;
}
export const haunt = (slot: number) => HAUNTS[roll(slot) % HAUNTS.length];
export const naps = (slot: number) => idiv(roll(slot), 64) % 5 < 2;

export interface PetPose { kind: "walk" | "eat" | "sit" | "sleep"; f: number }
const pets = new Map<string, Pix>();
/** 22 × 18; feet on the bottom line but one. */
export function petSprite({ kind, f }: PetPose, facesLeft: boolean): Pix {
  const key = `${kind}${f}${facesLeft}`, hit = pets.get(key);
  if (hit) return hit;
  const coat = 0xfff4e4, mark = 0xa8683c, light = 0xffffff, dark = 0x2a1a24;
  const right = made(22, 18, (m) => {
    /** The head, its top left at (x, y). */
    const head = (x: number, y: number, front: boolean, shut: boolean) => {
      m.soft(x, y, 9, 8, coat); m.rect(x + (front ? 5 : 2), y, 4, 4, mark);
      if (front) { m.rect(x - 1, y + 1, 2, 5, mark); m.rect(x + 8, y + 1, 2, 5, mark); } else { m.rect(x, y + 1, 3, 6, mark); m.rect(x + 8, y + 4, 3, 3, light); }
      for (const e of front ? [x + 2, x + 6] : [x + 6]) m.rect(e, shut ? y + 5 : y + 3, 1, shut ? 1 : 2, dark);
      if (front) { m.rect(x + 3, y + 5, 3, 2, light); m.rect(x + 4, y + 5, 1, 1, dark); } else m.rect(x + 10, y + 4, 1, 1, dark);
    };
    if (kind === "walk" || kind === "eat") {
      const eating = kind === "eat", step = eating ? 0 : f;
      m.soft(4, 9, 11, 5, coat); m.rect(6, 9, 2, 2, mark); m.rect(10, 9, 2, 3, mark); m.rect(6, 13, 7, 1, light);
      for (const [x, d] of [[4, step], [7, 1 - step], [10, step], [13, 1 - step]]) m.rect(x + (eating ? 0 : d), 14, 2, 2 - (eating ? 0 : d), coat);
      m.rect(2 + (f % 2), 6, 2, 4, mark);
      head(10, eating ? 7 + f : 3, false, eating);
    } else if (kind === "sit") {
      m.soft(6, 9, 9, 7, coat); m.rect(8, 11, 5, 4, light); m.rect(7, 15, 2, 1, light); m.rect(12, 15, 2, 1, light);
      m.rect(15, 14 - f, 3, 2, mark); m.rect(17, 12 - f, 1, 2, mark);
      head(6, 2, true, false);
    } else {
      m.ellipse(10, 12, 8, 4, coat); m.rect(5, 9, 2, 3, mark); m.rect(9, 8, 2, 3, mark); m.rect(3, 14, 10, 2, mark);
      head(11, 8, false, true);
    }
  });
  const out = facesLeft ? right.flipped() : right;
  pets.set(key, out);
  return out;
}
export function drawBowl(m: Pix, x: number, y: number) {
  m.soft(x - 5, y - 4, 11, 5, INK); m.rect(x - 4, y - 3, 9, 3, 0x4d8dff); m.rect(x - 3, y - 4, 7, 1, 0xb4683c);
}
