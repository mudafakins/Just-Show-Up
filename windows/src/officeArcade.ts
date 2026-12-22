// Rooftop Run, the arcade machine's own little game: run across the roofs at night, jump
// the gaps and the chimneys, and pick up stars. The best score is the whole team's.
// The same game as the Mac app's OfficeArcade.swift.

import { idiv, type P } from "./officePlan";
import { personSprite, STANDING } from "./officeSprites";
import { mix, Pix } from "./pix";

export const RUN_W = 280, RUN_H = 158;
const ME = 62, CHIMNEY = { w: 10, h: 12 }, int = Math.trunc;
interface Roof { x: number; w: number; top: number; chimney?: number; stars: P[]; look: number }

export class RooftopRun {
  phase: "ready" | "running" | "over" = "ready";
  /** How far I've run, and where my feet are. */
  distance = 0; y = 124; vy = 0;
  stars = 0;
  roofs: Roof[] = [{ x: -80, w: 430, top: 124, stars: [], look: 0 }];
  onRoof = true;
  events: ("jump" | "star" | "land" | "crash")[] = [];
  private holding = false; private wantsJump = 0; private sinceRoof = 0; private spare = 0;
  private seed: number;

  constructor(seed = 1 + Math.floor(Math.random() * 0xfffffffe)) {
    this.seed = (seed | 1) >>> 0;
    while (this.last.x < 700) this.build();
  }
  private get last() { return this.roofs[this.roofs.length - 1]; }
  get speed() { return Math.min(168, 92 + this.distance * 0.011); }
  get score() { return int(this.distance / 10) + this.stars * 10; }

  private roll() {
    let s = this.seed;
    s = (s ^ (s << 13)) >>> 0; s = (s ^ (s >>> 17)) >>> 0; s = (s ^ (s << 5)) >>> 0;
    this.seed = s;
    return s / 0xffffffff;
  }
  /** The next roof: always near enough to reach. */
  private build() {
    const last = this.last, pace = Math.min(168, 92 + Math.max(0, last.x + last.w - ME) * 0.011);
    const gap = pace * (0.26 + 0.24 * this.roll()), w = pace * (1.7 + 1.5 * this.roll());
    const top = Math.max(94, Math.min(136, last.top + 24 - 44 * this.roll())), x = last.x + last.w + gap;
    const chimney = w > pace * 2.3 && this.roll() < 0.6 ? pace + this.roll() * (w - pace * 2) : undefined, stars: P[] = [];
    if (this.roll() < 0.75) {
      // An arc over the gap, or over the chimney.
      const mid = chimney !== undefined ? x + chimney : x - gap / 2, base = chimney === undefined ? Math.min(top, last.top) : top;
      for (let i = -1; i <= 1; i++) stars.push({ x: mid + i * 20, y: base - 44 + Math.abs(i) * 7 });
    }
    this.roofs.push({ x, w, top, chimney, stars, look: Math.min(3, int(this.roll() * 4)) });
  }

  press() {
    if (this.phase === "ready") this.phase = "running";
    this.holding = true;
    this.wantsJump = 0.12;
  }
  release() { this.holding = false; }
  step(dt: number) {
    if (this.phase !== "running") return;
    this.spare = Math.min(0.25, this.spare + dt);
    while (this.spare >= 1 / 120 && this.phase === "running") { this.spare -= 1 / 120; this.tick(1 / 120); }
  }
  private tick(dt: number) {
    this.distance += this.speed * dt;
    const x = this.distance + ME;
    this.wantsJump -= dt;
    this.sinceRoof = this.onRoof ? 0 : this.sinceRoof + dt;
    if (this.wantsJump > 0 && (this.onRoof || (this.sinceRoof < 0.07 && this.vy > 0))) {
      this.vy = -178; this.onRoof = false; this.wantsJump = 0; this.sinceRoof = 1;
      this.events.push("jump");
    }
    // Holding on goes higher.
    this.vy += (this.vy < 0 && this.holding ? 335 : 540) * dt;
    const was = this.y;
    this.y += this.vy * dt;
    let ground: number | undefined;
    for (const r of this.roofs) if (x + 4 > r.x && x - 4 < r.x + r.w) {
      ground = r.top;
      if (r.chimney !== undefined && x + 4 > r.x + r.chimney && x - 4 < r.x + r.chimney + CHIMNEY.w) ground = r.top - CHIMNEY.h;
    }
    if (ground !== undefined && this.vy >= 0 && this.y >= ground) {
      if (was <= ground + 5) {
        if (!this.onRoof) this.events.push("land");
        this.y = ground; this.vy = 0; this.onRoof = true;
      } else this.crash();
    } else this.onRoof = false;
    if (this.y > RUN_H + 30) this.crash();
    for (const r of this.roofs) r.stars = r.stars.filter((s) => {
      if (Math.abs(s.x - x) >= 11 || s.y <= this.y - 34 || s.y >= this.y + 4) return true;
      this.stars++;
      this.events.push("star");
      return false;
    });
    this.roofs = this.roofs.filter((r) => r.x + r.w >= this.distance - 60);
    while (this.last.x < this.distance + 700) this.build();
  }
  private crash() {
    if (this.phase !== "running") return;
    this.phase = "over";
    this.events.push("crash");
  }
  /** How far to the next thing to jump, for the self-test's player. */
  get nextEdge() {
    const x = this.distance + ME;
    return Math.min(999, ...this.roofs.flatMap((r) => [...(r.chimney === undefined ? [] : [r.x + r.chimney - 4]), r.x + r.w]).filter((e) => e > x).map((e) => e - x));
  }

