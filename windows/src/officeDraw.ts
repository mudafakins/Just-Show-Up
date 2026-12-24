// Draws the virtual office: the island, everyone in it and what they're up to, the light,
// and the names. The same as the drawing half of the Mac app's Office.swift.

import { ISLAND_THEMES, islandBack, islandFront, islandProps, type Sky, skyAt } from "./island";
import { atArcade, bobAt, COFFEE, FAN, LAMP, type OfficeStore, PARTY, seated, seedOf, sips, type Walker } from "./office";
import { fire, flame, lights, pools, shelfLights, train, treeLights } from "./officeCabin";
import { BULB_SPOTS, bulbLights, bulbLit, BULBS, drawHat, lyingHat, snowfall, treeLights as beachTreeLights } from "./officeChristmas";
import { coin, FLIP_SECONDS } from "./officeCoin";
import { drawCookie, drawOrnaments, drawSnowed, drawWear, isGift, isHat } from "./officeFestive";
import { type BallPlace, drawBall, drawCup, drawReaction, drawSpark, glow, hoopAt, lying } from "./officeFun";
import { drawStandCoin, facingAt, fourLive, gameSpots } from "./officeGames";
import { atDrinks, boardAt, center, CHRISTMAS, type Facing, FLOOR_END, HEARTH, idiv, IH, ILEFT, INDOORS, ITOP, IW, left, mirrorBallX, near, OH, OW, type P, PANTRY, ROOM_W, type Snack, SNACKS } from "./officePlan";
import { drawCrumbs, drawRinkLights, drawSkates } from "./officePantry";
import { blades, drawScore, lampLight, machine, mirrorBall, playing } from "./officePlay";
import { ACT_SPOTS, CASTLE, drawAlert, drawBite, drawCastle, drawDust, drawPrize, drawRipple, drawRod, drawSplash, FIREPLACE, flames, toasting } from "./officeRelax";
import { type Ball, BH, type Board, BOARD_COLOURS, BW, type Thing } from "./officeShared";
import { personSprite, STANDING } from "./officeSprites";
import { CLOSE, drawMatch, isSideB, pong, smallBat, smallTable, swingAt } from "./officeTable";
import { Pix } from "./pix";

const INK = 0x1a1830, { sin, round, trunc } = Math;
const HAND = ["...#.#...", ".#.#.#.#.", ".#.#.#.#.", ".#.#.#.#.", ".#######.", "########.", "########.", ".######..", "..####..."];
const MIC = ["..###..", "..###..", "..###..", "#.###.#", "#.###.#", ".#...#.", "..###..", "...#...", "..###.."];

/** From a point in the picture (0 to 1 each way) to the floor plan. The roof, the sky and the sea beside the house are only scenery. */
export function onPlan(fx: number, fy: number): P | undefined {
  const x = fx * IW - ILEFT, y = fy * IH - ITOP;
  if (y < 0 || (y < FLOOR_END && (x < 0 || x >= OW))) return undefined;
  return { x: Math.min(OW - 1, Math.max(0, x)), y: Math.min(OH - 1, Math.max(0, y)) };
}
/** The sky over the island now, in steps of five minutes. `now` is in seconds since 2001. */
export function skyNow(now: number): Sky {
  const d = new Date((now + 978_307_200) * 1000);
  return skyAt(d.getHours() + (idiv(d.getMinutes(), 5) * 5) / 60);
}

let canvas: Pix | undefined;
const small = new Map<number, { board: Board; version: number; pic: Pix }>();
const drop = (w: Walker) => (seated(w) ? (w.atDesk ? 8 : 5) : 0);

