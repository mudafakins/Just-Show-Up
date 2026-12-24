// Where the view of the office is looking. Games and boards are played right where they
// stand: the view glides in until the thing fills most of the window. Only my view does;
// everyone else still sees the whole office. The same as the Mac app's OfficeCamera.

import type { Screen } from "./office";
import { boardAt, COIN_STAND, FOUR_TABLE, IH, ILEFT, ITOP, IW, left, type Block } from "./officePlan";
import { CLOSE } from "./officeTable";

const WHOLE: Block = { x: 0, y: 0, w: IW, h: IH };
/** How long the view takes, in seconds. */
export const GLIDE = 0.5;

/** The thing itself on the floor plan: where its detailed picture goes. */
export function thingAt(s: Screen): Block {
  if (s.k === "board") return boardAt(s.room);
  if (s.k === "arcade") return { x: left(2) + 74, y: 58, w: 40, h: 40 };
  const x = left(s.room);
  return { coin: { x: x + COIN_STAND, y: 204, w: 14, h: 28 }, four: { x: x + FOUR_TABLE, y: 180, w: 46, h: 52 }, darts: { x: x + 20, y: 9, w: 48, h: 48 }, tableTennis: CLOSE }[s.game];
}
/** What the view shows of the picture when it's there. */
export function frameOf(s: Screen): Block {
  // How much is seen, and how far below the thing's middle its centre is.
  const [tall, down] = s.k === "board" ? [84, 3] : s.k === "arcade" ? [50, 1.5] : { coin: [58, -6], four: [66, 3], darts: [68, 3], tableTennis: [134, 5] }[s.game];
  const r = thingAt(s), wide = (tall * IW) / IH;
  return { x: r.x + r.w / 2 + ILEFT - wide / 2, y: r.y + r.h / 2 + down + ITOP - tall / 2, w: wide, h: tall };
}
/** From the floor plan to a view `width` wide on screen. */
export function placeIn(view: Block, r: Block, width: number): Block {
  const k = width / view.w;
  return { x: (r.x + ILEFT - view.x) * k, y: (r.y + ITOP - view.y) * k, w: r.w * k, h: r.h * k };
}

export class Camera {
  private from = WHOLE;
  private to = WHOLE;
  /** How close in: 0 the whole office, 1 right at the thing. */
  private nearFrom = 0;
  private nearTo = 0;
  private since = -100;
  /** What it looks at, or was looking at while it glides out. */
  on?: Screen;

  private part(t: number) { const q = Math.min(1, Math.max(0, (t - this.since) / GLIDE)); return q * q * (3 - 2 * q); }
  view(t: number): Block {
    const q = this.part(t), m = (a: number, b: number) => a + (b - a) * q, { from: f, to } = this;
    return { x: m(f.x, to.x), y: m(f.y, to.y), w: m(f.w, to.w), h: m(f.h, to.h) };
  }
  near(t: number) { return this.nearFrom + (this.nearTo - this.nearFrom) * this.part(t); }
  /** How much of the detailed picture shows: only once the view has all but stopped, so both line up. */
  shown(t: number) { return Math.min(1, Math.max(0, (this.near(t) - 0.96) / 0.03)); }
  gliding(t: number) { return t - this.since < GLIDE + 0.1; }

  go(s: Screen | undefined, t: number, atOnce = false) {
    this.from = this.view(t); this.nearFrom = this.near(t);
    this.to = s ? frameOf(s) : WHOLE; this.nearTo = s ? 1 : 0;
    if (s) this.on = s;
    this.since = atOnce ? t - 100 : t;
  }
}
