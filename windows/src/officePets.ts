// The island's animals: a dog, a cat, a penguin, a parrot and a ray fish, the same as the
// Mac app's OfficePets.swift. Each lives in the same place on everyone's screen without a
// word being sent: where it goes next follows from the clock. Only being petted, fed or
// called is shared, as one record per animal.

import { petHat } from "./officeChristmas";
import { drawReaction, glow, officeSounds as sounds, REACTION_SECONDS } from "./officeFun";
import type { OfficeStore, Walker } from "./office";
import { CHRISTMAS, clickedRoom, idiv, ILEFT, isOpen, ITOP, left, nearestOpen, OW, type P, path, roomAt, same, shore } from "./officePlan";
import { Pix } from "./pix";

/** The dog keeps the name it had when it was the only one, for older versions. */
export type PetKind = "pet" | "cat" | "penguin" | "parrot" | "ray";
export const PET_KINDS: PetKind[] = ["pet", "cat", "penguin", "parrot", "ray"];
export const isPet = (s?: string): s is PetKind => (PET_KINDS as string[]).includes(s ?? "");
export const petName = (k: PetKind) => (k === "pet" ? "dog" : k === "ray" ? "ray fish" : k);
export const petFood = (k: PetKind) => ({ pet: "🦴", cat: "🥛", penguin: "🐟", parrot: "🥜", ray: "🦐" })[k];
export const petCall = (k: PetKind) => (k === "parrot" ? "Sit on my shoulder" : k === "ray" ? "Swim along with me" : "Follow me");
export const petUncall = (k: PetKind) => (k === "parrot" ? "Fly off" : k === "ray" ? "Swim off" : "Stop following");
const called = (k: PetKind) => (k === "parrot" ? "The parrot sits on your shoulder now" : k === "ray" ? "The ray fish swims along with you now" : `The ${petName(k)} follows you now`);

export const SLOT_SECONDS = 24;
/** Different for each, so they don't all move at once to the same tune. */
const SALT: Record<PetKind, number> = { pet: 0, cat: 7001, penguin: 13007, parrot: 29009, ray: 0 };
export function roll(k: PetKind, slot: number) {
  let h = Math.imul(slot + SALT[k], 2654435761) >>> 0;
  h = (h ^ (h >>> 15)) >>> 0; h = Math.imul(h, 2246822519) >>> 0;
  return (h ^ (h >>> 13)) >>> 0;
}

/** A place it likes: the floor there, and how high above it it sits (on a desk, a shelf, a roof). */
export interface Haunt { point: P; lift: number }
const rooms = (all: number[][]): Haunt[] => all.map(([room, x, y, lift]) => ({ point: { x: left(room) + x, y }, lift }));
const beach = (all: number[][]): Haunt[] => all.map(([x, y, lift = 0]) => ({ point: { x, y }, lift }));
export const HAUNTS: Record<PetKind, Haunt[]> = {
  pet: [...rooms([[1, 170, 220, 0], [1, 30, 150, 0], [1, 242, 118, 0], [2, 136, 214, 0], [2, 30, 154, 0], [2, 150, 114, 0]]),
    ...beach([[110, 302], [206, 346], [358, 346], [418, 306], [544, 314], [120, 354]])],
  // Mostly on top of things: the paper cabinets, the plotter, and Room 2's low table.
  cat: [...rooms([[1, 158, 102, 26], [1, 214, 102, 26], [1, 46, 100, 35], [1, 100, 206, 0], [2, 136, 176, 14], [2, 126, 176, 14], [2, 160, 214, 0]]), ...beach([[398, 314], [118, 306]])],
  penguin: [...rooms([[1, 154, 214, 0], [2, 126, 110, 0]]), ...beach([[440, 310], [38, 310], [358, 354], [206, 322], [530, 310], [170, 298]])],
  // The hoop, shelves, the arcade, the drinks hut, the music player, the signpost and the snowman.
  parrot: [...rooms([[1, 90, 102, 66], [1, 212, 232, 37], [2, 94, 99, 40], [2, 196, 232, 37], [2, 222, 232, 37]]),
    ...beach([[26, 286, 44], [363, 331, 35], [369, 297, 34]]), ...(CHRISTMAS ? beach([[96, 286, 34]]) : [])],
  ray: [],
};
export const haunt = (k: PetKind, slot: number) => HAUNTS[k][roll(k, slot) % HAUNTS[k].length];
export const naps = (k: PetKind, slot: number) => idiv(roll(k, slot), 64) % 5 < (k === "cat" ? 4 : k === "penguin" ? 1 : 2);
/** Where it may have been told to wait. */
export const petAllows = (k: PetKind, p: P) =>
  k === "ray" ? p.x <= OW && p.y >= 290 && p.y <= 410 : isOpen(p) || (k === "parrot" && HAUNTS.parrot.some((h) => same(h.point, p)));