/** The whole office as it is at `t`, without names or light. */
export function officePicture(o: OfficeStore, t: number, sky: Sky): Pix {
  const m = (canvas ??= new Pix(IW, IH));
  islandBack(m, sky, t, bobAt(t), () => o.pets.drawRay(m, t));
  for (const room of INDOORS) {
    wallScreen(o, m, room, t);
    mirrorBall(m, mirrorBallX(room), o.isOn(PARTY, room), o.isHovered({ k: "party", n: room }) && o.myRoom === room, t);
  }
  if (CHRISTMAS) { drawRinkLights(m, t); for (const room of INDOORS) lights(m, room, t); }
  // Furniture, people and balls from back to front.
  const computer = o.computerPlayer(), close = o.closeUp(), closeGame = close?.k === "game" ? close.game : undefined;
  const people = [...[...o.walkers.values()].map((w) => o.staged(w, t)), ...(computer ? [computer] : [])].filter((w) => !o.inTheWay(w, o.now())).sort((a, b) => a.position.y - b.position.y || (a.person.id < b.person.id ? -1 : 1));
  const balls = o.balls.slice(1).map((ball) => ({ ball, at: o.ballPlace(ball, t), held: !!o.holderOf(ball) }));
  // A parrot in the air is over everything.
  const flying = o.pets.about.includes("parrot") && o.pets.all.parrot.walking;
  const crowd = [
    // Someone lying down is on top of the bed they're in.
    ...people.map((w) => ({ y: w.position.y + (o.lies(w) ? 13 : 0), draw: () => { drawWalker(o, m, w, t); if (closeGame !== "tableTennis") bat(o, m, w); } })),
    ...balls.filter((b) => !b.at.moving && !b.held).map((b) => ({ y: b.at.ground.y, draw: () => putBall(o, m, b.ball, b.at, false, t) })),
    ...o.pets.about.filter((k) => k !== "ray" && !(k === "parrot" && flying)).map((k) => ({ y: o.pets.all[k].position.y, draw: () => o.pets.draw(k, m, t) })),
  ].sort((a, b) => a.y - b.y);
  const lit = o.hoveredThing && o.zoneOf(o.hoveredThing) === o.myRoom ? o.hoveredThing : undefined;
  let next = 0;
  for (const prop of islandProps()) {
    while (next < crowd.length && crowd[next].y < prop.y) crowd[next++].draw();
    if (prop.use?.k === "boat") {
      // Rocking on the water; it lights up when a click would take me there.
      const y = prop.top + bobAt(t);
      if (o.hoveredRoom === 0 && o.myRoom !== 0) m.blit(glow(prop.pic), prop.x - 1, y - 1); else m.blit(prop.pic, prop.x, y);
      continue;
    }
    if (prop.use && lit && glows(lit, prop.use)) m.blit(glow(prop.pic), prop.x - 1, prop.top - 1); else m.blit(prop.pic, prop.x, prop.top);
    const n = prop.use?.n ?? 0;
    switch (prop.use?.k) {
      case "lamp": if (o.isOn(LAMP, n)) lampLight(m, prop.x, prop.top); break;
      case "fan": blades(m, prop.x, prop.top, o.isOn(FAN, n), t); break;
      case "music": playing(m, prop.x, prop.top, o.tuneIn(n).tune > 0, t); break;
      case "arcade": machine(m, prop.x, prop.top, o.someoneAtArcade, o.arcadeBest?.score, t); break;
      case "hoop": drawScore(m, prop.x, prop.top, o.hoopScore(n)); break;
      case "tree": (n === 3 ? beachTreeLights : treeLights)(m, prop.x, prop.top, t); drawOrnaments(m, prop.x, prop.top, o.ornaments(n), n !== 3); break;
      case "train": train(m, prop.x, prop.top, t); break;
      case "hearth": fire(m, prop.x, prop.top, t); break;
      case "shelf": shelfLights(m, prop.x, prop.top, t); break;
      case "lowTable": flame(m, prop.x + 24, prop.top + 5, t); break;
      case "game":
        if (prop.use.game === "coin" && closeGame !== "coin") drawStandCoin(m, prop.x, prop.top, o.myRoom === n && coin.startedAt ? (performance.now() - coin.startedAt) / 1000 / FLIP_SECONDS : undefined);
        if (prop.use.game === "tableTennis" && o.myRoom === 2 && closeGame !== "tableTennis") { if (pong.a && pong.b) m.blit(smallTable(), CLOSE.x, CLOSE.y); drawMatch(m, t); }
        if (prop.use.game === "four") fourLive(m, prop.x, prop.top, o.four, !o.fourSeat(0) !== !o.fourSeat(1), t);
        break;
      case "relax": if (prop.use.act === "fire") flames(m, FIREPLACE.x, FIREPLACE.y - 4, t); else { const c = o.castle(t); drawCastle(m, CASTLE.x, CASTLE.y, c.level, c.falling, t); }
    }
  }
  while (next < crowd.length) crowd[next++].draw();
  if (flying) o.pets.draw("parrot", m, t);

  // A lit laptop in front of anyone sharing their screen, then the icons on top.
  for (const w of people) if (w.person.sharing && seated(w) && w.atDesk) {
    const x = trunc(w.position.x), y = trunc(w.position.y);
    m.ellipse(x, y + 9, 15, 9, 0x7dffb0, (0.35 + 0.2 * sin(t * 4)) * 0.5);
    m.soft(x - 7, y + 5, 14, 8, 0x4be08a); m.rect(x - 1, y + 8, 2, 2, 0xffffff);
  }
  islandFront(m, sky, t);
  if (CHRISTMAS) { m.origin(0, 0); bulbLights(m, t); snowfall(m, t); m.origin(ILEFT, ITOP); }
  // What people hold and throw, then what's over their heads.
  for (const w of people) { cup(o, m, w, t); relaxing(o, m, w, t); }
  for (const b of balls) if (b.at.moving || b.held) putBall(o, m, b.ball, b.at, b.held, t);
  o.snow.draw(m, t);
  for (const w of people) icons(o, m, w, t);
  for (const w of people) {
    const now = o.showing(w.person.id, t), p = w.person;
    if (!now) continue;
    const head = headTop(o, w);
    drawReaction(m, now.kind, head.x, head.y - (p.hand || p.talking || p.dnd || p.muted ? 13 : 0), now.age);
    const other = now.kind === "five" ? o.fivePartner(w) : undefined;
    if (other) drawSpark(m, trunc((w.position.x + other.position.x) / 2) + 4, trunc((w.position.y + other.position.y) / 2) - 22, now.age);
  }
  const cheer = o.cheer(1, t);
  if (cheer !== undefined) drawReaction(m, "party", hoopAt(1).x, 56, cheer);
  return m;
}
const glows = (lit: Thing, use: Thing) => (lit.k === "seat" ? use.k === "sofa" && idiv(lit.n!, 3) === use.n
  : lit.k === "snack" ? use.k === "snacks" && lit.n === use.n
  : lit.k === use.k && lit.act === use.act && lit.game === use.game && (lit.n === use.n || lit.k === "bed" || lit.k === "arcade" || lit.k === "relax"));

