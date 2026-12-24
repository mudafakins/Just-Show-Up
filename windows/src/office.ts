// The virtual office: a design studio in a beach house (Rooms 1 and 2), the beach in front of
// it (Room 3), and a boat for whoever is in no room, with everyone who's online as a small
// character. This is what happens there; officeDraw.ts draws it. The same as the Mac app's
// Office.swift, OfficePlay.swift, OfficeBoard.swift, OfficeRelax.swift, OfficeGames.swift,
// OfficeFour.swift, OfficeDarts.swift, OfficeFestive.swift and OfficeZoom.swift.
// All times are in seconds since 2001.

import { RooftopRun } from "./officeArcade";
import { Camera } from "./officeCamera";
import { FLIP_SECONDS, flipCoin } from "./officeCoin";
import { COOKIE_SECONDS, type Gift, type GiftOfDay, GIFTS, loadGift, ORNAMENT_PLACES, saveGift, Snow } from "./officeFestive";
import { airTime, type BallPlace, hoopAt, isReaction, officeSounds as sounds, placeBall, type Reaction, REACTION_SECONDS, shotTime } from "./officeFun";
import { type Dart, DART_FLIGHT, dartTotal, FourGame, type Game, gameAt, gameRoom, gameSpots, gameTitle } from "./officeGames";
import { OfficeMusic, TUNE_LIST } from "./officeMusic";
import { RINK, skater, SNACK_HINTS } from "./officePantry";
import { isPet, type PetKind, petName, Pets } from "./officePets";
import {
  atDrinks, ballHome, BED, boardAt, CHRISTMAS, clickedRoom, coffeeAt, drinksAt, drinkSpots, type Facing, hashID, INDOORS, isBed, isFree, isIn, isOpen, left, mirrorBallX, near, nearestOpen, type P, path,
  type Person, places, roomAt, same, type Snack, snackAt, SNACKS, sofaAt, spots, treeAt, treeSpots,
} from "./officePlan";
import { ACT_HINTS, ACT_SPOTS, actAt, browned, CASTLE, CASTLE_FADES, CASTLE_FALLS, CASTLE_STANDS, castleName, CATCHES, FIREPLACE, isActivity, PIER_MIDDLE } from "./officeRelax";
import { type Activity, type Ball, BH, type BoardLine, type BoardNote, BW, CASTLE_TOP, MOST_LINES, MOST_POINTS, type OfficeSignal, refNow, sameThing, Shared, type Thing } from "./officeShared";
import { CPU, feetAt, isPlayer, isSideB, pong, pongLeave, pongSwing, vsComputer } from "./officeTable";
import { soundsOn } from "./synth";

export interface Walker {
  person: Person; position: P; goal: P; path: P[]; facing: Facing;
  sits: boolean; atDesk: boolean; faces: Facing; walked: number; walking: boolean;
}
export const seated = (w: Walker) => w.sits && !w.path.length && !w.walking;
const facingOf = (dx: number, dy: number): Facing => (Math.abs(dx) >= Math.abs(dy) ? (dx < 0 ? "left" : "right") : dy < 0 ? "up" : "down");
const before = (a: string, b: string) => a.toUpperCase() < b.toUpperCase();
const clamp = (v: number, low: number, high: number) => Math.min(high, Math.max(low, v));

/** When each person's cup, reaction and so on started, on this screen. */
export interface Effect {
  drink?: string; drinkSince: number; react?: Reaction; reactN: number; reactSince: number;
  act?: Activity; actSince: number; left?: { at: number; by: P }; item?: string; itemN: number; itemSince: number;
}
const noEffect = (): Effect => ({ drinkSince: 0, reactN: 0, reactSince: 0, actSince: 0, itemN: 0, itemSince: 0 });

/** What I'm doing now. `item`: "toast", "eat0"–"eat2", "wait", "bite", "got0"–"got7", "build", "splash", "spin". */
export interface Doing { act: Activity; spot: P; arrived: boolean; item?: string; itemN: number; itemSince: number; biteAt: number }
export type Screen = { k: "board"; room: number } | { k: "arcade" } | { k: "game"; game: Game; room: number };
/** What the bar at the bottom offers a choice for. */
export type Prompt = { k: "pet"; pet: PetKind } | { k: "music" } | { k: "tree"; room: number };
type Switch = 0 | 1 | 2;
export const LAMP = 0, PARTY = 1, FAN = 2;

/** How long a pirouette takes. */
const SPIN = 1.4;
const SPEED = 105, KEY_SPEED = 90, DRINK_SECONDS = 50;
export const ARCADE_SPOT: P = { x: left(2) + 94, y: 110 };
export const atArcade = (p: P) => Math.abs(p.x - ARCADE_SPOT.x) < 16 && Math.abs(p.y - ARCADE_SPOT.y) < 4;
/** What a cup of coffee is called in messages; "coffee" is the beach's coconut, from an older version. */
export const COFFEE = "mug";
/** How far the boat is down in the water now. */
export const bobAt = (t: number) => Math.round(1.6 * Math.sin(t * 1.3));
const sips = (age: number) => age > 4 && age % 7 < 0.9;
export { sips };
const isSnack = (s?: string): s is Snack => (SNACKS as string[]).includes(s ?? "");
const calm = () => typeof matchMedia === "function" && matchMedia("(prefers-reduced-motion: reduce)").matches;

export class OfficeStore {
  // From and to the panel
  me = "";
  roster: Person[] = [];
  /** Asks the panel to join a room, or leave mine (0). */
  go: (room: number) => void = () => {};
  /** Tells the team my office is open. */
  sayHi: () => void = () => {};
  /** Tells the team something moved or changed. */
  send: (s: OfficeSignal) => void = () => {};

  readonly shared = new Shared();
  readonly music = new OfficeMusic();
  walkers = new Map<string, Walker>();
  effects = new Map<string, Effect>();
  /** How lit each room is, 0 to 1: empty rooms go dark. */
  light = [1, 0, 0, 1];
  /** How strong each room's party lights are now. */
  party = [0, 0, 0, 0];
  /** The spot I chose, if I've wandered off from my chair. */
  myTarget?: P;
  myLie = false;
  hoveredRoom?: number;
  hoveredThing?: Thing;
  holding = false;
  keys = new Set<Facing>();
  prompt?: Prompt;
  /** Something to tell me for a moment, in place of the hint. */
  note?: string;
  /** What I'm playing or drawing on; the view is zoomed in on it. */
  screen?: Screen;
  readonly camera = new Camera();
  /** Who is flipping the coin, while I could go and watch. */
  coinInvite?: string;
  /** My pen on the board; undefined is the rubber. */
  pen?: number = 0;
  doing?: Doing;
  musicMuted = localStorage.getItem("officeMusicMuted") === "1";
  reactionCount = 0;
  /** They walk to their goals on every screen by themselves. */
  readonly pets = new Pets(this);
  readonly snow = new Snow(this);
  private gift = loadGift();
  // Games of the rooms: when the last disc fell, and my round of darts.
  fourSince = 0;
  darts: Dart[] = [];
  beatDarts = false;
  run = new RooftopRun();
  beatBest = false;
  lastStep = -Infinity;

  /** For the self-test: the dice. */
  random = Math.random;

  private lastHi = -Infinity;
  /** The panel takes a moment to answer; until then, I'm in the room I asked for. */
  private pending?: { room: number; until: number };
  private drinkKind?: string; private drinkUntil = -Infinity;
  private reaction?: Reaction; private reactionUntil = -Infinity;
  /** What I'm walking over to do. */
  private intent?: { thing: Thing; spot: P };
  private due: { at: number; play: () => void }[] = [];
  private wasSipping = false;
  private noteUntil = 0;
  private line?: { room: number; id: string; sent: number; sentAt: number };
  private runStep = 0; private runEnded = 0;