export interface Pet {
  position: P; goal: P; path: P[]; facesLeft: boolean; walking: boolean; walked: number;
  /** 1 petted, 2 fed; and when that began here. */
  act: number; actSince: number;
  /** Since when it has been sitting still. */
  restSince: number;
  /** How high it is off the floor. */
  lift: number;
  /** The parrot's flight: where it took off, and how far it goes. */
  flyFrom: P; flyLift: number; flyLength: number;
  /** The parrot on someone's shoulder. */
  carried: boolean;
  /** The ray: out of sight, or up (-1) or down (1) the water beside the house. */
  away: boolean; along: number;
}
const newPet = (): Pet => ({
  position: { x: 0, y: 0 }, goal: { x: -1, y: -1 }, path: [], facesLeft: false, walking: false, walked: 0, act: 0, actSince: -100, restSince: 0,
  lift: 0, flyFrom: { x: 0, y: 0 }, flyLift: 0, flyLength: 1, carried: false, away: false, along: 0,
});
export interface PetPose { kind: "walk" | "eat" | "sit" | "sleep" | "fly" | "slide"; f: number }

const far = (a: P, b: P) => Math.hypot(a.x - b.x, a.y - b.y);
const clamp = (v: number, low: number, high: number) => Math.min(high, Math.max(low, v));
const slotAt = (t: number) => Math.trunc(t / SLOT_SECONDS);

// The ray's way round: along the beach, up the water on the right, behind the island where
// nobody sees it, and down the left.
const bay = (x: number) => Math.min(394, shore(x) + 16);
function rayRound(t: number): { at: P; along: number; away: boolean } {
  const s = t % 92;
  if (s < 58) { const x = -60 + (s / 58) * 680; return { at: { x, y: bay(x) }, along: 0, away: false }; }
  if (s >= 63 && s < 73) return { at: { x: 580, y: 150 - (s - 63) * 9.5 }, along: -1, away: false };
  if (s >= 79 && s < 89) return { at: { x: -20, y: 55 + (s - 79) * 9.5 }, along: 1, away: false };
  return { at: { x: -60, y: 340 }, along: 0, away: true };
}
function sliding(p: Pet) {
  let from = p.position, length = 0;
  for (const next of p.path) { length += far(next, from); from = next; }
  return length > 46;
}

export class Pets {
  readonly all: Record<PetKind, Pet> = { pet: newPet(), cat: newPet(), penguin: newPet(), parrot: newPet(), ray: newPet() };
  /** Pet (1) or feed (2) it once I'm there. */
  plan?: { kind: PetKind; act: number };
  /** The self-test keeps the dog, or the others, out of its way. */
  onlyDog = false;
  dogStays?: P;
  private readonly office: OfficeStore;
  constructor(office: OfficeStore) { this.office = office; }

  get about(): PetKind[] { return this.onlyDog ? ["pet"] : PET_KINDS; }
  zone(k: PetKind) { return k === "ray" ? (this.office.myRoom === 0 ? 0 : 3) : clickedRoom(this.all[k].position); }
  follows(k: PetKind) { const who = this.office.shared.records.get(k)?.who; return who && this.office.walkers.has(who) ? who : undefined; }

  /** Tells it to wait where it is for a while, following whoever it followed. */
  private hold(k: PetKind, act: number, who?: string) {
    let p = this.all[k].position;
    if (k === "ray") { const x = clamp(p.x, 20, 540); p = { x, y: bay(x) }; }
    // Rounded first: beside furniture that can tip it into a place others wouldn't accept.
    p = { x: Math.round(p.x), y: Math.round(p.y) };
    if (!petAllows(k, p)) p = nearestOpen(p) ?? HAUNTS[k][0].point;
    this.office.change(k, [slotAt(this.office.lastStep) + 1, p.x, p.y, act], who);
  }