/** The bat of someone at the table. */
function bat(o: OfficeStore, m: Pix, w: Walker) {
  if (o.plays(w.person.id)) smallBat(m, round(w.position.x), round(w.position.y), w.facing === "up", swingAt(w.person.id));
}
/** Whoever stands at the near end of the table, playing or still waiting, as big as the close-up needs them. */
let one: Pix | undefined;
export function nearPlayer(o: OfficeStore, t: number): { pic: Pix; at: P } | undefined {
  const w = pong.a && pong.b ? o.walkers.get(isSideB() ? pong.b : pong.a) : undefined;
  const at = w ? o.atTable(w) : [...o.walkers.values()].find((q) => q.person.room === 2 && !o.plays(q.person.id) && near(q.position, gameSpots("tableTennis")[0]) < 2);
  if (!at) return undefined;
  const m = (one ??= new Pix(48, 48)), x = round(at.position.x) - 24, y = round(at.position.y) - 42;
  m.g.clearRect(0, 0, 48, 48);
  m.origin(-x, -y);
  drawWalker(o, m, at, t);
  return { pic: m, at: { x, y } };
}

function putBall(o: OfficeStore, m: Pix, b: Ball, at: BallPlace, holder: boolean, t: number) {
  const x = round(at.ground.x), y = round(at.ground.y), middle = y - 5 - round(at.height);
  if (at.moving || !holder) m.ellipse(x, y, 5, 2, 0x0a0820, 0.3);
  if (o.isHovered({ k: "ball", n: b.zone }) && b.zone === o.myRoom) m.ellipse(x, middle, 8, 8, 0xffffff);
  drawBall(m, x, middle, at.moving ? trunc(t * 14) : 1);
}