  constructor() {
    this.shared.clock = () => this.clock;
    this.shared.onRecord = (r, still) => {
      if (r.key === "four" && !still) this.fourMoved();
      if (isPet(r.key) && !still && r.v[3] > 0) Object.assign(this.pets.all[r.key], { act: Math.trunc(r.v[3]), actSince: this.clock });
    };
  }

  /** Now, or the self-test's clock when that's ahead. */
  get clock() { return Math.max(refNow(), this.lastStep); }
  now() { return this.clock; }
  get balls() { return this.shared.balls; }
  get myDrink() { return this.clock < this.drinkUntil ? this.drinkKind : undefined; }
  get myReaction() { return this.clock < this.reactionUntil ? this.reaction : undefined; }
  private get mine() { return this.walkers.get(this.me); }
  get myRoom() { return this.mine?.person.room ?? 0; }
  /** Where everyone but me is heading. */
  private get others() { return [...this.walkers].filter(([id]) => id !== this.me).map(([, w]) => w.goal); }
  private anyone(f: (w: Walker) => boolean) { return [...this.walkers.values()].some(f); }

  /** What my teammates should know about me. The panel stops the drink and the reaction by itself. */
  get status() {
    const d = this.doing;
    return {
      target: this.myTarget && { x: Math.round(this.myTarget.x * 10) / 10, y: Math.round(this.myTarget.y * 10) / 10 }, lie: this.myLie || undefined,
      drink: this.myDrink, drinkUntil: this.myDrink ? this.drinkUntil : undefined,
      react: this.myReaction, reactUntil: this.myReaction ? this.reactionUntil : undefined, reactN: this.myReaction && this.reactionCount,
      act: d?.act, item: d?.item, itemN: d?.itemN, wear: this.myWear,
    };
  }

  // ---------------------------------------------------------------- running

  /** Moves everyone on to `now`. */
  step(now: number) {
    const gap = now - this.lastStep;
    // Opened just now, or after a while: everyone is simply where they belong.
    const fresh = gap > 1.5 || gap < 0, dt = clamp(gap, 0, 0.1);
    this.lastStep = now;
    if (fresh || now - this.lastHi > 20) { this.lastHi = now; this.sayHi(); }
    this.moveMe(dt);

    const people = this.roster.map((p) => ({ ...p })), mine = people.find((p) => p.id === this.me);
    if (mine) {
      if (this.pending && (this.pending.room === mine.room || now > this.pending.until)) this.pending = undefined;
      if (this.pending) mine.room = this.pending.room;
      // I went to another room some other way: my old spot no longer counts.
      const zone = this.myTarget && roomAt(this.myTarget);
      if (zone !== undefined && zone !== mine.room) { this.myTarget = undefined; this.myLie = false; this.intent = undefined; }
      Object.assign(mine, { target: this.myTarget, lie: this.myLie, drink: this.myDrink, react: this.myReaction, reactN: this.reactionCount, act: this.doing?.act, item: this.doing?.item, itemN: this.doing?.itemN ?? 0, wear: this.myWear });
    }
    const seats = places(people), here = new Set(people.map((p) => p.id));
    for (const id of [...this.walkers.keys()]) if (!here.has(id)) this.walkers.delete(id);
    for (const person of people) {
      const place = seats.get(person.id);
      if (!place) continue;
      let w = this.walkers.get(person.id);
      // Someone who comes online is in the boat, or comes from it.
      if (!w) this.walkers.set(person.id, (w = { person, position: person.room === 0 ? place.point : { x: 390, y: 402 }, goal: { x: -1, y: -1 }, path: [], facing: "down", sits: false, atDesk: false, faces: "down", walked: 0, walking: false }));
      w.person = person;
      if (fresh) Object.assign(w, { position: place.point, goal: place.point, path: [], walking: false, sits: place.sits, atDesk: place.atDesk, faces: place.faces, facing: place.faces });
      // I'm steering with the keys: moveMe did it.
      else if (person.id === this.me && this.keys.size) Object.assign(w, { goal: place.point, path: [], sits: false });
      else {
        if (!same(w.goal, place.point)) Object.assign(w, { goal: place.point, sits: place.sits, atDesk: place.atDesk, faces: place.faces, path: same(w.position, place.point) ? [] : path(w.position, place.point, true) });
        walk(w, SPEED * dt);
      }
      this.update(w, now, fresh);
    }
    for (const id of [...this.effects.keys()]) if (!here.has(id)) this.effects.delete(id);
    this.doThings(now);
    this.playOn(now, dt, fresh);
    this.light[3] = 1; // outdoors
    for (const room of INDOORS) {
      const on = (people.some((p) => p.room === room) && this.isOn(LAMP, room)) || (this.hoveredRoom === room && room !== this.myRoom);
      this.light[room] = fresh ? +on : clamp(this.light[room] + (on ? dt : -dt) * 2.5, 0, 1);
    }
  }

  /** An arrow key goes down or up. */
  key(d: Facing, down: boolean) {
    if (down) { this.keys.add(d); return; }
    // Letting go at the end of the pier: back into the boat.
    if (this.keys.delete(d) && !this.keys.size && this.myRoom === 0) this.myTarget = undefined;
  }

  /** Walks me with the keys. Crossing a doorway joins that room; the end of the pier leaves mine. */
  private moveMe(dt: number) {
    const w = this.mine, k = this.keys;
    if (!w || !k.size) return;
    const dx = +k.has("right") - +k.has("left"), dy = +k.has("down") - +k.has("up");
    w.walking = dx !== 0 || dy !== 0;
    if (!w.walking) return;
    // Getting up from a chair: step to the nearest bit of floor first.
    if (!isOpen(w.position)) w.position = w.person.room === 0 ? { x: 390, y: 406 } : nearestOpen(w.position) ?? w.position;
    const d = (KEY_SPEED * dt) / Math.hypot(dx, dy);
    w.facing = facingOf(dx, dy);
    // Round the furniture, unless I'm already in the middle of it.
    const may = isFree(w.position) ? isFree : isOpen;
    // Sliding along walls: try each direction on its own.
    const sideways = { x: w.position.x + dx * d, y: w.position.y };
    if (may(sideways)) w.position = sideways;
    const along = { x: w.position.x, y: w.position.y + dy * d };
    if (may(along)) w.position = along;
    w.walked += KEY_SPEED * dt;
    w.path = [];
    w.sits = false;
    this.walkMe(w.position);
    const zone = roomAt(w.position);
    if (zone !== undefined && zone !== w.person.room) { w.person.room = zone; this.goTo(zone); }
  }
  private goTo(room: number) {
    this.pending = { room, until: this.lastStep + 1.5 };
    this.go(room);
  }
  private walkMe(spot: P) { this.intent = undefined; this.myTarget = spot; this.myLie = false; }

  /** A click: walk there, and join the room it's in (the boat means leaving mine). */
  click(p: P) {
    // A click beside what I'm zoomed in on only zooms out again, and doesn't spoil a game.
    if (this.screen) { if (!this.busyPlaying) this.closeScreen(); return; }
    const w = this.mine;
    if (!w) return;
    const thing = this.thingAt(p);
    // Things in a room I'm not in do nothing: they mustn't join its call.
    if (thing) { if (this.zoneOf(thing) === w.person.room) this.use(thing); return; }
    this.intent = this.prompt = this.pets.plan = undefined;
    const zone = clickedRoom(p), others = this.others;
    // A free chair near the click wins; people click the seated character's middle.
    const chair = spots(zone).filter((s) => s.sits).map((s) => ({ at: s.point, d: Math.hypot(s.point.x - p.x, s.point.y - 6 - p.y) }))
      .filter((c) => c.d < 14 && !others.some((o) => near(o, c.at) < 1.5)).sort((a, b) => a.d - b.d)[0]?.at;
    let floor = nearestOpen(p, 16, true);
    if (floor && roomAt(floor) !== zone) floor = undefined;
    if (zone === w.person.room) {
      if (!chair && floor && this.holding) this.kick(floor);
      else if (chair ?? floor) { this.myTarget = chair ?? floor; this.myLie = false; }
    } else { this.myTarget = chair ?? floor; this.myLie = false; this.goTo(zone); }
  }

