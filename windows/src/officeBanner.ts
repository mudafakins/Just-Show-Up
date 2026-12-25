// The little picture on the panel's Virtual Office button, the same as the Mac app's
// OfficeBanner.swift: the cabin from outside on a snowy evening, or the same house by the
// sea when Christmas is put away. The left side is kept quiet for the name and the faces.

import { BULBS } from "./officeChristmas";
import { CHRISTMAS } from "./officePlan";
import { mix, Pix } from "./pix";

export const BANNER_W = 150, BANNER_H = 44;
const W = BANNER_W, H = BANNER_H, INK = 0x2a1a24, DOOR = 111;
const int = Math.trunc, sin = Math.sin;

function pine(m: Pix, x: number, foot: number, tall: number) {
  m.rect(x - 1, foot - 2, 2, 3, 0x5a3826);
  for (let y = 0; y < tall - 2; y++) {
    const half = 1 + (y % 5) + int(y / 4), at = foot - tall + y;
    m.rect(x - half, at, half * 2, 1, y % 5 === 4 ? 0x1f4b35 : 0x2f6b47);
    if (y % 5 < 2) m.rect(x - half, at, half + (y % 5 === 0 ? half : 0), 1, 0xf4f9ff);
  }
}

function house(m: Pix, snowy: boolean) {
  const wall = snowy ? 0xb06c38 : 0xf7f2e9, wallDark = snowy ? 0x7e4826 : 0xd9ccb6, roof = snowy ? 0x7a4a2c : 0xd98a5c, trim = snowy ? 0xd08e50 : 0xb98a5a;
  // Chimney
  m.rect(127, 5, 7, 12, INK); m.rect(128, 6, 5, 11, 0x9c948c); m.rect(128, 9, 3, 1, 0x716a66); m.rect(130, 12, 3, 1, 0x716a66);
  if (snowy) m.rect(127, 4, 7, 2, 0xffffff);
  // Walls
  m.rect(86, 21, 51, 18, INK); m.rect(87, 21, 49, 17, wall);
  for (let y = 24; y < 38; y += snowy ? 3 : 7) m.rect(87, y, 49, 1, wallDark);
  // Roof
  for (let y = 0; y < 13; y++) {
    const half = 17 + y;
    m.rect(DOOR - half - 1, 9 + y, half * 2 + 2, 1, INK);
    m.rect(DOOR - half, 9 + y, half * 2, 1, y % 3 === 2 ? mix(roof, INK, 0.25) : roof);
  }
  if (snowy) {
    for (let x = DOOR - 29; x < DOOR + 29; x++) {
      const edge = Math.max(0, Math.abs(x - DOOR) - 17), deep = 4 + int(1.5 * sin(x * 0.5) + sin(x * 0.23));
      m.rect(x, 9 + edge, 1, Math.min(deep, 13 - edge), 0xffffff);
      if (x % 7 === 3) m.rect(x, 22, 1, 2, 0xe6f1ff);
    }
  } else m.rect(DOOR - 17, 9, 34, 1, 0xf0b088);
  m.rect(DOOR - 30, 21, 60, 1, trim);
  // The door, with its wreath
  m.rect(106, 26, 10, 13, INK); m.rect(107, 27, 8, 12, snowy ? 0xa8323a : 0x6c8562); m.rect(113, 33, 1, 1, 0xffd84d);
  if (snowy) for (const [x, y] of [[110, 28], [111, 28], [109, 29], [112, 29], [109, 30], [112, 30], [110, 31], [111, 31]]) m.rect(x, y, 1, 1, 0x58b878);
  // The path
  for (let y = 39; y < H; y++) m.rect(106 - (y - 39), y, 10 + (y - 39) * 2, 1, snowy ? 0xb9cdea : 0xdcbd80);
}

