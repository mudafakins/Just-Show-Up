// Christmas on the island: snow, coloured lights, trees, wreaths, stockings, a snowman and
// Santa hats, the same as the Mac app's OfficeChristmas.swift. Only pictures: turn off
// CHRISTMAS in officePlan.ts and it's all put away.

import { CHRISTMAS, type Facing, FLOOR_END, idiv, IH, ILEFT, ITOP, IW } from "./officePlan";
import { made as outlined, mix, Pix } from "./pix";

const INK = 0x2a1a24, RED = 0xe0404a, RED_DARK = 0xb02c3c, GREEN = 0x2f8f56, GREEN_DARK = 0x226b45, GREEN_LIGHT = 0x58b878, GOLD = 0xffd84d;
export const BULBS = [0xff4d5e, 0xffd84d, 0x4be08a, 0x5fb8ff];
const int = Math.trunc;
/** Halves go away from zero, as on the Mac. */
const round = (x: number) => Math.sign(x) * Math.round(Math.abs(x));
const made = (w: number, h: number, draw: (m: Pix) => void) => outlined(w, h, draw, INK);

/** Snow lying on the roof; coordinates are the whole picture's. */
export function roofSnow(m: Pix) {
  for (let x = 106; x < 518; x++) { m.rect(x, 10, 1, 3 + int(1.6 + 1.6 * Math.sin(x * 0.23) + Math.sin(x * 0.09)), 0xffffff) }
  for (let x = 22; x < 602; x++) {
    const deep = 2 + int(1.6 + 1.6 * Math.sin(x * 0.19) + 1.2 * Math.sin(x * 0.07));
    m.rect(x, 45 - deep, 1, deep, 0xffffff); m.rect(x, 44, 1, 1, 0xd6e4f6);
  }
}

/** Snow on the attic's little roof, and a wreath round its window. */
export function attic(m: Pix) {
  for (let y = 0; y < 4; y++) { m.rect(304 - y * 2, 3 + y, 16 + y * 4, 1, 0xffffff) }
  for (let x = 300; x < 324; x += 5) { m.rect(x, 7, 3, 1 + x % 3, 0xffffff) }
  wreath(m, 312, 28, 9, 24);
}

export function wreath(m: Pix, x: number, y: number, r: number, dots: number) {
  for (let i = 0; i < dots; i++) {
    const a = i / dots * 2 * Math.PI, px = x + round(Math.cos(a) * r), py = y + round(Math.sin(a) * r);
    m.rect(px - 1, py - 1, 3, 3, i % 2 === 0 ? GREEN : GREEN_DARK);
  }
  for (let i = 0; i < idiv(dots, 4); i++) {
    const a = (i * 4 + 1) / dots * 2 * Math.PI;
    m.rect(x + round(Math.cos(a) * r), y + round(Math.sin(a) * r), 1, 1, i % 2 === 0 ? 0xff6b6b : GOLD);
  }
  const low = y + int(r);
  m.rect(x - 3, low - 1, 3, 3, RED); m.rect(x + 1, low - 1, 3, 3, RED); m.rect(x, low, 1, 2, RED_DARK);
}

/** Three stockings hanging side by side. */
export function stockings(m: Pix, x: number, y: number) {
  for (const [i, c] of [RED, GREEN, RED].entries()) {
    const at = x + i * 11;
    m.rect(at - 1, y, 6, 9, INK); m.rect(at + 5, y + 4, 3, 5, INK); m.rect(at, y, 4, 3, 0xffffff); m.rect(at, y + 3, 4, 5, c); m.rect(at + 4, y + 5, 3, 3, c);
  }
}

/** Full greenery in swags along the top of a wall, a red bow wherever it's pinned up. */
export function garland(m: Pix, x: number, wide: number) {
  for (let i = 0; i < wide; i++) {
    const sag = int(4 * Math.abs(Math.sin(i / wide * Math.PI * 6)));
    m.rect(x + i, 3 + sag + (i % 2), 1, 5, i % 3 === 0 ? GREEN_LIGHT : i % 3 === 1 ? GREEN : GREEN_DARK);
    if (i % 11 === 5) { m.rect(x + i - 1, 6 + sag, 2, 2, i % 2 === 0 ? RED : GOLD) }
  }
  for (let k = 1; k < 6; k++) {
    const at = x + idiv(wide * k, 6);
    m.rect(at - 4, 3, 4, 4, RED); m.rect(at + 1, 3, 4, 4, RED); m.rect(at - 1, 4, 3, 3, RED_DARK); m.rect(at - 3, 7, 2, 4, RED); m.rect(at + 2, 7, 2, 4, RED);
  }
}