  // ---------------------------------------------------------------- things to do

  /** Where the pointer is on the floor plan; undefined when it's off it. */
  hover(p?: P) {
    if (this.screen) p = undefined;
    this.hoveredThing = p && this.thingAt(p);
    this.hoveredRoom = p && !this.hoveredThing ? clickedRoom(p) : undefined;
  }
  isHovered(t: Thing) { return sameThing(this.hoveredThing, t); }

  zoneOf(t: Thing): number {
    switch (t.k) {
      case "person": case "snowball": return this.walkers.get(t.id!)?.person.room ?? 0;
      case "arcade": return 2;
      case "bed": case "seat": case "sofa": return 3;
      case "pet": return this.pets.zone(t.pet!);
      case "relax": return t.act === "fish" && this.myRoom === 0 ? 0 : 3; // there's fishing from the boat too
      default: return t.n ?? 0;
    }
  }
  /** Whoever has a ball, if they're really in its room. */
  holderOf(b: Ball) {
    const w = b.holder ? this.walkers.get(b.holder) : undefined;
    return w?.person.room === b.zone ? w : undefined;
  }
  ballPlace(b: Ball, t: number): BallPlace {
    const h = this.holderOf(b), w = h && this.staged(h, t);
    return placeBall(b, t, w && { x: w.position.x + 9, y: w.position.y + (seated(w) ? 5 : 0) });
  }

  thingAt(p: P): Thing | undefined {
    const t = this.lastStep;
    for (const b of this.balls.slice(1)) if (b.holder !== this.me || !this.holderOf(b)) {
      const at = this.ballPlace(b, t);
      if (Math.hypot(at.ground.x - p.x, at.ground.y - at.height - 5 - p.y) < 9) return { k: "ball", n: b.zone };
    }
    if (this.holding) {
      const w = [...this.walkers.values()].filter((o) => o.person.id !== this.me && o.person.room === this.myRoom && Math.abs(o.position.x - p.x) < 11 && p.y < o.position.y + 6 && p.y > o.position.y - 32)
        .sort((a, b) => Math.abs(a.position.x - p.x) - Math.abs(b.position.x - p.x))[0];
      if (w) return { k: "person", id: w.person.id };
    }
    const more = this.playThingAt(p);
    if (more) return more;
    const snack = snackAt(p);
    if (snack) return { k: "snack", n: snack.room, snack: snack.snack };
    const zone = drinksAt(p);
    if (zone !== undefined) return { k: "drink", n: zone };
    const coffee = coffeeAt(p);
    if (coffee !== undefined) return { k: "coffee", n: coffee };
    if (CHRISTMAS) {
      const w = [...this.walkers.values()].filter((o) => o.person.id !== this.me && o.person.room === this.myRoom).map((o) => this.staged(o, t))
        .filter((o) => Math.abs(o.position.x - p.x) < 9 && p.y < o.position.y + 2 && p.y > o.position.y - 30).sort((a, b) => Math.abs(a.position.x - p.x) - Math.abs(b.position.x - p.x))[0];
      if (w) return { k: "snowball", id: w.person.id };
    }
    const others = this.others, vacant = (s: P) => !others.some((o) => near(o, s) < 1.5);
    if (isBed(p)) return vacant(BED) ? { k: "bed" } : undefined;
    const sofa = sofaAt(p);
    if (sofa === undefined) return undefined;
    const all = spots(3), seat = [0, 1, 2].map((i) => sofa * 3 + i).filter((i) => vacant(all[i].point)).sort((a, b) => Math.abs(all[a].point.x - p.x) - Math.abs(all[b].point.x - p.x))[0];
    return seat === undefined ? undefined : { k: "seat", n: seat };
  }
  private playThingAt(p: P): Thing | undefined {
    const on = (x: number, y: number, w: number, h: number) => isIn({ x, y, w, h }, p);
    const pet = this.pets.at(p);
    if (pet) return { k: "pet", pet };
    const act = actAt(p, this.myRoom);
    if (act) return { k: "relax", act };
    if (on(350, 294, 26, 37)) return { k: "music", n: 3 };
    const game = gameAt(p);
    if (game) return { k: "game", game, n: gameRoom(game) };
    const tree = treeAt(p);
    if (tree) return { k: "tree", n: tree };
    for (const n of INDOORS) {
      const x = left(n), b = boardAt(n);
      if (n === 1 && on(x + 76, 37, 28, 32)) return { k: "hoop", n };
      if (n === 2 && on(x + 74, 57, 40, 41)) return { k: "arcade" };
      if (on(x, 50, 15, 45)) return { k: "lamp", n };
      if (on(x + 255, 50, 18, 45)) return { k: "fan", n };
      if (on(mirrorBallX(n) - 6, 0, 12, 36)) return { k: "party", n };
      if (on(b.x - 3, b.y - 3, b.w + 6, b.h + 6)) return { k: "board", n };
    }
    return undefined;
  }

  private use(thing: Thing) {
    const w = this.mine, n = thing.n ?? 0;
    if (!w) return;
    this.intent = this.prompt = this.pets.plan = undefined;
    const others = this.others, walkTo = (spot: P) => { this.walkMe(spot); this.intent = { thing, spot }; };
    const vacant = (all: P[]) => all.find((s) => !others.some((o) => near(o, s) < 6));
    switch (thing.k) {
      case "drink": case "coffee": case "snack": return walkTo(vacant(drinkSpots(n)) ?? drinkSpots(n)[0]);
      case "tree": return walkTo(vacant(treeSpots(n)) ?? treeSpots(n)[0]);
      case "game": { const all = gameSpots(thing.game!); return walkTo(vacant(all) ?? all[all.length - 1]); }
      case "snowball": return this.throwSnow(thing.id!);
      case "ball": return this.chase(n);
      case "person": {
        const to = this.walkers.get(thing.id!);
        if (!to) return;
        this.moveBall(w.person.room, { holder: to.person.id, from: w.position, rest: isOpen(to.position) ? to.position : ballHome(w.person.room) });
        return sounds.toss();
      }
      case "lamp": return this.toggle(LAMP, n);
      case "party": return this.toggle(PARTY, n);
      case "fan": return this.toggle(FAN, n);
      case "hoop": return this.holding ? this.shoot(w.position, n) : this.chase(n);
      case "pet": return this.meetPet(thing.pet!);
      case "relax": return this.start(thing.act!);
      case "board": return this.open({ k: "board", room: n });
      case "music": this.prompt = { k: "music" }; return;
      case "arcade": return walkTo({ x: ARCADE_SPOT.x + (others.some((o) => near(o, ARCADE_SPOT) < 6) ? 14 : 0), y: ARCADE_SPOT.y });
      case "seat": case "bed": {
        const spot = thing.k === "seat" ? spots(3)[n].point : BED;
        // Clicking where I already lie sits me up; the hammock is only for lying in.
        this.myLie = !(seated(w) && same(w.goal, spot) && this.myLie && thing.k !== "bed");
        this.myTarget = spot;
      }
    }
  }