const isSnack = (kind: string) => SNACKS.includes(kind as Snack);
/** The cup or the snack in someone's hand, at their mouth, or still under the tap. */
function cup(o: OfficeStore, m: Pix, w: Walker, t: number) {
  const e = o.effects.get(w.person.id);
  if (w.person.wear === "cookie" && !w.person.drink && !o.lies(w) && w.facing !== "up") {
    const x = round(w.position.x), y = round(w.position.y) + (seated(w) ? 5 : 0), bite = sips(t) && !w.walking;
    drawCookie(m, bite ? x + 2 : x + (w.facing === "left" ? -9 : 9), y - (bite ? 13 : 7));
  }
  if (!e?.drink || o.lies(w)) return;
  const age = t - e.drinkSince, x = round(w.position.x), y = round(w.position.y), kind = e.drink;
  if (age < 1.4 && atDrinks(w.position, w.person.room)) {
    if (w.person.room === 3) { m.rect(x - 15, y - 15, 1, 6, 0xfff4e0); drawCup(m, x - 17, y - 10, kind, t); }
    // Under the tap, or just off the shelf
    else if (isSnack(kind)) drawCup(m, x - 14 + trunc(age * 3), y - 14 - trunc(4 * sin((age / 1.4) * Math.PI)), kind, t);
    else {
      const tap = left(w.person.room) + PANTRY.x + (kind === COFFEE ? 10 : 34);
      m.rect(tap, PANTRY.y + 21, 1, 5, kind === "water" ? 0x7fd0f0 : 0x6e4228);
      drawCup(m, tap - 3, PANTRY.y + 24, kind, t);
    }
  } else if (seated(w) && w.atDesk) drawCup(m, sips(age) ? x - 3 : x + 8, sips(age) ? y - 9 : y - 1, kind, t);
  else if (w.facing !== "up") {
    const side = w.facing === "left" ? -1 : 1, low = seated(w) ? 5 : 0, front = w.facing === "down";
    if (sips(age) && !w.walking) {
      drawCup(m, front ? x - 3 : x + side * 7 - 3, y - 16 + low, kind, t);
      if (isSnack(kind)) drawCrumbs(m, x + (front ? 0 : side * 6), y - 9 + low, t);
    }
    // The other hand from the one that holds the ball.
    else drawCup(m, front ? x - 11 : x + side * 6 - 3, y - 11 + low, kind, t);
  }
}

/** What people have in their hands on the beach, and splashes. `w` is already staged. */
function relaxing(o: OfficeStore, m: Pix, w: Walker, t: number) {
  const e = o.effects.get(w.person.id);
  if (!e?.act) return;
  const x = round(w.position.x), y = round(w.position.y), age = Math.max(0, t - e.itemSince), side = w.facing === "left" ? -1 : 1, up = w.facing === "up", item = e.item ?? "", p = w.person;
  const n = Number(item.slice(3));
  if (e.act === "fire") {
    if (item === "toast") toasting(m, x, y, up ? (w.position.x < FIREPLACE.x ? 1 : -1) : side, up, age, t);
    if (/^eat\d+$/.test(item) && age < 4 && !up) drawBite(m, x + side * 8, y - 8, n, age > 2);
  } else if (e.act === "fish") {
    drawRod(m, x, y, side, p.room === 0 ? 24 : 6, item, age, t);
    // Above the speech bubble or the raised hand, if there is one.
    const lift = p.talking || p.hand || p.muted || p.dnd ? 13 : 0;
    if (item === "bite") drawAlert(m, x, y - 44 - lift - (trunc(t * 8) % 2));
    if (/^got\d+$/.test(item) && age < 3.4) drawPrize(m, x, y - 41 - lift - trunc(4 * Math.min(1, age * 3)), n);
  } else if (e.act === "skate") {
    const from = o.walkers.get(p.id)?.position;
    if (t - e.actSince > 0.6 && from) drawSkates(m, x, y, Math.max(0, ACT_SPOTS.skate.findIndex((s) => near(s, from) < 2)), t);
  } else if (e.act === "castle") { if (item === "build" && age < 0.7) drawDust(m, x + side * 12, y - 4, age); }
  else {
    if (t - e.actSince > 0.55) drawRipple(m, x, y - 12, t);
    if (item === "splash" && age < 0.9) drawSplash(m, x, y - 14, age);
  }
}