  /** A click on one: over to it, to choose what to do. Returns where to walk, if that's needed. */
  meet(k: PetKind, w: Walker): P | undefined {
    this.hold(k, 0, this.follows(k));
    this.plan = undefined;
    const p = this.all[k].position;
    if (k === "ray") { // from the snow right above it, or from the boat
      if (w.person.room === 0) return;
      return Math.abs(p.x - w.position.x) > 20 || w.position.y < shore(p.x) - 36 ? nearestOpen({ x: clamp(p.x, 40, 520), y: shore(p.x) - 16 }, Infinity, true) : undefined;
    }
    if (far(p, w.position) <= 26) return;
    const spot = nearestOpen({ x: p.x + (w.position.x < p.x ? -17 : 17), y: p.y }, Infinity, true);
    return spot && roomAt(spot) === w.person.room ? spot : undefined;
  }

  call(k: PetKind) {
    const me = this.office.me;
    this.hold(k, 0, this.follows(k) === me ? undefined : me);
    this.office.say(this.follows(k) === me ? called(k) : `The ${petName(k)} goes its own way`);
    sounds.greet(k);
  }

  /** Someone who said they'd pet or feed one does it once they're there. */
  carryOut(w: Walker) {
    if (!this.plan) return;
    const { kind: k, act } = this.plan, p = this.all[k].position;
    if (this.zone(k) !== w.person.room) { this.plan = undefined; return; }
    if (w.path.length) return;
    this.plan = undefined;
    const close = k === "ray" ? w.person.room === 0 || (Math.abs(p.x - w.position.x) < 44 && w.position.y > 290) : far(p, w.position) < 46;
    if (!close) return this.office.say(`The ${petName(k)} wandered off`);
    this.hold(k, act, this.follows(k));
    if (act === 1) sounds.greet(k); else sounds.munch();
  }

  // ---------------------------------------------------------------- moving about

  step(t: number, dt: number, fresh: boolean) {
    for (const k of this.about) k === "parrot" ? this.fly(t, dt, fresh) : k === "ray" ? this.swim(t, dt, fresh) : this.walk(k, t, dt, fresh);
  }
  /** Where it was told to wait, if that still holds. */
  private waiting(k: PetKind, t: number): P | undefined {
    const v = this.office.shared.records.get(k)?.v, slot = slotAt(t);
    return v && slot <= v[0] && slot >= v[0] - 2 ? { x: v[1], y: v[2] } : undefined;
  }

  private walk(k: PetKind, t: number, dt: number, fresh: boolean) {
    const p = this.all[k], who = this.follows(k), w = who ? this.office.walkers.get(who) : undefined;
    let speed = k === "penguin" ? 27 : k === "cat" ? 40 : 46, goal: P;
    if (w) {
      // One behind the other, if they all follow the same person.
      const behind = k === "pet" ? 17 : k === "cat" ? 34 : 50;
      goal = nearestOpen({ x: w.position.x + (w.facing === "right" ? -behind : behind), y: w.position.y + 1 }) ?? p.goal;
      if (far(goal, p.goal) < 14) goal = p.goal;
      speed = far(goal, p.position) > 40 ? 118 : 80;
    } else goal = (k === "pet" && this.dogStays) || (this.waiting(k, t) ?? haunt(k, slotAt(t)).point);
    if (fresh || p.goal.x < 0) { p.position = goal; p.path = []; p.restSince = t - 10; }
    else if (!same(goal, p.goal)) p.path = same(p.position, goal) ? [] : path(p.position, goal, true);
    p.goal = goal;
    // The penguin goes on its belly when it's far.
    if (k === "penguin" && sliding(p)) speed = Math.max(speed, 92);
    // Down from the desk first.
    const up = !p.path.length && !w ? HAUNTS[k].find((h) => same(h.point, p.position))?.lift ?? 0 : 0;
    p.lift = fresh ? up : p.lift + clamp(up - p.lift, -110 * dt, 110 * dt);
    p.walking = p.path.length > 0;
    let go = p.lift > 8 && up === 0 ? 0 : speed * dt;
    while (go > 0 && p.path.length) {
      const next = p.path[0], dx = next.x - p.position.x, dy = next.y - p.position.y, d = Math.hypot(dx, dy);
      if (Math.abs(dx) > 0.3) p.facesLeft = dx < 0;
      if (d <= go) { p.position = next; p.path.shift(); } else p.position = { x: p.position.x + (dx / d) * go, y: p.position.y + (dy / d) * go };
      p.walked += Math.min(d, go);
      go -= d;
      p.restSince = t;
    }
  }