  /** Picks up the ball if it's within reach, or walks to it. */
  private chase(zone: number) {
    const w = this.mine;
    if (!w) return;
    const at = this.ballPlace(this.balls[zone], this.lastStep);
    if (!at.moving && near(at.ground, w.position) < 26) {
      this.intent = undefined;
      this.moveBall(zone, { holder: this.me, from: at.ground, rest: isOpen(w.position) ? w.position : this.balls[zone].rest });
      sounds.bounce(0.5);
      return;
    }
    const spot = nearestOpen(at.ground);
    if (spot) { this.walkMe(spot); this.intent = { thing: { k: "ball", n: zone }, spot }; }
  }
  private kick(to: P) {
    const w = this.mine!, land = this.lastStep + airTime(w.position, to);
    this.moveBall(w.person.room, { from: w.position, rest: to });
    sounds.toss();
    for (const [after, strength] of [[0, 1], [0.36, 0.5], [0.58, 0.2]]) this.due.push({ at: land + after, play: () => sounds.bounce(strength) });
  }
  /** I moved a ball: show it, and tell the team. */
  private moveBall(zone: number, to: { holder?: string; from: P; rest: P; still?: boolean; shot?: number }) {
    if (!this.me) return;
    const b = this.balls[zone];
    Object.assign(b, { n: b.n + 1, by: this.me, holder: to.holder, from: to.from, rest: to.rest, shot: to.shot, start: to.still ? undefined : this.lastStep });
    this.send(this.shared.ballSignal(b, this.me, !!to.still));
    this.noteHolding();
  }
  receive(s: OfficeSignal) {
    this.shared.receive(s);
    if (s.kind === "ball") this.noteHolding();
    if (s.kind === "snow" && s.holder) this.snow.add(s.from, s.holder, 0.2);
  }
  private noteHolding() { this.holding = !!this.me && this.balls.some((b) => b.holder === this.me && b.zone === this.myRoom); }

  react(kind: Reaction) {
    if (!this.me) return;
    this.reaction = kind;
    this.reactionCount++;
    this.reactionUntil = this.clock + REACTION_SECONDS;
    if (kind === "five") { if (this.mine && this.fivePartner(this.mine)) this.due.push({ at: this.lastStep + 0.2, play: sounds.clap }); }
    else if (kind !== "wave") sounds.pop();
  }
  /** Who gets the other half of someone's high-five: the nearest person beside them. */
  fivePartner(w: Walker): Walker | undefined {
    const d = (o: Walker) => near(o.position, w.position);
    return [...this.walkers.values()].filter((o) => o.person.id !== w.person.id && o.person.room === w.person.room && !o.walking && d(o) < 38)
      .sort((a, b) => d(a) - d(b) || (before(a.person.id, b.person.id) ? -1 : 1))[0];
  }
  /** The reaction someone is showing now, and for how long they have been. */
  showing(id: string, t: number): { kind: Reaction; age: number } | undefined {
    const e = this.effects.get(id);
    return e?.react && t - e.reactSince < REACTION_SECONDS ? { kind: e.react, age: Math.max(0, t - e.reactSince) } : undefined;
  }

  /** Notes when someone's cup, reaction or activity starts. */
  private update(w: Walker, t: number, fresh: boolean) {
    const p = w.person;
    let e = this.effects.get(p.id);
    if (!e) this.effects.set(p.id, (e = noEffect()));
    if (p.drink !== e.drink) {
      e.drink = p.drink;
      e.drinkSince = fresh ? t - 2 : t;
      if (!fresh && e.drink && atDrinks(w.position, p.room)) w.facing = "left";
    }
    const react = isReaction(p.react) ? p.react : undefined;
    if (react !== e.react || (p.reactN ?? 0) !== e.reactN) { e.react = react; e.reactN = p.reactN ?? 0; e.reactSince = t; }
    const act = isActivity(p.act) && !w.walking && !w.path.length
      && (p.room === 0 ? p.act === "fish" && w.sits : p.room === 3 && ACT_SPOTS[p.act].some((s) => near(s, w.position) < 2)) ? p.act : undefined;
    if (act !== e.act) {
      if (e.act) e.left = { at: t, by: offset(e.act, Math.max(0, ACT_SPOTS[e.act].findIndex((s) => near(s, w.position) < 14)), t) };
      e.act = act;
      e.actSince = fresh ? t - 10 : t;
    }
    if (p.item !== e.item || (p.itemN ?? 0) !== e.itemN) { e.item = p.item; e.itemN = p.itemN ?? 0; e.itemSince = t; }
  }

  /** Each step: what I walked over to do, balls that lost their holder, and my sounds. */
  private doThings(t: number) {
    for (const b of this.balls) { const w = this.holderOf(b); if (w && isOpen(w.position) && roomAt(w.position) === b.zone) b.rest = w.position; }
    const w = this.mine;
    if (!w) return;
    this.relaxOn(t, w);
    // I left with it: it stays behind where I last stood.
    for (const b of this.balls) if (b.holder === this.me && b.zone !== w.person.room) this.moveBall(b.zone, { from: b.rest, rest: b.rest, still: true });
    this.noteHolding();
    if (this.intent) {
      const { thing, spot } = this.intent;
      if (!this.myTarget || !same(this.myTarget, spot) || this.zoneOf(thing) !== w.person.room) this.intent = undefined;
      else if (!w.path.length && near(w.position, spot) < 2) {
        this.intent = undefined;
        if (thing.k === "drink") {
          this.drinkKind = thing.n === 3 ? "coffee" : "water";
          this.drinkUntil = t + DRINK_SECONDS;
          this.effects.get(this.me)!.drink = undefined; // a refill starts again
          sounds.pour();
        } else if (thing.k === "coffee") {
          this.drinkKind = COFFEE;
          this.drinkUntil = t + DRINK_SECONDS;
          this.effects.get(this.me)!.drink = undefined;
          sounds.brew();
        } else if (thing.k === "snack") {
          this.drinkKind = thing.snack;
          this.drinkUntil = t + DRINK_SECONDS;
          this.effects.get(this.me)!.drink = undefined;
          sounds.rustle();
        } else if (thing.k === "ball") this.chase(thing.n!);
        else if (thing.k === "game") this.open({ k: "game", game: thing.game!, room: thing.n! });
        else if (thing.k === "tree") this.prompt = { k: "tree", room: thing.n! };
        else if (thing.k === "arcade") {
          if (this.run.phase === "over") this.run = new RooftopRun();
          this.open({ k: "arcade" });
        }
      }
    }
    const e = this.effects.get(this.me), sipping = !!e?.drink && sips(t - e.drinkSince);
    if (sipping && !this.wasSipping) { if (isSnack(e!.drink)) sounds.nibble(); else sounds.sip(); }
    this.wasSipping = sipping;
    const due = this.due.filter((d) => d.at <= t);
    this.due = this.due.filter((d) => d.at > t);
    due.forEach((d) => d.play());
  }

  /** Lying down, not just sitting: flat in the hammock, or dozing in a deck chair. */
  lies(w: Walker): "flat" | "dozing" | undefined {
    if (!w.person.lie || !seated(w) || w.atDesk) return undefined;
    return same(w.goal, BED) ? "flat" : w.person.room === 3 ? "dozing" : undefined;
  }

  // ---------------------------------------------------------------- what everyone shares

  change(key: string, v: number[], who?: string) {
    if (!this.me) return;
    const record = { key, n: (this.shared.records.get(key)?.n ?? 0) + 1, by: this.me, v, who };
    this.shared.keep(record, false);
    this.send({ kind: "set", from: this.me, record });
  }
  private value(key: string) { return this.shared.records.get(key)?.v; }
  say(text: string, seconds = 4) { this.note = text; this.noteUntil = this.clock + seconds; }

  isOn(s: Switch, room: number) { const v = this.value(`light${room}`); return v ? v[s] > 0.5 : s === LAMP; }
  toggle(s: Switch, room: number) {
    const v = ([LAMP, PARTY, FAN] as Switch[]).map((k) => +this.isOn(k, room));
    v[s] = 1 - v[s];
    this.change(`light${room}`, v);
    sounds.click();
  }

  tuneIn(zone: number) { const v = this.value(`music${zone}`); return { tune: v?.[0] ?? 0, started: v?.[1] ?? 0 }; }
  /** Puts a tune on for everyone where I am; 0 stops it. */
  putOn(tune: number) { this.change(`music${this.myRoom}`, [tune, Math.round(this.clock)]); sounds.click(); }
  muteMusic(on: boolean) { this.musicMuted = on; localStorage.setItem("officeMusicMuted", on ? "1" : "0"); }