function drawWalker(o: OfficeStore, m: Pix, w: Walker, t: number) {
  const { id, shirt, talking, room } = w.person, lie = o.lies(w), seed = seedOf(id);
  if (lie === "flat") {
    const x = trunc(w.position.x) - 16, y = trunc(w.position.y) - 21 + trunc((t * 0.9) % 2);
    m.blit(lying(id, shirt), x, y);
    return lyingHat(m, x, y);
  }
  const pose = {
    ...STANDING, facing: w.facing, sitting: seated(w), step: w.walking ? [0, 1, 0, 2][trunc(w.walked / 6) % 4] : 0,
    blink: !!lie || (t + seed) % 3.7 < 0.13, mouthOpen: !lie && !!talking && trunc(t * 7 + seed) % 2 === 0,
  };
  // Someone standing at a game, a tree or the arcade machine looks at it.
  if (!w.walking && !seated(w) && !o.plays(id)) pose.facing = facingAt(w.position, room) ?? (room === 2 && atArcade(w.position) ? "up" : pose.facing);
  let hop = 0;
  const now = o.showing(id, t);
  if (now && !w.walking) {
    if (now.kind === "wave") pose.armUp = 1 + (trunc(now.age * 6) % 2);
    if (now.kind === "five") pose.armUp = 1;
    if (now.kind === "dance") {
      const beat = trunc(now.age * 5);
      pose.facing = (["down", "right", "down", "left"] as Facing[])[beat % 4];
      pose.step = seated(w) ? 0 : 1 + (beat % 2);
      hop = -trunc(3 * Math.abs(sin(now.age * 5 * Math.PI)));
    }
  }
  const cheer = !w.walking && !lie ? o.cheer(room, t) : undefined;
  if (cheer !== undefined) pose.armUp = 1 + (trunc(cheer * 6) % 2);
  if (o.busyHands(id, t)) pose.armUp = 1 + (trunc(t * 9) % 2);
  if (!pose.armUp && !w.walking && [...o.walkers.values()].some((other) => o.showing(other.person.id, t)?.kind === "five" && o.fivePartner(other)?.person.id === id)) pose.armUp = 1;
  const bob = hop || (w.walking ? (pose.step === 0 ? 0 : -1) : talking ? -trunc((t * 5 + seed) % 2) : trunc((t * 0.9 + seed) % 2));
  const x = round(w.position.x), y = round(w.position.y) + drop(w), pic = personSprite(id, shirt, pose);
  // Swimming: only what's above the water.
  if (o.isSwimming(id, t)) { m.blit(pic, x - 11, y - 30, 19); return dress(o, m, w, x - 11, y - 30, pose.facing, t); }
  if (!seated(w)) m.ellipse(x, y, 7, 2, 0x0a0820, 0.35);
  m.blit(pic, x - 11, y - 30 + bob);
  dress(o, m, w, x - 11, y - 30 + bob, pose.facing, t);
}
/** The hat or gift someone has on, and any snow that hit them. */
function dress(o: OfficeStore, m: Pix, w: Walker, x: number, y: number, facing: Facing, t: number) {
  const gift = CHRISTMAS && isGift(w.person.wear) ? w.person.wear : undefined, hit = o.snow.snowedOn.get(w.person.id);
  if (!gift || !isHat(gift)) drawHat(m, x, y, facing);
  if (gift) drawWear(m, x, y, gift, facing);
  if (hit !== undefined) drawSnowed(m, x, y, t - hit);
}
/** At the back of the boat, where a name under the feet would be on someone else's head. */
const inBackRow = (w: Walker) => w.person.room === 0 && seated(w) && w.goal.y < 395;

/** Where the space above someone's head starts. */
const headTop = (o: OfficeStore, w: Walker) =>
  o.lies(w) === "flat" ? { x: trunc(w.position.x) - 9, y: trunc(w.position.y) - 20 } : { x: round(w.position.x), y: round(w.position.y) - (CHRISTMAS ? 35 : 31) + drop(w) };

function icons(o: OfficeStore, m: Pix, w: Walker, t: number) {
  const { hand, talking, dnd, muted } = w.person, asleep = dnd || !!o.lies(w), quiet = muted && !talking, head = headTop(o, w), y = head.y - 11 - (inBackRow(w) ? 12 : 0); // over the name
  let x = head.x - idiv([hand, talking, asleep, quiet].filter(Boolean).length * 14, 2);
  if (hand) {
    const up = trunc(t * 2) % 2;
    m.soft(x, y - up, 13, 13, INK); m.soft(x + 1, y + 1 - up, 11, 11, 0xffd60a);
    m.stamp(HAND, x + 2, y + 2 - up, INK);
    x += 14;
  }
  if (talking) {
    m.soft(x, y, 13, 10, INK); m.soft(x + 1, y + 1, 11, 8, 0xffffff); m.rect(x + 5, y + 10, 3, 1, INK); m.rect(x + 6, y + 9, 1, 1, 0xffffff);
    for (let i = 0; i < 3; i++) m.rect(x + 3 + i * 3, y + 4 - (trunc(t * 6) % 3 === i ? 1 : 0), 2, 2, 0x3aa86b);
    x += 14;
  }
  if (asleep) {
    const lift = trunc(((t * 0.8) % 1) * 4);
    m.text("z", x + 2, y + 6 - lift, 0xcfd6ff); m.text("z", x + 6, y + 1 - lift, 0xffffff);
    x += 14;
  }
  if (quiet) {
    m.soft(x, y - 1, 13, 13, INK); m.soft(x + 1, y, 11, 11, 0x4a4468);
    m.stamp(MIC, x + 3, y + 1, 0xffffff);
    for (let i = 0; i < 9; i++) m.rect(x + 2 + i, y + 1 + i, 2, 1, 0xff4d5e);
  }
}