// ------------------------------------------------------------------ things standing about

/** A little tree with gifts, 24 × 40. */
export const treePicture = () => made(24, 40, (m) => {
  m.rect(10, 30, 4, 7, 0x7a4a2a);
  for (const [top, tall, wide] of [[5, 9, 5], [11, 10, 8], [18, 13, 10]]) {
    for (let y = 0; y < tall; y++) {
      const half = 1 + idiv(y * wide, tall);
      m.rect(12 - half, top + y, half * 2, 1, y === tall - 1 ? GREEN_DARK : GREEN);
      m.rect(12 - half, top + y, Math.max(1, idiv(half, 2)), 1, y === tall - 1 ? GREEN : GREEN_LIGHT);
    }
  }
  m.rect(11, 1, 2, 5, GOLD); m.rect(9, 2, 6, 2, GOLD); m.rect(11, 2, 1, 2, 0xffffff);
  m.rect(1, 30, 8, 8, RED); m.rect(4, 30, 2, 8, 0xffffff); m.rect(1, 33, 8, 1, 0xffffff);
  m.rect(14, 32, 9, 6, 0x4b8fe0); m.rect(18, 32, 2, 6, GOLD); m.rect(17, 31, 4, 1, GOLD);
});

/** Its lights, drawn live. */
export function treeLights(m: Pix, x: number, top: number, t: number) {
  for (const [i, p] of [[12, 9], [9, 14], [14, 17], [7, 19], [11, 21], [16, 23], [6, 27], [12, 27], [18, 28]].entries()) {
    const lit = (int(t * 1.5) + i) % 3 !== 0, c = BULBS[i % 4];
    m.rect(x + p[0], top + p[1], 2, 2, lit ? c : mix(c, 0x20303a, 0.5));
  }
}

/** 28 × 36. */
export const snowman = () => made(28, 36, (m) => {
  const snow = 0xeaf2fd, light = 0xffffff, shade = 0xb9cfe8;
  m.ellipse(14, 28, 9, 6, shade); m.ellipse(13, 27, 8, 5, snow); m.ellipse(14, 19, 6, 5, shade); m.ellipse(13, 18, 5, 4, snow); m.rect(9, 16, 2, 3, light); m.rect(7, 25, 3, 2, light);
  m.rect(2, 15, 6, 1, 0x7a4a2a); m.rect(2, 13, 1, 2, 0x7a4a2a); m.rect(20, 15, 6, 1, 0x7a4a2a); m.rect(25, 12, 1, 3, 0x7a4a2a);
  m.ellipse(14, 10, 5, 5, snow); m.rect(12, 9, 1, 2, INK); m.rect(16, 9, 1, 2, INK); m.rect(14, 11, 4, 1, 0xff8a3d);
  m.rect(9, 14, 11, 2, RED); m.rect(17, 15, 2, 6, RED_DARK);
  m.rect(14, 19, 1, 1, INK); m.rect(14, 22, 1, 1, INK); m.rect(14, 27, 1, 1, INK);
  m.rect(8, 5, 12, 2, 0xffffff); m.rect(10, 2, 8, 3, RED); m.rect(12, 1, 7, 1, RED); m.rect(19, 2, 2, 2, 0xffffff);
});

/** The same picture with snow lying on whatever faces up. */
export function capped(p: Pix, deep: number): Pix {
  if (!CHRISTMAS) return p;
  const m = new Pix(p.w, p.h);
  m.blit(p, 0, 0);
  const data = p.g.getImageData(0, 0, p.w, p.h).data;
  for (let x = 0; x < p.w; x++) {
    let top = 0;
    while (top < p.h && !data[(top * p.w + x) * 4 + 3]) top++;
    if (top < p.h) m.rect(x, top + 1, 1, deep + (idiv(x * 7, 3) % 2), 0xffffff);
  }
  return m;
}