  private get today() { return Math.floor(this.clock / 86_400); }
  hoopScore(room: number) { const v = this.value(`hoop${room}`); return v && v[1] === this.today ? v[0] : 0; }
  static chance(from: P, room: number) { return clamp(1 - near(from, hoopAt(room)) / 260, 0.2, 0.92); }
  private shoot(from: P, room: number) {
    const h = hoopAt(room), points = near(from, h) > 100 ? 3 : 2, scores = this.random() < OfficeStore.chance(from, room), aside = (this.random() - 0.5) * 2;
    const miss = { x: h.x + aside * 9, y: h.y + 28 + this.random() * 60 };
    const rest = nearestOpen(scores ? { x: h.x + aside * 5, y: h.y + 4 } : miss);
    this.moveBall(room, { from, rest: rest && roomAt(rest) === room ? rest : ballHome(room), shot: +scores });
    sounds.toss();
    const land = this.lastStep + shotTime(from, room), floor = land + (scores ? 0.36 : 0.55);
    this.due.push({ at: land, play: () => {
      if (!scores) { sounds.rim(); return this.say("Off the rim!"); }
      sounds.swish(); sounds.cheer();
      this.change(`hoop${room}`, [this.hoopScore(room) + points, this.today]);
      this.say(`Basket! +${points} for Room ${room}`);
    } }, { at: floor, play: () => sounds.bounce(0.8) }, { at: floor + 0.36, play: () => sounds.bounce(0.4) });
  }
  /** How long ago the last basket went in in a room, while people are still cheering. */
  cheer(room: number, t: number): number | undefined {
    const b = this.balls[room];
    if (room === 0 || b.shot !== 1 || b.start === undefined) return undefined;
    const age = t - b.start - shotTime(b.from, room);
    return age > 0 && age < 2 ? age : undefined;
  }

  // ---------------------------------------------------------------- the animals

  private meetPet(kind: PetKind) {
    const spot = this.pets.meet(kind, this.mine!);
    this.prompt = { k: "pet", pet: kind };
    if (spot) this.walkMe(spot);
  }
  /** 1 to pet it, 2 to feed it: as soon as I'm there. */
  carePet(kind: PetKind, act: number) { this.pets.plan = { kind, act }; this.prompt = undefined; }
  callPet(kind: PetKind) { if (!this.me) return; this.prompt = undefined; this.pets.call(kind); }

  // ---------------------------------------------------------------- Christmas

  ornaments(room: number) { return this.value(`tree${room}`)?.slice(1) ?? []; }
  /** Hangs ornament 1 to 5 in the next place on the tree I'm at. */
  hang(kind: number) {
    const at = this.prompt;
    if (at?.k !== "tree" || at.room !== this.myRoom) return;
    const v = [...(this.value(`tree${at.room}`) ?? new Array<number>(ORNAMENT_PLACES + 1).fill(0))], next = v[0];
    v[next + 1] = kind;
    v[0] = (next + 1) % ORNAMENT_PLACES;
    this.change(`tree${at.room}`, v);
    sounds.jingle();
  }
  get myGift(): GiftOfDay | undefined { return this.gift?.day === this.today ? this.gift : undefined; }
  /** What teammates see on me. */
  get myWear(): Gift | undefined {
    const g = this.myGift;
    return CHRISTMAS && g?.worn && (g.kind !== "cookie" || this.clock - g.since < COOKIE_SECONDS) ? g.kind : undefined;
  }
  openGift() {
    if (this.myGift) return;
    const all = Object.keys(GIFTS) as Gift[], kind = all[Math.min(all.length - 1, Math.trunc(this.random() * all.length))];
    this.gift = { day: this.today, kind, worn: true, since: this.clock };
    saveGift(this.gift);
    sounds.jingle(); sounds.cheer();
    this.say(`You got ${GIFTS[kind].title}! ${kind === "cookie" ? "Yum" : "It's yours for today"}`, 6);
  }
  wearGift(on: boolean) {
    if (!this.gift) return;
    this.gift.worn = on;
    saveGift(this.gift);
    sounds.click();
  }
  private throwSnow(id: string) {
    if (!this.me || !this.snow.add(this.me, id, 0.35)) return;
    this.send({ kind: "snow", from: this.me, holder: id });
    sounds.toss();
  }

  private playOn(t: number, dt: number, fresh: boolean) {
    this.pets.step(t, dt, fresh);
    this.snow.step(t);
    const on = this.myRoom === 3 ? this.tuneIn(3) : { tune: 0, started: 0 }, talking = this.myRoom > 0 && this.anyone((w) => w.person.room === this.myRoom && !!w.person.talking);
    this.music.play(this.musicMuted || !soundsOn() || !this.me ? 0 : on.tune, on.started, t, talking, dt);
    for (const room of INDOORS) {
      const lit = this.isOn(PARTY, room) && this.anyone((w) => w.person.room === room);
      this.party[room] = fresh ? +lit : clamp(this.party[room] + (lit ? dt : -dt) * 2, 0, 1);
    }
    if (this.note && t > this.noteUntil) this.note = undefined;
    const w = this.mine;
    if (!w) return;
    // Whoever or whatever the bar or the screen is about has gone elsewhere.
    const at = this.prompt, open = this.screen;
    if (at && (at.k === "pet" ? this.pets.zone(at.pet) : at.k === "music" ? 3 : at.room) !== w.person.room) this.prompt = undefined;
    if (open && (open.k === "arcade" ? 2 : open.room) !== w.person.room) this.closeScreen();
    // A seat is only mine while the board is open.
    if (!this.atGame("four")) this.leaveFour();
    this.pets.carryOut(w);
  }

  // ---------------------------------------------------------------- taking it easy

  start(act: Activity) {
    const d = this.doing;
    if (!this.me) return;
    if (d?.act === act) {
      // Already at it: clicking the thing itself carries on.
      if (act === "castle") this.build(); else if (act === "swim") this.splash(); else if (act === "skate") this.spin(); else if (act === "fish") this.pull();
      else if (d.item === "toast") this.eat(); else if (!d.item) this.toast();
      return;
    }
    if (this.myRoom === 0) { // over the side, from where I sit
      const w = this.mine;
      if (act !== "fish" || !w || !seated(w)) return;
      this.walkMe(w.goal);
      this.doing = { act, spot: w.goal, arrived: false, itemN: 0, itemSince: 0, biteAt: 0 };
      return;
    }
    const spot = this.freeSpot(act);
    if (!spot) return this.say("It's full: someone has to leave first");
    this.walkMe(spot);
    this.doing = { act, spot, arrived: false, itemN: 0, itemSince: 0, biteAt: 0 };
  }
  private freeSpot(act: Activity) { const others = this.others; return ACT_SPOTS[act].find((s) => !others.some((o) => near(o, s) < 6)); }
  stopDoing() {
    const d = this.doing;
    if (!d) return;
    this.doing = undefined;
    if (this.myRoom !== 3) return;
    const away = nearestOpen(d.act === "castle" ? { x: d.spot.x + (d.spot.x < CASTLE.x ? -14 : 14), y: 306 } : d.act === "fire" ? { x: d.spot.x, y: 354 } : d.act === "skate" ? { x: d.spot.x < RINK.x ? 206 : 354, y: 340 } : { x: d.act === "fish" ? PIER_MIDDLE : d.spot.x, y: 350 });
    if (away) this.walkMe(away);
  }
  private hold(item?: string) { if (this.doing) { this.doing.item = item; this.doing.itemN++; this.doing.itemSince = this.clock; } }
  private get held() { return this.clock - (this.doing?.itemSince ?? 0); }
  private at(act: Activity) { return this.doing?.act === act && this.doing.arrived; }