  private fly(t: number, dt: number, fresh: boolean) {
    const p = this.all.parrot, who = this.follows("parrot"), on = who ? this.office.walkers.get(who) : undefined;
    if (on) {
      const w = this.office.staged(on, t), sits = w.sits && !w.path.length && !w.walking;
      const to = { x: w.position.x + 9, y: w.position.y + 0.5 }, up = 14 - (sits ? (w.atDesk ? 8 : 5) : 0);
      const dx = to.x - p.position.x, dy = to.y - p.position.y, d = Math.hypot(dx, dy), go = 170 * dt;
      if (fresh || p.carried || (d <= go + 2 && Math.abs(p.lift - up) < 6)) {
        Object.assign(p, { position: to, lift: up, carried: true, walking: false });
        if ((w.walking || w.path.length) && (w.facing === "left" || w.facing === "right")) p.facesLeft = w.facing === "left";
      } else {
        if (d > 1) { const q = Math.min(1, go / d); p.position = { x: p.position.x + dx * q, y: p.position.y + dy * q }; p.facesLeft = dx < 0; }
        p.lift += clamp((d > 40 ? up + 24 : up) - p.lift, -90 * dt, 90 * dt);
        p.walking = true; p.walked += go; p.restSince = t;
      }
      p.goal = p.position;
      return;
    }
    const told = this.waiting("parrot", t);
    const spot = told ? { point: told, lift: HAUNTS.parrot.find((h) => same(h.point, told))?.lift ?? 0 } : haunt("parrot", slotAt(t));
    if (fresh || p.goal.x < 0) Object.assign(p, { position: spot.point, lift: spot.lift, restSince: t - 10, walking: false });
    else if (!same(spot.point, p.goal)) Object.assign(p, { flyFrom: p.position, flyLift: p.lift, flyLength: Math.max(1, far(spot.point, p.position)), walking: true });
    p.goal = spot.point;
    p.carried = false;
    if (!p.walking) return;
    const gone = Math.min(p.flyLength, far(p.position, p.flyFrom) + 96 * dt), q = gone / p.flyLength;
    p.position = { x: p.flyFrom.x + (spot.point.x - p.flyFrom.x) * q, y: p.flyFrom.y + (spot.point.y - p.flyFrom.y) * q };
    p.lift = p.flyLift + (spot.lift - p.flyLift) * q + Math.sin(Math.PI * q) * Math.min(34, 8 + p.flyLength / 4);
    if (Math.abs(spot.point.x - p.flyFrom.x) > 1) p.facesLeft = spot.point.x < p.flyFrom.x;
    p.walked += 96 * dt; p.restSince = t;
    if (q >= 1) Object.assign(p, { position: spot.point, lift: spot.lift, walking: false });
  }

  private swim(t: number, dt: number, fresh: boolean) {
    const p = this.all.ray, round = rayRound(t), who = this.follows("ray"), w = who ? this.office.walkers.get(who) : undefined, spot = this.waiting("ray", t);
    let to = round.at.x, inBay = round.along === 0 && !round.away, speed = 60;
    if (w) { to = clamp(w.position.x + 4, 20, 530); inBay = true; speed = 95; }
    else if (spot) { to = spot.x; inBay = true; speed = 40; }
    const wasInBay = p.along === 0 && !p.away && p.goal.x >= 0;
    if (fresh || p.goal.x < 0 || (!wasInBay && !inBay)) {
      p.position = inBay ? { x: to, y: bay(to) } : round.at;
      p.along = inBay ? 0 : round.along;
      p.away = !inBay && round.away;
    } else {
      // Never over land: out of the picture at one end, and on from there.
      let x = p.position.x;
      if (!wasInBay) { x = to < 280 ? -40 : 600; p.along = 0; p.away = false; }
      const edge = x < 280 ? -46 : 606;
      if (!inBay) to = edge;
      const dx = to - x, go = Math.min(Math.abs(dx), speed * dt);
      if (Math.abs(dx) > 2) p.facesLeft = dx < 0;
      x += dx < 0 ? -go : go;
      p.position = { x, y: bay(x) };
      if (!inBay && x === edge) p.away = true;
    }
    if (p.along !== 0) p.facesLeft = false;
    p.goal = { x: 0, y: 0 };
  }