// ------------------------------------------------------------------ hats

/** 18 × 12: the brim's middle is at x = 9, its lower edge at y = 10. The tip hangs to the right. */
const makeHat = () => made(18, 12, (m) => {
  m.rect(3, 5, 12, 3, RED); m.rect(4, 3, 10, 2, RED); m.rect(6, 1, 7, 2, RED); m.rect(12, 2, 3, 3, RED); m.rect(4, 5, 3, 1, 0xff7078); m.rect(13, 4, 2, 2, RED_DARK);
  m.rect(2, 7, 14, 3, 0xffffff); m.rect(2, 9, 14, 1, 0xdfe5f2);
  m.rect(14, 4, 3, 3, 0xffffff);
});
const makeSmallHat = () => made(12, 8, (m) => { m.rect(3, 2, 6, 3, RED); m.rect(5, 1, 4, 1, RED); m.rect(1, 5, 9, 2, 0xffffff); m.rect(9, 2, 2, 2, 0xffffff); });
let kept: { hat: Pix; hatLeft: Pix; small: Pix; smallLeft: Pix; lying: Pix } | undefined;
function hats() {
  if (kept) return kept;
  const hat = makeHat(), small = makeSmallHat(), lying = new Pix(hat.h, hat.w);
  // Turned a quarter to the left.
  lying.g.setTransform(0, -1, 1, 0, 0, hat.w);
  lying.g.drawImage(hat.canvas, 0, 0);
  lying.origin(0, 0);
  return (kept = { hat, hatLeft: hat.flipped(), small, smallLeft: small.flipped(), lying });
}

/** On someone whose picture has its top left at (x, y). The tip trails behind. */
export function drawHat(m: Pix, x: number, y: number, facing: Facing) {
  if (CHRISTMAS) m.blit(facing === "right" ? hats().hatLeft : hats().hat, x + 2, y - 5);
}
export function lyingHat(m: Pix, x: number, y: number) {
  if (CHRISTMAS) m.blit(hats().lying, x - 5, y + 2);
}
/** On a pet whose head starts at `head` in its 22-wide picture at (x, y). */
export function petHat(m: Pix, x: number, y: number, head: number[], left: boolean) {
  if (!CHRISTMAS) return;
  if (left) m.blit(hats().small, x + 22 - head[0] - 11, y + head[1] - 5);
  else m.blit(hats().smallLeft, x + head[0] - 1, y + head[1] - 5);
}

// ------------------------------------------------------------------ lights and snow

/** Every bulb on the eaves and the palms, on the whole picture. */
export const BULB_SPOTS: [number, number][] = (() => {
  const all: [number, number][] = [];
  for (let i = 0; 20 + i * 11 < 604; i++) all.push([20 + i * 11, 49 + [0, 1, 2, 1][i % 4]]);
  for (const right of [false, true]) for (let i = 0; 30 + i * 11 < 182; i++) {
    const y = 30 + i * 11, trunk = 16 + int(9 * Math.sin((y / 190) * 1.7)) + (i % 3) * 3;
    all.push([right ? 566 + 56 - trunk : trunk - 2, (right ? 120 : 106) + 34 + y]);
  }
  return all;
})();
export const bulbLit = (i: number, t: number) => (int(t * 1.4) + i) % 4 !== 0;

export function bulbLights(m: Pix, t: number) {
  BULB_SPOTS.forEach(([x, y], i) => {
    const c = BULBS[i % 4];
    m.rect(x, y - 1, 2, 1, 0x26483a);
    m.rect(x, y, 2, 3, bulbLit(i, t) ? c : mix(c, 0x20303a, 0.55));
  });
}

/** A light snowfall, outdoors only. */
export function snowfall(m: Pix, t: number) {
  for (let i = 0; i < 110; i++) {
    const y = int((i * 47 + t * (13 + (i % 5) * 3)) % IH), x = int((i * 83 + 9 * Math.sin(t * 0.7 + i)) % IW);
    if (y > 46 && y < ITOP + FLOOR_END && x > ILEFT - 4 && x < IW - ILEFT + 4) continue;
    m.rect(x, y, 1 + (i % 2), 1 + (i % 2), 0xffffff, 0.9);
  }
}