  toast() { if (this.at("fire")) { this.hold("toast"); sounds.click(); } }
  eat() {
    if (this.doing?.item !== "toast") return;
    const how = browned(this.held);
    this.hold(`eat${how}`);
    sounds.munch();
    this.say(["Still pale: give it a little longer next time", "Perfectly golden!", "Burnt! Crunchy, though"][how]);
  }
  private cast() { this.hold("wait"); this.doing!.biteAt = this.clock + 3.5 + this.random() * 7; }
  pull() {
    if (!this.at("fish")) return;
    if (this.doing!.item === "bite") {
      const n = Math.min(7, Math.trunc(this.random() * 8));
      this.hold(`got${n}`);
      sounds.splash();
      this.say(`You caught ${CATCHES[n]}!`);
    } else if (this.doing!.item === "wait") { this.say("Too early: wait for the float to dip"); this.cast(); }
  }
  splash() { if (this.at("swim") && (this.doing!.item !== "splash" || this.held > 0.5)) { this.hold("splash"); sounds.splash(); } }
  /** A pirouette on the ice. */
  spin() { if (this.at("skate") && (this.doing!.item !== "spin" || this.held > SPIN)) { this.hold("spin"); sounds.glide(); } }
  build() {
    if (!this.at("castle") || (this.doing!.item === "build" && this.held <= 0.6)) return;
    const t = this.clock, now = this.castle(t);
    if (now.falling !== undefined) return;
    if (now.level >= CASTLE_TOP) return this.say("It's finished! Here comes the tide…");
    this.hold("build");
    this.change("castle", [now.level + 1, t]);
    if (now.level + 1 === CASTLE_TOP) { sounds.cheer(); this.say(`The ${castleName} is finished!`); } else sounds.pat();
  }
  /** How much of it stands, or how long it has been coming down. Left alone, the tide takes it bit by bit. */
  castle(t: number): { level: number; falling?: number } {
    const v = this.value("castle");
    if (!v) return { level: 0 };
    const level = v[0], age = Math.max(0, t - v[1]);
    if (level < CASTLE_TOP) return { level: Math.max(0, level - Math.trunc(age / CASTLE_FADES)) };
    const falling = age - CASTLE_STANDS;
    return falling < 0 ? { level } : falling < CASTLE_FALLS ? { level, falling } : { level: 0 };
  }

  /** Each step: have I arrived, did something bite, is the toast eaten. */
  private relaxOn(t: number, me: Walker) {
    const d = this.doing;
    if (!d) return;
    if (!this.myTarget || !same(this.myTarget, d.spot) || !(me.person.room === 3 || (me.person.room === 0 && d.act === "fish"))) { this.doing = undefined; return; }
    if (me.person.room === 0 && !same(me.goal, d.spot)) { this.doing = undefined; return; }
    // Two of us chose the same place at the same moment: the one with the larger id moves over.
    if (this.anyone((w) => w.person.id !== this.me && same(w.goal, d.spot) && before(w.person.id, this.me))) {
      const other = this.freeSpot(d.act);
      if (other) { this.walkMe(other); this.doing = { act: d.act, spot: other, arrived: false, itemN: d.itemN, itemSince: 0, biteAt: 0 }; }
      else { this.stopDoing(); this.say("It's full: someone has to leave first"); }
      return;
    }
    if (!d.arrived) {
      if (me.path.length || near(me.position, d.spot) >= 1) return;
      d.arrived = true;
      if (d.act === "fire") this.toast(); else if (d.act === "fish") this.cast(); else if (d.act === "castle") this.build(); else if (d.act === "skate") sounds.glide(); else this.splash();
      return;
    }
    if (d.item === "wait" && t > d.biteAt) { this.hold("bite"); sounds.pop(); }
    else if (d.item === "bite" && t > d.itemSince + 1.8) { this.say("It got away"); this.cast(); }
    else if (d.item?.startsWith("got") && t > d.itemSince + 3.6) this.cast();
    else if (d.item?.startsWith("eat") && t > d.itemSince + 4) this.hold();
  }

  /** Someone as they should be drawn: at the table, in the boat, in the water, on the pier, on a log. */
  staged(w: Walker, t: number): Walker {
    const playing = this.atTable(w);
    if (playing) return playing;
    if (w.person.room !== 0 || !seated(w)) return this.posed(w, t);
    // In the boat, up and down with it.
    return { ...w, position: { x: w.position.x, y: w.position.y + bobAt(t) }, facing: this.effects.get(w.person.id)?.act === "fish" ? (w.position.x < 500 ? "left" : "right") : w.facing };
  }
  private posed(w: Walker, t: number): Walker {
    const e = this.effects.get(w.person.id);
    if (!e) return w;
    const { x, y } = w.position;
    if (e.act) {
      const i = Math.max(0, ACT_SPOTS[e.act].findIndex((s) => near(s, w.position) < 2)), q = clamp((t - e.actSince) / 0.6, 0, 1), to = offset(e.act, i, t);
      const lift = e.act === "swim" && q < 1 ? 18 * 4 * q * (1 - q) : 0, inwards = (middle: number, l: Facing, r: Facing) => (x < middle ? l : r);
      if (e.act === "skate") {
        const age = e.item === "spin" ? t - e.itemSince : SPIN, turning = age >= 0 && age < SPIN;
        return {
          ...w, position: { x: x + to.x * q, y: y + to.y * q }, walking: !turning, walked: t * 8, // long strides
          facing: turning ? (["down", "right", "up", "left"] as Facing[])[Math.trunc(age * 11) % 4] : skater(i, t).goesRight ? "right" : "left",
        };
      }
      return {
        ...w, position: { x: x + to.x * q, y: y + to.y * q - lift }, sits: e.act === "fire" || w.sits,
        facing: e.act === "fire" ? (i > 1 ? "up" : inwards(FIREPLACE.x, "right", "left")) : e.act === "castle" ? inwards(CASTLE.x, "right", "left") : e.act === "fish" ? inwards(PIER_MIDDLE, "left", "right") : "down",
      };
    }
    const age = e.left ? t - e.left.at : -1, back = e.left ? 0.4 + Math.max(0, Math.hypot(e.left.by.x, e.left.by.y) - 50) / 150 : 0;
    if (!e.left || age < 0 || age >= back) return w;
    // Back up on the sand.
    return { ...w, position: { x: x + e.left.by.x * (1 - age / back), y: y + e.left.by.y * (1 - age / back) } };
  }
  isSwimming(id: string, t: number) { const e = this.effects.get(id); return e?.act === "swim" && t - e.actSince > 0.55; }
  /** Mostly for arms: busy building or splashing. */
  busyHands(id: string, t: number) {
    const e = this.effects.get(id), age = t - (e?.itemSince ?? 0);
    return !!e?.act && !!e.item && ((e.item === "build" && age < 0.5) || (e.item === "splash" && age < 0.7) || (e.item.startsWith("got") && age < 1.5));
  }

  // ---------------------------------------------------------------- the whiteboards