/** The screen on a room's wall: busy while someone there is sharing, otherwise the whiteboard. */
function wallScreen(o: OfficeStore, m: Pix, room: number, t: number) {
  const { x, y, w: wide, h: tall } = boardAt(room), accent = ISLAND_THEMES[room - 1].accent;
  if (o.isHovered({ k: "board", n: room }) && o.myRoom === room) m.rect(x - 1, y - 1, wide + 2, tall + 2, 0xffffff);
  if ([...o.walkers.values()].some((w) => w.person.room === room && w.person.sharing)) {
    m.rect(x, y, wide, tall, 0x123b36);
    m.rect(x + 3, y + 3, idiv(wide * 30, 56), 2, 0x7dffb0); m.rect(x + 3, y + 7, idiv(wide * 20, 56), 1, 0x4fae86);
    for (let i = 0; i < 5; i++) {
      const h = 6 + trunc(4.5 * (1 + sin(t * 1.7 + i * 0.9)));
      m.rect(x + 2 + i * 7, y + tall - 2 - h, 5, h, i % 2 === 0 ? 0x7dffb0 : accent);
    }
    return;
  }
  const board = o.shared.boards[room];
  if (board.lines.size) {
    let s = small.get(room);
    if (!s || s.board !== board || s.version !== board.version) small.set(room, (s = { board, version: board.version, pic: smallBoard(board, wide, tall) }));
    return m.blit(s.pic, x, y);
  }
  m.rect(x, y, wide, tall, 0x3d3a3b);
  for (let i = 0; i < wide; i++) {
    const h = idiv(tall * 13, 33) + trunc(4 * sin(t * 0.6 + i * 0.16 + room)), half = idiv(h, 2);
    m.rect(x + i, y + tall - h, 1, h, accent, 0.28); m.rect(x + i, y + tall - half, 1, half, accent, 0.28);
  }
}
function smallBoard(b: Board, w: number, h: number): Pix {
  const m = new Pix(w, h), px = (v: number, of: number, size: number) => Math.min(size - 1, idiv(v * size, of));
  m.rect(0, 0, w, h, 0x151a30);
  for (const line of b.ordered) {
    let last: number[] | undefined;
    for (let i = 0; i < line.p.length; i += 2) {
      const to = [px(line.p[i], BW, w), px(line.p[i + 1], BH, h)], from = last ?? to, steps = Math.max(1, Math.abs(to[0] - from[0]), Math.abs(to[1] - from[1]));
      for (let s = 0; s <= steps; s++) m.rect(from[0] + idiv((to[0] - from[0]) * s, steps), from[1] + idiv((to[1] - from[1]) * s, steps), 1, 1, BOARD_COLOURS[line.c]);
      last = to;
    }
  }
  return m;
}

// ------------------------------------------------------------------ the light and the names

const rgba = (c: number, a: number) => `rgba(${c >> 16}, ${(c >> 8) & 255}, ${c & 255}, ${a})`;
/** A glow `r` wide each way, `flat` times as high, fading out to nothing at its edge. */
function spot(g: CanvasRenderingContext2D, x: number, y: number, r: number, flat: number, c: number, alpha: number) {
  g.save();
  g.translate(x, y);
  g.scale(1, flat);
  const shade = g.createRadialGradient(0, 0, 0, 0, 0, r);
  shade.addColorStop(0, rgba(c, alpha));
  shade.addColorStop(1, rgba(c, 0));
  g.fillStyle = shade;
  g.beginPath(); g.arc(0, 0, r, 0, Math.PI * 2); g.fill();
  g.restore();
}