  draw(m: Pix, id: string, shirt: number, t: number) {
    const ink = 0x12142a, { sin } = Math;
    for (let y = 0; y < RUN_H; y++) m.rect(0, y, RUN_W, 1, mix(0x141a3f, 0x5b3f7e, y / RUN_H));
    for (let i = 0; i < 40; i++) m.rect((i * 97 + 13) % RUN_W, (i * 41 + 7) % 84, 1, 1, 0xffffff, 0.35 + 0.35 * sin(t * 2 + i));
    m.ellipse(228, 28, 12, 12, 0xfff2c8); m.ellipse(233, 25, 10, 10, 0x232a58);
    // Two rows of far buildings, moving more slowly.
    for (const [layer, c, slow, base] of [[0, 0x2a2f5e, 0.12, 92], [1, 0x343a70, 0.28, 108]]) {
      const shift = this.distance * slow, first = int(shift / 34);
      for (let i = first; i < first + 11; i++) {
        const x = i * 34 - int(shift), h = (i * 53 + layer * 31) % 38, top = base - h;
        m.rect(x, top, 30, RUN_H, c);
        for (let k = 0; k < 8; k++) if ((i * 7 + k * 5 + layer) % 3 === 0) m.rect(x + 5 + (k % 3) * 8, top + 6 + idiv(k, 3) * 10, 3, 4, 0xffd873, 0.35);
      }
    }
    for (const r of this.roofs) {
      const x = int(r.x - this.distance), w = int(r.w), top = int(r.top), wall = [0x7a4a68, 0x4a5a8c, 0x8a5a4a, 0x4a7a78][r.look];
      if (x >= RUN_W || x + w <= 0) continue;
      m.rect(x, top, w, RUN_H, ink); m.rect(x + 1, top + 1, w - 2, 5, mix(wall, 0xffffff, 0.45)); m.rect(x + 3, top + 6, w - 6, RUN_H, wall); m.rect(x + 3, top + 6, w - 6, 2, 0, 0.3);
      for (let k = x + 10, n = 0; k < x + w - 12; k += 18, n++) for (let row = 0; row < 3; row++) {
        m.rect(k, top + 13 + row * 15, 8, 9, ink); m.rect(k + 1, top + 14 + row * 15, 6, 7, (n * 5 + row * 3 + r.look) % 4 === 0 ? 0xffe08a : 0x2c3560);
      }
      if (r.chimney !== undefined) {
        const cx = x + int(r.chimney), h = CHIMNEY.h;
        m.rect(cx - 1, top - h, 12, h + 1, ink); m.rect(cx, top - h + 1, 10, h - 1, 0xc4604a); m.rect(cx, top - h + 1, 10, 3, 0xe88a6a);
        for (let i = 0; i < 3; i++) { const q = (t * 0.6 + i / 3) % 1; m.ellipse(cx + 5 + int(q * 7), top - h - 3 - int(q * 14), 2, 2, 0xd8d8f0, 0.4 * (1 - q)); }
      }
      for (const s of r.stars) {
        const sx = int(s.x - this.distance), sy = int(s.y) + Math.round(1.5 * sin(t * 5 + s.x));
        m.rect(sx - 1, sy - 4, 3, 9, 0xffd84d); m.rect(sx - 4, sy - 1, 9, 3, 0xffd84d); m.rect(sx - 2, sy - 2, 5, 5, 0xffec9a);
      }
    }
    const running = this.phase === "running";
    m.blit(personSprite(id, shirt, {
      ...STANDING, facing: "right", step: running ? (this.onRoof ? 1 + (int(this.distance / 11) % 2) : 1) : 0, armUp: running && !this.onRoof ? 1 : 0, blink: this.phase === "over",
    }), ME - 11, Math.round(this.y) - 30);
  }
}