  private tell(board: BoardNote) { if (this.me) this.send({ kind: "board", from: this.me, board }); }
  /** The line I'm drawing: starts it, carries it on, and sends it in pieces. */
  draw(room: number, px: number, py: number, c: number): void {
    if (!this.me) return;
    const x = clamp(Math.trunc(px), 0, BW), y = clamp(Math.trunc(py), 0, BH), t = refNow(), b = this.shared.boards[room], pen = this.line, line = pen?.room === room ? b.lines.get(pen.id) : undefined;
    if (!pen || !line) {
      if (b.lines.size >= MOST_LINES) return this.say("The board is full: rub something out first");
      const fresh: BoardLine = { id: crypto.randomUUID().toUpperCase(), by: this.me, n: Math.max(0, ...[...b.lines.values()].map((l) => l.n)) + 1, c, p: [x, y] };
      b.add(fresh);
      this.line = { room, id: fresh.id, sent: 2, sentAt: t };
      return this.tell({ room, wipes: b.wipes, lines: [fresh] });
    }
    const p = line.p, by = this.me;
    if (Math.hypot(p[p.length - 2] - x, p[p.length - 1] - y) < 4) return;
    b.add({ id: pen.id, by, n: line.n, c, p: [x, y], at: p.length });
    if (p.length / 2 + 1 >= MOST_POINTS) {
      // Long lines go on as a new one from the same spot.
      this.endLine();
      return this.draw(room, x, y, c);
    }
    if (t - pen.sentAt > 0.12) {
      const all = b.lines.get(pen.id)!.p;
      this.tell({ room, wipes: b.wipes, lines: [{ id: pen.id, by, n: line.n, c, p: all.slice(pen.sent), at: pen.sent }] });
      pen.sent = all.length;
      pen.sentAt = t;
    }
  }
  /** Pen up: sends the whole line once more, in case a piece got lost. */
  endLine() {
    const pen = this.line;
    if (!pen) return;
    this.line = undefined;
    const b = this.shared.boards[pen.room], line = b.lines.get(pen.id);
    if (line && line.p.length > 2) this.tell({ room: pen.room, wipes: b.wipes, lines: [line] });
  }
  rub(room: number, x: number, y: number) {
    const b = this.shared.boards[room], ids = b.touched(x, y);
    if (!this.me || !ids.length) return;
    b.rub(ids, this.me);
    this.tell({ room, wipes: b.wipes, rubbed: ids });
  }
  wipe(room: number) {
    if (!this.me) return;
    this.line = undefined;
    const b = this.shared.boards[room];
    b.follow(b.wipes + 1, this.me);
    this.tell({ room, wipes: b.wipes, wipedBy: this.me });
  }
  open(screen: Screen) {
    this.leave();
    this.screen = screen;
    this.hoveredThing = this.hoveredRoom = undefined;
    this.camera.go(screen, this.clock, calm());
  }
  /** Closing a game also gives up my side of the table. */
  closeScreen() {
    if (!this.screen) return;
    this.leave();
    this.camera.go(undefined, this.clock, calm());
  }
  private leave() {
    const was = this.screen;
    if (!was) return;
    this.endLine();
    this.run.release();
    this.screen = undefined;
    if (was.k === "game" && was.game === "four") this.leaveFour();
    if (was.k === "game" && was.game === "tableTennis" && isPlayer()) pongLeave();
  }
  atGame(game: Game) { return this.screen?.k === "game" && this.screen.game === game; }
  get playingGame() { return (this.atGame("tableTennis") && isPlayer()) || (this.atGame("four") && this.myFourSide !== undefined); }
  /** In the middle of something a stray click or key mustn't end. */
  get busyPlaying() { return this.playingGame || (this.screen?.k === "arcade" && this.run.phase === "running"); }

  /** Close up, the thing I'm at is drawn in detail, so its small self and whoever would stand in front of it are left out. */
  closeUp(t = this.clock): Screen | undefined { return this.camera.near(t) > 0.99 ? this.camera.on : undefined; }
  inTheWay(w: Walker, t: number) { return this.closeUp(t)?.k === "arcade" && w.person.room === 2 && atArcade(w.position); }
  /** The others in my room who are talking or have a hand up; three at most. */
  get heardNow(): { name: string; hand: boolean }[] {
    const here = [...this.walkers.values()].map((w) => w.person).filter((p) => p.room === this.myRoom && p.room > 0 && p.id !== this.me).sort((a, b) => (a.name < b.name ? -1 : 1));
    return [...here.filter((p) => p.hand).map((p) => ({ name: p.name, hand: true })), ...here.filter((p) => p.talking && !p.hand).map((p) => ({ name: p.name, hand: false }))].slice(0, 3);
  }

  /** A key while I'm zoomed in; false if it means nothing here. */
  zoomKey(code: string, down: boolean, again: boolean, walk?: Facing): boolean {
    const s = this.screen;
    if (!s) return false;
    if (code === "Escape") { if (down) this.closeScreen(); return true; }
    if (s.k === "arcade" && ["Space", "ArrowUp", "KeyW"].includes(code)) {
      if (!down) this.run.release(); else if (!again) this.arcadePress();
      return true;
    }
    if (this.atGame("coin") && code === "Space") { if (down && !again) flipCoin(); return true; }
    if (this.atGame("tableTennis") && code === "Space") { if (down && !again) pongSwing(); return true; }
    if (!walk) return false;
    if (down) {
      // Walking off, unless that would spoil a game.
      if (this.busyPlaying) return true;
      this.closeScreen();
    }
    this.key(walk, down);
    return true;
  }

  // ---------------------------------------------------------------- four in a row

  get four() { return FourGame.read(this.value("four") ?? [0]) ?? new FourGame(); }
  /** Who sits on a side: they have to be in the room. */
  fourSeat(side: number) {
    const who = this.shared.records.get(side === 0 ? "fourA" : "fourB")?.who;
    return who && this.walkers.get(who)?.person.room === 2 ? who : undefined;
  }
  get myFourSide() { return this.me ? [0, 1].find((s) => this.fourSeat(s) === this.me) : undefined; }
  sitAtFour() {
    const side = [0, 1].find((s) => !this.fourSeat(s)), g = this.four;
    if (!this.me || this.myRoom !== 2 || this.myFourSide !== undefined || side === undefined) return;
    // A game nobody is playing, or a finished one, makes room for a new one.
    if (g.over || (!this.fourSeat(1 - side) && g.moves.length)) this.newFour();
    this.change(side === 0 ? "fourA" : "fourB", [1], this.me);
  }
  leaveFour() { for (const key of ["fourA", "fourB"]) if (this.me && this.shared.records.get(key)?.who === this.me) this.change(key, [0]); }
  newFour() { this.change("four", [1 - this.four.starter]); }
  dropFour(column: number) {
    const g = this.four, side = this.myFourSide;
    if (side !== undefined && g.turn === side && this.fourSeat(1 - side) && g.drop(column)) this.change("four", g.shared);
  }
  /** The board changed, by me or a teammate. */
  private fourMoved() {
    this.fourSince = this.clock;
    const g = this.four;
    if (!this.atGame("four") || !g.moves.length) return;
    this.due.push({ at: this.fourSince + 0.3, play: sounds.click });
    if (g.winner !== undefined) this.due.push({ at: this.fourSince + 0.5, play: sounds.cheer });
  }

  // ---------------------------------------------------------------- darts

  throwDart(x: number, y: number) {
    const t = this.clock, last = this.darts[this.darts.length - 1], full = this.darts.length === 3;
    if (last && t - last.at < (full ? 1.2 : 0.45)) return;
    if (full) { this.darts = []; this.beatDarts = false; return; }
    this.darts.push({ x, y, at: t });
    sounds.toss();
    this.due.push({ at: t + DART_FLIGHT, play: sounds.thud });
    if (this.darts.length < 3) return;
    this.beatDarts = this.keepBest("darts", dartTotal(this.darts));
    if (this.beatDarts) this.due.push({ at: t + 0.5, play: sounds.cheer });
  }

  // ---------------------------------------------------------------- the coin and table tennis

  /** A teammate flipped the coin. The view never jumps by itself: in Room 1 a note offers to watch,
   *  and everyone who isn't at the coin is told how it landed. */
  showFlip(name: string, heads: boolean) {
    if (this.myRoom === 1 && !this.atGame("coin")) this.coinInvite = name;
    setTimeout(() => {
      this.coinInvite = undefined;
      if (!this.atGame("coin")) this.say(`${name} flipped: ${heads ? "Heads" : "Tails"}`);
    }, FLIP_SECONDS * 1000);
  }
  watchFlip() {
    this.coinInvite = this.prompt = undefined;
    if (this.myRoom === 1) this.open({ k: "game", game: "coin", room: 1 });
  }