  pose(k: PetKind, t: number): PetPose {
    const p = this.all[k], int = Math.trunc;
    if (k === "ray") return { kind: "walk", f: int(t * 3) % 4 };
    if (p.walking) {
      if (k === "parrot") return { kind: "fly", f: int(t * 11) % 2 };
      if (k === "penguin" && sliding(p)) return { kind: "slide", f: 0 };
      return { kind: "walk", f: int(p.walked / (k === "penguin" ? 3 : 5)) % 2 };
    }
    if (p.act === 2 && t - p.actSince < 5) return { kind: "eat", f: int(t * 5) % 2 };
    const alone = !this.follows(k) && slotAt(t) > (this.office.shared.records.get(k)?.v[0] ?? 0);
    return alone && naps(k, slotAt(t)) && t - p.restSince > 1.5 && t - p.actSince > 5 ? { kind: "sleep", f: 0 } : { kind: "sit", f: int(t * 2) % 2 };
  }

  // ---------------------------------------------------------------- under the pointer, and in the picture

  at(p: P): PetKind | undefined {
    return [...this.about].reverse().find((k) => {
      const pet = this.all[k], at = pet.position;
      if (k === "ray") return pet.along === 0 && !pet.away && Math.abs(p.x - at.x) < 13 && Math.abs(p.y - at.y) < 9;
      const y = at.y - pet.lift;
      return Math.abs(p.x - at.x) < 10 && p.y > y - 17 && p.y < y + 3;
    });
  }

  /** Everyone but the ray, which `drawRay` puts in the water. */
  draw(k: PetKind, m: Pix, t: number) {
    const p = this.all[k], x = Math.round(p.position.x), floor = Math.round(p.position.y), y = floor - Math.round(p.lift), pose = this.pose(k, t);
    if (!p.carried && (p.lift < 1 || p.walking)) m.ellipse(x, floor, p.lift < 1 ? 8 : 5, 2, 0x0a0820, p.lift < 1 ? 0.3 : 0.18);
    const pic = petSprite(k, pose, p.facesLeft);
    if (this.office.isHovered({ k: "pet", pet: k }) && this.zone(k) === this.office.myRoom) m.blit(glow(pic), x - 12, y - 18); else m.blit(pic, x - 11, y - 17);
    const head = petHead(k, pose);
    if (head) petHat(m, x - 11, y - 17, head, p.facesLeft);
    if (pose.kind === "eat" && p.lift < 1) drawBowl(m, x + (p.facesLeft ? -10 : 10), y + 1);
    if (p.act === 1 && t - p.actSince < REACTION_SECONDS) drawReaction(m, "heart", x, y - 17, t - p.actSince);
    if (pose.kind === "sleep") m.text("z", x + (p.facesLeft ? -12 : 9), y - 15 - Math.trunc(((t * 0.7) % 1) * 5), 0xffffff);
  }

  /** In the water, under the jetty and the boat. The picture's origin is its corner here. */
  drawRay(m: Pix, t: number) {
    const p = this.all.ray;
    if (!this.about.includes("ray") || p.away) return;
    const x = Math.round(p.position.x) + ILEFT, y = Math.round(p.position.y + Math.sin(t * 1.1)) + ITOP, pic = raySprite(Math.trunc(t * 3) % 4, p.facesLeft, p.along);
    if (this.office.isHovered({ k: "pet", pet: "ray" }) && this.office.myRoom === 0) m.blit(glow(pic), x - idiv(pic.w, 2) - 1, y - idiv(pic.h, 2) - 1);
    else m.blit(pic, x - idiv(pic.w, 2), y - idiv(pic.h, 2));
    if (p.act === 2 && t - p.actSince < 4) for (let i = 0; i < 3; i++) { // shrimps
      const q = t - p.actSince - i * 0.9;
      if (q > 0 && q < 1) m.rect(x + (p.facesLeft ? -14 : 12) + i * 3 - 3, y - 12 + Math.trunc(q * 11), 3, 2, 0xff9d7a);
    }
    if (p.act === 1 && t - p.actSince < REACTION_SECONDS) drawReaction(m, "heart", x, y - 6, t - p.actSince);
  }
}

