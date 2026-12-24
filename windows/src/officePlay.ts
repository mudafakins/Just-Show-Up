// More of the virtual office: lamps, party lights and fans, the basketball hoop, the
// music player and the arcade machine. Only the pictures; the same as the Mac app's
// OfficePlay.swift.

import { drawNotes } from "./officeFun";
import { idiv } from "./officePlan";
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

// Hoop: 28 × 29, on the wall under the room's sign. The score is written on it live.
export const hoop = () => made(28, 29, (m) => {
  const trim = 0xe8505b;
  m.soft(1, 1, 26, 18, trim); m.rect(3, 3, 22, 14, 0xfff0d0); m.rect(3, 3, 22, 7, 0x22284a);
  m.rect(10, 12, 8, 1, trim); m.rect(10, 12, 1, 5, trim); m.rect(17, 12, 1, 5, trim);
  m.rect(8, 19, 12, 2, 0xff7a2f);
  for (let y = 0; y < 6; y++) for (let x = idiv(y, 3) + (y % 2); x < 11 - idiv(y, 3); x += 2) m.rect(9 + x, 21 + y, 1, 1, 0xffffff);
});
export function drawScore(m: Pix, x: number, top: number, points: number) {
  const s = `${Math.min(9999, points)}`;
  m.text(s, x + 14 - idiv(s.length * 4 - 1, 2), top + 4, 0xffd84d);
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

/** 40 × 40. */
export const arcade = () => made(40, 40, (m) => {
  m.rect(1, 1, 38, 38, 0x5b35b5); m.rect(1, 1, 2, 38, 0x8f6be0); m.rect(1, 1, 38, 7, 0xffc53d); m.rect(2, 2, 36, 5, 0x1c1a3a);
  m.rect(2, 8, 36, 21, 0x1c1a3a); m.rect(1, 29, 38, 5, 0xf2543d); m.rect(1, 29, 38, 1, 0xff9a80);
  m.rect(8, 27, 2, 4, 0xe8eefc); m.rect(7, 26, 4, 3, 0x2f55d4); m.rect(25, 31, 3, 2, 0x7fe0c0); m.rect(30, 31, 3, 2, 0xffc53d);
  m.rect(15, 35, 10, 3, 0x3a2080); m.rect(19, 36, 2, 1, 0xffc53d);
});
/** The machine's little picture, running while someone plays, and the best score on top. */
export function machine(m: Pix, x: number, top: number, busy: boolean, best: number | undefined, t: number) {
  const at = busy ? int(t * 14) % 48 : 0, sx = x + 3, sy = top + 9;
  m.rect(sx, sy, 34, 19, 0x2a2f6a); m.rect(sx, sy, 34, 8, 0x1c2250); m.ellipse(sx + 27, sy + 4, 2, 2, 0xfff2c8);
  for (let i = 0; i < 4; i++) {
    const k = ((i * 12 + 48 - at) % 48) - 9;
    for (let q = 0; q < 9; q++) if (k + q >= 0 && k + q < 34) m.rect(sx + k + q, sy + 14 - (i % 2), 1, 5 + (i % 2), [0x7fe0c0, 0xff8fae][i % 2]);
  }
  m.rect(sx + 9, sy + 9 - (busy ? int(4 * abs(sin(t * 4))) : 0), 3, 4, 0xffc53d);
  if (best === undefined) for (let i = 0; i < 6; i++) m.rect(x + 6 + i * 5, top + 4, 2, 2, int(t * 2) % 6 === i ? 0xff5c8a : 0x4a5490);
  else { const s = `${Math.min(9999, best)}`; m.text(s, x + 20 - idiv(s.length * 4 - 1, 2), top + 2, 0xffd84d); }
}