/** Everything that doesn't move. */
function paint(snowy: boolean) {
  const m = new Pix(W, H), top = snowy ? 0x141d4a : 0x3d3a78, low = snowy ? 0x4a5fa6 : 0xe58f6a;
  for (let y = 0; y < H; y++) m.rect(0, y, W, 1, mix(top, low, Math.min(1, y / 34)));
  [[6, 4], [17, 9], [29, 3], [41, 7], [54, 4], [66, 10], [77, 3], [90, 7], [103, 3], [146, 14]].forEach(([x, y], i) => m.rect(x, y, 1, 1, 0xffffff, i % 3 === 0 ? 0.9 : 0.55));
  m.ellipse(74, 9, 4, 4, 0xf6f2d8); m.ellipse(76, 8, 3, 3, mix(top, low, 0.24));
  const near = (x: number) => int(1.6 * sin(x * 0.08) + 0.8 * sin(x * 0.21));
  if (snowy) {
    // Hills, then the snow in front
    for (let x = 0; x < W; x++) {
      const far = 28 + int(3 * sin(x * 0.055 + 1) + 1.5 * sin(x * 0.13)), y = 35 + near(x);
      m.rect(x, far, 1, H - far, 0x6d83c0); m.rect(x, y, 1, H - y, 0xdfeafa); m.rect(x, y, 1, 1, 0xffffff);
    }
    pine(m, 70, 35, 15); pine(m, 80, 37, 19); pine(m, 145, 37, 17);
  } else {
    m.rect(0, 28, W, 16, 0x3f7fa8); m.rect(0, 28, W, 1, 0xffc79a);
    for (const [x, y] of [[8, 31], [30, 33], [52, 31], [20, 36], [62, 34]]) m.rect(x, y, 7, 1, 0x8fc0d6, 0.7);
    for (let x = 0; x < W; x++) { const y = 36 + near(x); m.rect(x, y, 1, H - y, 0xefd6a0); m.rect(x, y, 1, 1, 0xfbe9c4); }
  }
  house(m, snowy);
  return m;
}

const still = new Map<boolean, Pix>();

/** Draws the picture `t` seconds in. `bright` turns the lamps up, for the pointer being over it. */
export function drawBanner(m: Pix, t: number, bright: boolean, snowy: boolean = CHRISTMAS) {
  if (!still.has(snowy)) still.set(snowy, paint(snowy));
  m.blit(still.get(snowy)!, 0, 0);
  // Warm windows, and their light on the ground
  const flicker = 0.04 * sin(t * 3.1) + 0.03 * sin(t * 7.3);
  for (const x of [91, 121]) {
    m.rect(x - 2, 25, 14, 11, 0xffb347, (bright ? 0.42 : 0.24) + flicker);
    m.rect(x - 1, 26, 12, 9, INK); m.rect(x, 27, 10, 7, mix(0xffb84a, 0xfff0b0, (bright ? 0.6 : 0.3) + flicker * 2));
    m.rect(x, 32, 10, 2, 0xf09a3c, 0.5); m.rect(x + 5, 27, 1, 7, 0x7a4a2c); m.rect(x, 30, 10, 1, 0x7a4a2c);
    for (let y = 0; y < 4; y++) m.rect(x - 1 - y, 39 + y, 12 + y * 2, 1, 0xffc766, (bright ? 0.5 : 0.32) * (1 - y / 5) + flicker);
    if (snowy) m.rect(x - 1, 35, 12, 1, 0xffffff);
  }
  // Smoke
  for (let i = 0; i < 3; i++) {
    const k = (t * 0.22 + i / 3) % 1;
    m.ellipse(131 + int(5 * k + 1.5 * sin(k * 6 + i)), 4 - int(k * 7), 1 + int(k * 2), 1 + int(k * 1.5), 0xdfe6f5, 0.5 * (1 - k));
  }
  if (!snowy) return;
  // Coloured lights under the eaves
  for (let i = 0; i < 10; i++) m.rect(84 + i * 6, 22 + (i % 2), 1, 2, (int(t * 1.4) + i) % 3 !== 0 ? BULBS[i % 4] : mix(BULBS[i % 4], 0x20303a, 0.5));
  for (let i = 0; i < 34; i++) {
    const y = int((i * 17 + t * (3.5 + (i % 4) * 1.2)) % H), x = int((i * 41 + 3 * sin(t * 0.6 + i) + 6) % W);
    m.rect(x, y, 1, 1, 0xffffff, i % 3 === 0 ? 0.95 : 0.65);
  }
}

const pic = new Pix(W, H), calm = matchMedia("(prefers-reduced-motion: reduce)");
pic.canvas.className = "office-picture";

/** Puts the picture into the button. The panel is rebuilt often; the picture is the same one each time. */
export function placeBanner(button: Element | null | undefined) {
  button?.prepend(pic.canvas);
  drawNow();
}

function drawNow() {
  const button = pic.canvas.parentElement;
  if (button) drawBanner(pic, calm.matches ? 0 : (performance.now() / 1000) % 100_000, button.matches(":hover"));
}
setInterval(() => { if (!document.hidden && pic.canvas.isConnected) drawNow(); }, 100);