  /** Someone playing table tennis, at their end of the table; undefined if they aren't. */
  atTable(w: Walker): Walker | undefined {
    const id = w.person.id;
    if (this.myRoom !== 2 || w.person.room !== 2 || w.path.length || !pong.a || !pong.b || (id !== pong.a && id !== pong.b)) return undefined;
    const isA = id === pong.a, near = isA !== isSideB();
    return { ...w, position: feetAt(isA ? pong.posA : pong.posB, near, isSideB()), sits: false, walking: false, facing: near ? "up" : "down" };
  }
  plays(id: string) { const w = this.walkers.get(id); return w ? !!this.atTable(w) : id === CPU; }
  /** The computer, while it plays someone here. */
  computerPlayer(): Walker | undefined {
    if (!vsComputer()) return undefined;
    return this.atTable({ person: { id: CPU, name: "Computer", shirt: 0xc3c9d6, room: 2 } as Person, position: { x: 0, y: 0 }, goal: { x: 0, y: 0 }, path: [], facing: "down", sits: false, atDesk: false, faces: "down", walked: 0, walking: false });
  }

  // ---------------------------------------------------------------- the arcade machine

  /** The team's best, and whose it is. */
  get arcadeBest() { return this.best("arcade"); }
  best(key: string): { score: number; name?: string } | undefined {
    const r = this.shared.records.get(key);
    return r && { score: r.v[0], name: r.who === this.me ? "you" : r.who && this.walkers.get(r.who)?.person.name };
  }
  get someoneAtArcade() { return this.anyone((w) => w.person.room === 2 && !w.walking && atArcade(w.position)); }
  arcadePress() {
    if (this.run.phase === "over") {
      // Not at once: the click that lost the game mustn't start the next.
      if (refNow() - this.runEnded <= 0.6) return;
      this.run = new RooftopRun();
    }
    this.run.press();
  }
  arcadeStep(t: number) {
    this.run.step(clamp(t - this.runStep, 0, 0.1));
    this.runStep = t;
    for (const e of this.run.events.splice(0)) {
      if (e === "jump") sounds.hop(); else if (e === "star") sounds.star();
      else if (e === "crash") { sounds.rim(); this.runEnded = t; this.arcadeScore(this.run.score); }
    }
  }
  arcadeScore(score: number) {
    this.beatBest = this.keepBest("arcade", score);
    if (this.beatBest) sounds.cheer();
  }
  /** A finished game: kept if it's the team's best. The score is also the count, so the highest always wins. */
  private keepBest(key: string, score: number) {
    if (!this.me || score <= (this.best(key)?.score ?? 0)) return false;
    const record = { key, n: score, by: this.me, v: [score], who: this.me };
    this.shared.keep(record, false);
    this.send({ kind: "set", from: this.me, record });
    return true;
  }

  // ---------------------------------------------------------------- the line under the picture

  get caption(): string {
    const mine = this.myRoom, thing = this.hoveredThing;
    if (this.note) return this.note;
    const open = this.screen;
    if (open?.k === "board") return "Drag to draw · Esc zooms out";
    if (open?.k === "arcade") return "Space or click to jump, hold to go higher · Esc zooms out";
    if (open) return open.game === "tableTennis" && this.playingGame ? "Move the mouse and click to hit · Esc leaves the game" : open.game === "coin" ? "Click the coin or press space to flip · Esc zooms out"
      : open.game === "darts" ? "Your aim sways: click to throw · Esc zooms out" : this.playingGame ? "Esc leaves the game" : "Esc zooms out";
    if (thing) {
      const zone = this.zoneOf(thing);
      if (zone !== mine) return `Join Room ${zone} first to use this`;
      return this.hint(thing);
    }
    if (this.holding && (this.hoveredRoom === undefined || this.hoveredRoom === mine)) return "Click a teammate to throw them the ball, or the floor to kick it · arrow keys walk";
    const room = this.hoveredRoom;
    if (room !== undefined && room !== mine) return room === 0 ? `Click to leave Room ${mine} and get in the boat` : `Click to join Room ${room}`;
    if (mine === 0) return `Click a room or the ${CHRISTMAS ? "snow" : "beach"} to join it · click the water to fish`;
    return "Click or use the arrow keys to walk · click a chair to sit · walk into a room to join it";
  }
  private hint(thing: Thing): string {
    const n = thing.n ?? 0;
    switch (thing.k) {
      case "coffee": return "Click to make a coffee";
      case "drink": return n < 3 ? "Click to get some water" : "Click to get a coconut drink";
      case "snack": return `Click to take ${SNACK_HINTS[thing.snack!]}`;
      case "ball": { const w = this.holderOf(this.balls[n]); return w ? `Click to take the ball from ${w.person.name}` : "Click to pick up the ball"; }
      case "person": return `Click to throw the ball to ${this.walkers.get(thing.id!)?.person.name ?? "them"}`;
      case "seat": return this.myLie && this.myTarget && same(this.myTarget, spots(3)[n].point) ? "Click to sit up" : "Click to lie down";
      case "bed": return "Click to lie down";
      case "pet": return `Click to meet the ${petName(thing.pet!)}`;
      case "snowball": return `Click to throw a snowball at ${this.walkers.get(thing.id!)?.person.name ?? "them"}`;
      case "tree": return `Click to decorate the tree${this.myGift ? "" : " and open today's gift"}`;
      case "game": return this.gameHint(thing.game!);
      case "hoop": return `${this.holding ? "Click to shoot" : "Click to fetch the ball, then shoot"} · Room ${n} today: ${this.hoopScore(n)}`;
      case "lamp": return `Click to turn the lights ${this.isOn(LAMP, n) ? "off" : "on"} for everyone here`;
      case "party": return this.isOn(PARTY, n) ? "Click to stop the party lights" : "Click for party lights";
      case "fan": return `Click to turn the fan ${this.isOn(FAN, n) ? "off" : "on"}`;
      case "board": return "Click to draw on the board";
      case "music": { const { tune } = this.tuneIn(n); return tune ? `Playing “${TUNE_LIST[tune - 1].name}” · click to change it` : "Click to put some music on"; }
      case "relax": return ACT_HINTS[thing.act!];
      case "arcade": return `Click to play Rooftop Run${this.bestText("arcade")}`;
      default: return "";
    }
  }
  private bestText(key: string) { const b = this.best(key); return b ? ` · team best: ${b.score}${b.name ? ` by ${b.name}` : ""}` : ""; }
  private gameHint(game: Game): string {
    if (game === "coin") return "Click to flip a coin for everyone here";
    if (game === "darts") return `Click to play darts${this.bestText("darts")}`;
    const seats = game === "tableTennis" ? [pong.a, pong.b] : [this.fourSeat(0), this.fourSeat(1)], title = gameTitle(game).toLowerCase();
    const names = seats.filter((id) => !!id).map((id) => (id === CPU ? "the computer" : this.walkers.get(id!)?.person.name ?? "Teammate"));
    return names.length === 2 ? `${names[0]} and ${names[1]} are playing · click to watch` : names.length ? `${names[0]} is waiting for someone to play ${title} with · click to join` : `Click to play ${title}`;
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
  if (!w.path.length && w.sits) w.facing = w.faces;
}

/** From the spot on the floor plan to where people are for it. */
function offset(act: Activity, i: number, t: number): P {
  if (act === "skate") { const { at } = skater(i, t), from = ACT_SPOTS.skate[i]; return { x: at.x - from.x, y: at.y - from.y }; }
  return act === "swim" ? { x: (i - 1) * 26 + 6 * Math.sin(t * 0.5 + i * 2), y: 44 + 1.2 * Math.sin(t * 1.6 + i) } : { x: 0, y: 0 };
}
export const seedOf = (id: string) => hashID(id) % 1000;