// ------------------------------------------------------------------ pictures

const DARK = 0x2a1a24;
const cache = new Map<string, Pix>();

/** 22 × 18; feet on the bottom line but one. */
export function petSprite(k: PetKind, pose: PetPose, facesLeft: boolean): Pix {
  const key = `${k}${pose.kind}${pose.f}${facesLeft}`, hit = cache.get(key);
  if (hit) return hit;
  const m = new Pix(22, 18);
  (k === "cat" ? cat : k === "penguin" ? penguin : k === "parrot" ? parrot : dog)(m, pose);
  m.outlined(0x1a1830);
  const out = facesLeft ? m.flipped() : m;
  cache.set(key, out);
  return out;
}

/** Where its head starts in that picture, for a hat. */
function petHead(k: PetKind, { kind, f }: PetPose): number[] | undefined {
  if (k === "ray" || (k === "parrot" && kind === "fly")) return;
  if (k === "parrot") return [7, kind === "eat" ? 3 + f : 2];
  if (k === "penguin") return kind === "slide" ? [12, 8] : [7, kind === "eat" ? 2 + f : 1];
  if (k === "cat" && kind === "sleep") return [10, 9];
  return kind === "eat" ? [10, 7 + f] : kind === "sit" ? [6, 2] : kind === "sleep" ? [11, 8] : [10, 3];
}

function dog(m: Pix, { kind, f }: PetPose) {
  const coat = 0xfff4e4, mark = 0xa8683c, light = 0xffffff;
  /** The head, its top left at (x, y). */
  const head = (x: number, y: number, front: boolean, shut: boolean) => {
    m.soft(x, y, 9, 8, coat); m.rect(x + (front ? 5 : 2), y, 4, 4, mark);
    if (front) { m.rect(x - 1, y + 1, 2, 5, mark); m.rect(x + 8, y + 1, 2, 5, mark); } else { m.rect(x, y + 1, 3, 6, mark); m.rect(x + 8, y + 4, 3, 3, light); }
    for (const e of front ? [x + 2, x + 6] : [x + 6]) m.rect(e, shut ? y + 5 : y + 3, 1, shut ? 1 : 2, DARK);
    if (front) { m.rect(x + 3, y + 5, 3, 2, light); m.rect(x + 4, y + 5, 1, 1, DARK); } else m.rect(x + 10, y + 4, 1, 1, DARK);
  };
  if (kind === "sleep") {
    m.ellipse(10, 12, 8, 4, coat); m.rect(5, 9, 2, 3, mark); m.rect(9, 8, 2, 3, mark); m.rect(3, 14, 10, 2, mark);
    head(11, 8, false, true);
  } else if (kind === "sit" || kind === "slide") {
    m.soft(6, 9, 9, 7, coat); m.rect(8, 11, 5, 4, light); m.rect(7, 15, 2, 1, light); m.rect(12, 15, 2, 1, light);
    m.rect(15, 14 - f, 3, 2, mark); m.rect(17, 12 - f, 1, 2, mark);
    head(6, 2, true, false);
  } else {
    const eating = kind === "eat", step = eating ? 0 : f;
    m.soft(4, 9, 11, 5, coat); m.rect(6, 9, 2, 2, mark); m.rect(10, 9, 2, 3, mark); m.rect(6, 13, 7, 1, light);
    for (const [x, d] of [[4, step], [7, 1 - step], [10, step], [13, 1 - step]]) m.rect(x + (eating ? 0 : d), 14, 2, 2 - (eating ? 0 : d), coat);
    m.rect(2 + f % 2, 6, 2, 4, mark);
    head(10, eating ? 7 + f : 3, false, eating);
  }
}