/** At Christmas it's always a cosy evening indoors: dim and golden, with pools of warm light. */
function evening(o: OfficeStore, g: CanvasRenderingContext2D, k: number, n: number, room: [number, number, number, number], t: number) {
  const light = o.light[n], b = boardAt(n), x = left(n), px = (v: number) => (v + ILEFT) * k, py = (v: number) => (v + ITOP) * k;
  g.save();
  // The boards stay as bright as they are, and it's still whatever time it is outside the windows.
  g.beginPath();
  g.rect(...room);
  g.rect(px(b.x), py(b.y), b.w * k, b.h * k);
  if (n === 1) g.rect(px(x + 21), py(13), 42 * k, 38 * k); else { g.moveTo(px(x + 107), py(43)); g.arc(px(x + 94), py(43), 13 * k, 0, Math.PI * 2); }
  g.clip("evenodd");
  g.globalCompositeOperation = "multiply";
  g.fillStyle = `rgba(219, 168, 128, ${light})`;
  g.fillRect(...room);
  g.globalCompositeOperation = "lighter";
  pools(n, o.isOn(LAMP, n)).forEach((p, i) => {
    const flicker = 1 + 0.05 * sin(t * 4.3 + i * 2) + 0.03 * sin(t * 9.1 + i);
    spot(g, px(p.at.x), py(p.at.y), p.reach * k, p.flat, 0xffa845, p.strength * light * flicker);
  });
  // The coloured bulbs, soft on the wall under the garland and fainter on the floor
  for (let i = 0; i < 10; i++) {
    const c = [0xff3b3b, 0x36d06a, 0xffc53d, 0x4b9bff][i % 4], at = x + 14 + i * 27, glow = 0.75 + 0.25 * sin(t * 1.1 + i * 2.2);
    spot(g, px(at), py(16), 24 * k, 0.9, c, 0.26 * glow * light);
    if (i % 2 === n % 2) spot(g, px(at), py(222 - (i % 3) * 52), 42 * k, 0.45, c, 0.1 * glow * light);
  }
  g.restore();
}

/** Draws the whole office, light and names included, into a W × H area, as the camera sees it.
 *  `again`: only the camera has moved since the last time. */
