// Small pictures made of whole pixels, for the virtual office.

import type { Thing } from "./officeShared";

export function mix(a: number, b: number, t: number) {
  const m = (s: number) => Math.trunc(((a >> s) & 255) * (1 - t) + ((b >> s) & 255) * t) << s;
  return m(16) | m(8) | m(0);
}
const FONT: Record<string, string[]> = {
  R: ["##.", "#.#", "##.", "#.#", "#.#"], O: ["###", "#.#", "#.#", "#.#", "###"], M: ["#.#", "###", "###", "#.#", "#.#"],
  L: ["#..", "#..", "#..", "#..", "###"], U: ["#.#", "#.#", "#.#", "#.#", "###"], N: ["##.", "#.#", "#.#", "#.#", "#.#"],
  G: ["###", "#..", "#.#", "#.#", "###"], E: ["###", "#..", "##.", "#..", "###"],
  B: ["##.", "#.#", "##.", "#.#", "##."], A: [".#.", "#.#", "###", "#.#", "#.#"], C: ["###", "#..", "#..", "#..", "###"], H: ["#.#", "#.#", "###", "#.#", "#.#"],
  "1": [".#.", "##.", ".#.", ".#.", "###"], "2": ["###", "..#", "###", "#..", "###"], "3": ["###", "..#", ".##", "..#", "###"],
  "0": ["###", "#.#", "#.#", "#.#", "###"], "4": ["#.#", "#.#", "###", "..#", "..#"], "5": ["###", "#..", "###", "..#", "###"], "6": ["###", "#..", "###", "#.#", "###"],
  "7": ["###", "..#", ".#.", ".#.", ".#."], "8": ["###", "#.#", "###", "#.#", "###"], "9": ["###", "#.#", "###", "..#", "###"],
  F: ["###", "#..", "##.", "#..", "#.."], T: ["###", ".#.", ".#.", ".#.", ".#."], P: ["###", "#.#", "###", "#..", "#.."],
  z: ["###", "..#", ".#.", "#..", "###"],
};

/** A small picture made of whole pixels. Colours are 0xRRGGBB. */
export class Pix {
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
  /** Where (0, 0) is, for drawing the floor plan inside a bigger picture. */
  origin(x: number, y: number) { this.g.setTransform(1, 0, 0, 1, x, y); }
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
    if (ry <= 0) return;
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
  /** Letters for colours, e.g. { "#": 0x1a1830 }. */
  picture(rows: string[], x: number, y: number, colours: Record<string, number>, alpha = 1) {
    rows.forEach((row, r) => [...row].forEach((ch, k) => { if (ch in colours) this.rect(x + k, y + r, 1, 1, colours[ch], alpha); }));
  }
  /** Draws another picture here, or only its top rows. */
  blit(s: Pix, x: number, y: number, rows = s.h) {
    this.g.drawImage(s.canvas, 0, 0, s.w, rows, x, y, s.w, rows);
  }
  flipped(): Pix {
    const m = new Pix(this.w, this.h);
    m.g.setTransform(-1, 0, 0, 1, this.w, 0);
    m.g.drawImage(this.canvas, 0, 0);
    m.origin(0, 0);
    return m;
  }
  /** Every pixel `k` × `k`. */
  bigger(k: number): Pix {
    const m = new Pix(this.w * k, this.h * k);
    m.g.drawImage(this.canvas, 0, 0, m.w, m.h);
    return m;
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

/** Something with height: `y` is where it meets the floor, for drawing in order. */
export interface Prop { pic: Pix; x: number; top: number; y: number; use?: Thing }

/** A little picture with a dark line round it. */
export function made(w: number, h: number, draw: (m: Pix) => void, ink = 0x1a1830): Pix {
  const m = new Pix(w, h);
  draw(m);
  return m.outlined(ink);
}