function cat(m: Pix, { kind, f }: PetPose) {
  const coat = 0xf2a552, stripe = 0xc87430, light = 0xfff0dc;
  const head = (x: number, y: number, front: boolean, shut: boolean) => {
    m.rect(x, y - 1, 2, 3, coat); m.rect(x + 6, y - 1, 2, 3, coat); m.rect(x, y, 1, 1, 0xffb8b0); m.rect(x + 7, y, 1, 1, 0xffb8b0);
    m.soft(x, y + 1, 8, 7, coat); m.rect(x + 3, y + 1, 1, 2, stripe); m.rect(x + 5, y + 1, 1, 2, stripe);
    for (const e of front ? [x + 1, x + 5] : [x + 5]) if (shut) m.rect(e, y + 5, 2, 1, DARK); else { m.rect(e, y + 3, 2, 2, 0x5fbf6a); m.rect(e + (front ? 0 : 1), y + 3, 1, 2, DARK); }
    m.rect(x + (front ? 2 : 5), y + 6, front ? 4 : 3, 2, light); m.rect(x + (front ? 3 : 7), y + 5, front ? 2 : 1, 1, 0xf07a8c);
  };
  if (kind === "walk" || kind === "eat") {
    const eating = kind === "eat", step = eating ? 0 : f;
    m.soft(4, 9, 11, 4, coat); for (const x of [6, 9, 12]) m.rect(x, 9, 1, 2, stripe);
    for (const [x, d] of [[4, step], [7, 1 - step], [10, step], [13, 1 - step]]) m.rect(x + (eating ? 0 : d), 13, 1, 3 - (eating ? 0 : d), coat);
    m.rect(2, 3 + f, 2, 7 - f, coat); m.rect(1, 2 + f, 2, 2, stripe); // tail up
    head(11, eating ? 7 + f : 3, false, eating);
  } else if (kind === "sleep") { // curled up
    m.ellipse(10, 12, 8, 4, coat); for (const x of [5, 8, 11]) m.rect(x, 8, 1, 3, stripe);
    m.rect(3, 14, 12, 2, stripe); m.rect(3, 13, 2, 2, stripe);
    head(11, 8, false, true);
  } else {
    const g = kind === "sit" ? f : 0;
    m.soft(7, 9, 8, 7, coat); m.rect(9, 11, 4, 4, light); m.rect(8, 15, 2, 1, light); m.rect(12, 15, 2, 1, light); m.rect(7, 11, 1, 2, stripe); m.rect(14, 11, 1, 2, stripe);
    m.rect(15, 14, 4, 2, coat); m.rect(18, 11 - g, 2, 4 + g, coat); m.rect(18, 11 - g, 2, 1, stripe);
    head(7, 2, true, false);
  }
}

function penguin(m: Pix, { kind, f: g }: PetPose) {
  const coat = 0x33406b, belly = 0xffffff, beak = 0xffa63d;
  if (kind === "slide") { // on its belly
    m.soft(3, 11, 14, 5, coat); m.rect(5, 14, 12, 2, belly); m.rect(1, 12, 3, 1, beak); m.rect(1, 14, 3, 1, beak); m.rect(7, 9, 5, 2, coat);
    m.soft(13, 8, 7, 7, coat); m.rect(16, 10, 3, 4, belly); m.rect(17, 10, 1, 2, DARK); m.rect(19, 12, 2, 1, beak);
    return;
  }
  const walking = kind === "walk", eating = kind === "eat", f = walking || eating ? g : 0, lean = walking ? f * 2 - 1 : 0, y = eating ? 3 + f : 2, asleep = kind === "sleep";
  m.rect(7 + (walking ? f : 0), 15, 3, 1, beak); m.rect(12 - (walking ? f : 0), 15, 3, 1, beak);
  m.soft(6, 6, 10, 9, coat); m.soft(8, 8, 6, 7, belly);
  m.rect(4 + (walking ? f : 0), 8, 2, 5, coat); m.rect(16 - (walking ? 1 - f : 0), 8, 2, 5, coat);
  m.soft(7 + lean, y, 8, 7, coat); m.rect(8 + lean, y + 2, 6, 4, belly); m.rect(10 + lean, y + 1, 2, 2, coat);
  for (const e of [9, 12]) m.rect(e + lean, asleep ? y + 4 : y + 3, 1, asleep ? 1 : 2, DARK);
  m.rect(10 + lean, y + 5, 2, eating ? 2 : 1, beak);
}