export function drawOffice(o: OfficeStore, g: CanvasRenderingContext2D, W: number, H: number, t: number, sky = skyNow(t), again = false) {
  const camera = o.camera.view(o.now()), zoom = IW / camera.w, stepsBack = o.camera.near(o.now());
  g.save();
  g.scale(zoom, zoom);
  g.translate((-camera.x * W) / IW, (-camera.y * W) / IW);
  g.imageSmoothingEnabled = false;
  g.drawImage(again && canvas ? canvas.canvas : officePicture(o, t, sky).canvas, 0, 0, W, H);
  const k = W / IW, night = sky.night;
  // The eaves hang over the top of the wall.
  const room = (n: number): [number, number, number, number] => [(left(n) + ILEFT) * k, (ITOP + 5) * k, ROOM_W * k, (FLOOR_END - 5) * k];
  // The light outside: evening and night fall on everything but the rooms.
  g.beginPath();
  g.rect(0, 0, W, H);
  for (const n of INDOORS) g.rect(...room(n));
  g.fillStyle = rgba(sky.tint, sky.tintAmount);
  g.fill("evenodd");
  if (CHRISTMAS) for (const n of INDOORS) if (o.light[n] > 0) evening(o, g, k, n, room(n), t);
  if (night > 0) {
    for (const n of INDOORS) if (o.light[n] > 0) {
      if (!CHRISTMAS) { g.fillStyle = `rgba(255, 149, 0, ${0.13 * night * o.light[n]})`; g.fillRect(...room(n)); }
      // Lamplight spilling out of the door
      const x = (center(n) + ILEFT) * k, y = (FLOOR_END + ITOP) * k;
      g.save();
      g.beginPath(); g.rect(x - 46 * k, y, 92 * k, 46 * k); g.clip();
      spot(g, x, y, 45 * k, 1, 0xffbf59, 0.5 * night * o.light[n]);
      g.restore();
    }
    const r = (62 + 3 * sin(t * 7) + 2 * sin(t * 13)) * k; // the campfire
    g.globalCompositeOperation = "lighter";
    spot(g, (FIREPLACE.x + ILEFT) * k, (FIREPLACE.y - 12 + ITOP) * k, r, 0.62, 0xff9933, 0.5 * night);
    g.globalCompositeOperation = "source-over";
    g.fillStyle = `rgba(255, 204, 102, ${0.6 * night})`; // the attic lamp
    g.beginPath(); g.arc(312 * k, 28 * k, 7 * k, 0, Math.PI * 2); g.fill();
  }
  // Nobody in a room: lights off.
  for (const n of INDOORS) if (o.light[n] < 1) {
    g.fillStyle = `rgba(8, 5, 26, ${(0.5 + 0.15 * night) * (1 - o.light[n])})`;
    g.fillRect(...room(n));
  }
  if (CHRISTMAS) { // the fireplace: its glow stays when the lights are off
    g.save();
    g.beginPath(); g.rect(...room(2)); g.clip();
    g.globalCompositeOperation = "lighter";
    spot(g, (left(2) + HEARTH.x + HEARTH.w / 2 + ILEFT) * k, (90 + ITOP) * k, (76 + 3 * sin(t * 6) + 2 * sin(t * 11)) * k, 0.75, 0xff8c33, 0.42 * Math.max(0.75, night, 1 - o.light[2]));
    g.restore();
  }
  // Party lights: slow coloured spots wandering over the room.
  for (const n of INDOORS) if (o.party[n] > 0) {
    const strength = o.party[n], [x, y, w, h] = room(n);
    g.save();
    g.beginPath(); g.rect(x, y, w, h); g.clip();
    g.fillStyle = `rgba(13, 5, 41, ${0.3 * strength})`;
    g.fillRect(x, y, w, h);
    g.globalCompositeOperation = "lighter";
    [0xff3d9a, 0x3dd6ff, 0xffd23d, 0x7a5cff, 0x3dff9a, 0xff6a3d, 0xd63dff].forEach((c, i) => {
      const r = (20 + i * 2) * k;
      spot(g, x + w / 2 + w * 0.44 * sin(t * (0.34 + i * 0.05) + i * 2.1), y + h * (0.58 + 0.36 * sin(t * (0.27 + i * 0.04) + i * 1.3)), r, 0.7, c, 0.5 * strength);
    });
    g.restore();
  }
  if (CHRISTMAS) for (let i = 0; i < 4; i++) { // the coloured lights shine through the dark
    const on = BULB_SPOTS.filter((_, n) => n % 4 === i && bulbLit(n, t));
    g.fillStyle = rgba(BULBS[i], 0.1 + 0.18 * night);
    g.beginPath(); for (const [x, y] of on) { g.moveTo((x + 5) * k, (y + 1.5) * k); g.arc((x + 1) * k, (y + 1.5) * k, 4 * k, 0, Math.PI * 2); } g.fill();
    g.fillStyle = rgba(BULBS[i], 1);
    for (const [x, y] of on) g.fillRect(x * k, y * k, 2 * k, 3 * k);
  }
  g.restore();
  if (stepsBack > 0) { // the room steps back a little
    const far = g.createRadialGradient(W / 2, H * 0.47, 0, W / 2, H * 0.47, W * 0.66);
    far.addColorStop(0.45, "rgba(0, 0, 0, 0)");
    far.addColorStop(1, `rgba(0, 0, 0, ${0.42 * stepsBack})`);
    g.fillStyle = far;
    g.fillRect(0, 0, W, H);
  }
  const size = Math.max(8, 6.4 * k), computer = o.computerPlayer();
  g.font = `600 ${size}px "Segoe UI Variable", "Segoe UI", system-ui, sans-serif`;
  g.textAlign = "center";
  g.textBaseline = "middle";
  for (const w of [...o.walkers.values(), ...(computer ? [computer] : [])].filter((w) => !o.inTheWay(w, o.now())).sort((a, b) => a.position.y - b.position.y)) {
    const mine = w.person.id === o.me, name = mine ? "You" : w.person.name, wide = g.measureText(name).width + 10, tall = size * 1.2 + 2, at = namePoint(o, w, t);
    const x = (at.x + ILEFT - camera.x) * k * zoom, y = (at.y + ITOP - camera.y) * k * zoom;
    g.fillStyle = mine ? "#fff" : "rgba(0,0,0,0.6)";
    g.beginPath(); g.roundRect(x - wide / 2, y - tall / 2, wide, tall, 4); g.fill();
    g.fillStyle = mine ? "#000" : "#fff";
    g.fillText(name, x, y + size * 0.06);
  }
}
/** Where to write someone's name: under their feet, on the desk they're at, over a swimmer's head, or over whoever is behind the table. */
function namePoint(o: OfficeStore, walker: Walker, t: number): P {
  const w = o.staged(walker, t), { x, y } = w.position;
  if (inBackRow(w)) return { x, y: y - 35 };
  if (o.plays(w.person.id) && w.facing === "down") return { x, y: y - 41 };
  return { x, y: o.isSwimming(w.person.id, t) ? y - 37 : y + (seated(w) ? (w.atDesk ? 25 : 12) : 7) };
}