function parrot(m: Pix, { kind, f }: PetPose) {
  const body = 0xe8434f, wing = 0x3a7fe0, band = 0xffd23d, beak = 0xffe9c4;
  if (kind === "fly") {
    m.rect(1, 10, 5, 2, wing); m.rect(1, 9, 3, 1, body);
    m.soft(5, 8, 10, 5, body);
    if (f === 0) { m.rect(7, 2, 5, 7, wing); m.rect(6, 2, 2, 5, wing); m.rect(8, 7, 5, 2, band); } else { m.rect(7, 11, 5, 5, wing); m.rect(6, 13, 2, 3, wing); m.rect(8, 10, 5, 2, band); }
    m.soft(13, 6, 6, 6, body); m.rect(16, 7, 2, 2, 0xffffff); m.rect(17, 7, 1, 2, DARK); m.rect(18, 9, 2, 2, beak);
    return;
  }
  const dip = kind === "eat" ? 1 + f : 0, wag = kind === "sit" ? f : 0, asleep = kind === "sleep";
  m.rect(5, 13, 3, 3, wing); m.rect(4, 14 + wag, 2, 3 - wag, wing);
  m.soft(7, 8, 7, 7, body); m.soft(6, 9, 5, 5, wing); m.rect(7, 9, 4, 1, band); m.rect(9, 15, 1, 1, 0x8a7a6a); m.rect(12, 15, 1, 1, 0x8a7a6a);
  m.soft(8, 4 + dip, 7, 6, body); m.rect(11, 5 + dip, 3, 3, 0xffffff);
  m.rect(12, asleep ? 7 : 5 + dip, asleep ? 2 : 1, asleep ? 1 : 2, DARK);
  m.rect(14, 7 + dip, 3, 2, beak); m.rect(15, 9 + dip, 1, 1, beak);
}

/** From above. 32 × 18 along the beach, turned when it swims up (-1) or down (1). */
function raySprite(f: number, facesLeft: boolean, along: number): Pix {
  const key = `ray${f}${facesLeft}${along}`, hit = cache.get(key);
  if (hit) return hit;
  const m = new Pix(32, 18), skin = 0x4f6fb0, light = 0x7f9fd8, spot = 0xcfe0ff, flap = [0, 1, 2, 1][f];
  for (let x = 1; x < 13; x++) m.rect(x, 8 + (x < 7 ? Math.round(Math.sin(x * 0.8 + f * 1.57)) : 0), 1, x > 8 ? 2 : 1, skin); // the tail
  for (let x = 12; x < 28; x++) { // the wings: a kite, its tips beating
    const half = x < 19 ? idiv((x - 11) * (8 - flap), 7) : idiv((28 - x) * (8 - flap), 9);
    m.rect(x, 9 - half, 1, Math.max(1, half * 2), skin);
    if (half > 3) { m.rect(x, 9 - half + 1, 1, 1, light); m.rect(x, 9 + half - 2, 1, 1, light); }
  }
  m.soft(16, 6, 13, 6, light); m.rect(18, 7, 8, 4, skin);
  for (const [x, y] of [[16, 5], [17, 12], [20, 4 + idiv(flap, 2)], [21, 13 - idiv(flap, 2)]]) m.rect(x, y, 1, 1, spot);
  m.rect(26, 6, 2, 2, 0xffffff); m.rect(26, 10, 2, 2, 0xffffff); m.rect(27, 6, 1, 2, DARK); m.rect(27, 10, 1, 2, DARK);
  if (CHRISTMAS) { m.rect(19, 7, 5, 4, 0xe0404a); m.rect(23, 6, 2, 6, 0xffffff); m.rect(17, 8, 2, 2, 0xffffff); }
  m.outlined(0x24345e);
  let out = facesLeft ? m.flipped() : m;
  if (along) {
    const up = new Pix(18, 32);
    if (along > 0) up.g.setTransform(0, 1, 1, 0, 0, 0); else up.g.setTransform(0, -1, 1, 0, 0, 32);
    up.g.drawImage(out.canvas, 0, 0);
    up.origin(0, 0);
    out = up;
  }
  cache.set(key, out);
  return out;
}

function drawBowl(m: Pix, x: number, y: number) {
  m.soft(x - 5, y - 4, 11, 5, 0x1a1830); m.rect(x - 4, y - 3, 9, 3, 0x4d8dff); m.rect(x - 3, y - 4, 7, 1, 0xb4683c);
}
