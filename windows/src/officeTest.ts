// A self-test of the virtual office, for development only (nothing imports it): with the
// dev server running, `await (await import("/src/officeTest.ts")).runTests()` in the
// console of office.html?demo. Two offices talk to each other as a Mac and a PC would.

import { LAMP, FAN, OfficeStore, PARTY } from "./office";
import { RooftopRun } from "./officeArcade";
import { officeSounds, type Reaction } from "./officeFun";
import { renderTune, TUNE_LIST } from "./officeMusic";
import { BED, drinkSpots, free, isFree, isOpen, near, open, type P, path, type Person, places, roomAt, SHIRTS, spots } from "./officePlan";
import { HAUNTS } from "./officePlay";
import { ACT_SPOTS, ACTIVITIES } from "./officeRelax";
import { CASTLE_TOP, type OfficeSignal, readSignal, refNow, Shared } from "./officeShared";

const uuid = (n: number) => `${`${n}`.repeat(4)}abcd-1111-4111-8111-00000000000${n}`;

export async function runTests() {
  const failed: string[] = [];
  let passed = 0;
  const ok = (what: string, yes: unknown) => { if (yes) passed++; else failed.push(what); };
  officeSounds.on = false;
  const roster: Person[] = [1, 2, 3].map((n) => ({ id: uuid(n), name: ["Ann", "Ben", "Cat"][n - 1], shirt: SHIRTS[n], room: 0 }));
  let now = Math.max(refNow() + 5000, 0);
  const stores: OfficeStore[] = [], sent: OfficeSignal[] = [], keeper = new Shared();
  // What a Mac sends: ids in upper case.
  const asMac = (s: OfficeSignal) => JSON.parse(JSON.stringify(s).replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/g, (id) => id.toUpperCase()));
  const make = (i: number) => {
    const o = new OfficeStore();
    o.me = roster[i].id;
    o.music.on = false;
    o.petStays = { x: 540, y: 320 };
    o.go = (room) => { roster[i].room = room; };
    o.send = (s) => {
      sent.push(s);
      const got = readSignal(asMac(s));
      ok(`${s.kind} is understood`, got);
      if (!got) return;
      keeper.receive(got);
      for (const other of stores) if (other !== o) other.receive(got);
    };
    return o;
  };
  stores.push(make(0), make(1));
  const [a, b] = stores;
  const tick = (seconds: number) => {
    for (let t = 0; t < seconds; t += 1 / 30) {
      now += 1 / 30;
      for (const [i, o] of stores.entries()) {
        o.roster = roster.map((p) => ({ ...p }));
        o.step(now);
        // As the panel passes it on.
        const { drinkUntil: _, reactUntil: __, ...me } = JSON.parse(JSON.stringify(o.status));
        Object.assign(roster[i], { target: undefined, lie: undefined, drink: undefined, react: undefined, act: undefined, item: undefined, itemN: undefined }, me);
      }
    }
  };
  const me = () => a.walkers.get(a.me)!, seen = () => b.walkers.get(a.me)!;
  const click = (x: number, y: number) => a.click({ x, y });
  tick(0.2);

  // The floor
  ok("haunts are open", HAUNTS.every(isOpen));
  ok("things to use are reachable", ACTIVITIES.flatMap((k) => ACT_SPOTS[k]).concat([0, 1, 2, 3].flatMap(drinkSpots)).every(isOpen));
  ok("the free floor is part of the open floor", free.every((f, i) => !f || open[i]));
  let blocked = 0;
  for (const from of spots(0)) for (const to of spots(2)) for (const [i, p] of path(from.point, to.point, true).entries()) if (i > 0 && roomAt(p) === 0 && !isFree(p) && near(p, to.point) > 1 && !isOpen(p)) blocked++;
  ok("walks keep to the floor", blocked === 0);

  // Drinks and lying down
  click(20, 280); tick(6);
  ok("a coconut on the beach", a.myDrink === "coffee" && seen().person.drink === "coffee");
  tick(50); ok("it runs out", !a.myDrink && !seen().person.drink);
  const seat = a.thingAt({ x: 161, y: 298 });
  click(161, 298); tick(6);
  ok("lying in a deck chair", seat?.k === "seat" && a.lies(me()) === "dozing" && b.lies(seen()) === "dozing");
  click(161, 298); tick(0.3); ok("sitting up", !a.myLie && !b.lies(seen()));

  // The ball
  const beach = a.balls[0].rest;
  click(beach.x, beach.y - 5); tick(6);
  ok("I hold the ball", a.holding && b.holderOf(b.balls[0])?.person.id === a.me);
  const to = a.walkers.get(b.me)!.position;
  click(to.x, to.y - 12); tick(2);
  ok("Ben has it", b.holding && !a.holding);
  b.click({ x: 300, y: 344 }); tick(2);
  ok("kicked away", !b.holding && near(a.balls[0].rest, b.balls[0].rest) < 0.2 && a.balls[0].n === b.balls[0].n);

  // Basketball
  let dice = [0, 0.5]; a.random = () => dice.shift() ?? 0.5;
  click(a.balls[0].rest.x, a.balls[0].rest.y - 5); tick(6); ok("fetched it", a.holding);
  const far = near(me().position, { x: 128, y: 296 }) > 170 ? 3 : 2;
  click(128, 260); tick(3); ok("a basket for all", a.hoopScore === far && b.hoopScore === far);
  click(a.balls[0].rest.x, a.balls[0].rest.y - 5); tick(6); dice = [0.999, 0.9, 0.5];
  click(128, 260); tick(3); ok("a miss counts for nothing", a.hoopScore === far && !a.holding);

  // Reactions
  for (const r of ["wave", "dance", "heart", "laugh", "party", "five"] as Reaction[]) { a.react(r); tick(0.2); ok(`${r} is seen`, b.showing(a.me, now)?.kind === r); }
  tick(3); ok("and ends", !b.showing(a.me, now));

  // Only in my own room
  const was = roster[0].room;
  for (const [x, y, k] of [[12, 60, "lamp"], [175, 60, "fan"], [113, 20, "party"], [95, 65, "music"], [140, 25, "board"]] as const) { click(x, y); ok(`${k} works only from inside`, a.thingAt({ x, y })?.k === k && !a.screen && !a.prompt); }
  tick(0.2); ok("and joins no room", roster[0].room === was && !keeper.records.has("light1"));

  // Rooms: lights, music, drinks
  click(95, 200); tick(8);
  ok("walked into room 1", roster[0].room === 1 && me().person.room === 1);
  click(12, 60); ok("lamp off", !a.isOn(LAMP, 1) && !b.isOn(LAMP, 1)); tick(1); ok("dark", a.light[1] === 0); click(12, 60);
  click(175, 60); click(113, 20); tick(1); ok("fan and party", b.isOn(FAN, 1) && b.isOn(PARTY, 1) && a.party[1] === 1); click(113, 20);
  click(95, 65); ok("music bar", a.prompt === "music"); a.putOn(2); tick(0.2);
  ok("the tune plays for the room", a.music.tune === 2 && b.music.tune === 0 && b.tuneIn(1).tune === 2);
  roster[1].room = 1; roster[1].talking = true; tick(0.2); ok("quieter under talk", a.music.loudness < 0.1 && b.music.tune === 2);
  roster[1].talking = false; a.putOn(0); tick(0.2); ok("and stops", b.music.tune === 0);
  click(40, 220); tick(6); ok("water", a.myDrink === "water");

  // The whiteboard
  click(140, 25); ok("the board opens", a.screen?.k === "board");
  for (let i = 0; i < 700; i++) a.draw(1, 100 + (i % 80) * 10, 100 + (i % 2) * 200, 1);
  a.endLine(); a.draw(1, 5, 5, 2); a.endLine();
  const lines = (s: Shared) => JSON.stringify(s.boards[1].ordered.map((l) => [l.id, l.c, l.p]));
  ok("the same drawing", a.shared.boards[1].lines.size >= 3 && lines(a.shared) === lines(b.shared) && lines(a.shared) === lines(keeper));
  b.rub(1, 5, 5); ok("rubbed out", a.shared.boards[1].rubbed.size === 1 && lines(a.shared) === lines(b.shared));
  // Someone who opens their office later
  const late = new Shared();
  for (const s of keeper.missed({ kind: "hi", from: uuid(3), ...late.known() }, a.me, (id) => id !== b.me)) late.receive(readSignal(asMac(s))!);
  ok("a late comer catches up", lines(late) === lines(a.shared) && late.records.size === keeper.records.size && late.balls.every((x, i) => x.n === keeper.balls[i].n));
  ok("the other keeps quiet about what isn't theirs", keeper.missed({ kind: "hi", from: uuid(3), ...new Shared().known() }, uuid(4), () => true).length === 0);
  const again = new Shared(); keeper.everything(a.me).forEach((s) => again.receive(readSignal(asMac(s))!));
  ok("a closed window catches up", lines(again) === lines(keeper) && again.records.size === keeper.records.size);
  a.wipe(1); ok("wiped for all", !b.shared.boards[1].lines.size && b.shared.boards[1].wipes === 1);
  a.closeScreen();

  // The dog
  for (const s of stores) { s.petStays = undefined; }
  tick(8); const dog = a.pet.position; ok("the same dog", near(dog, b.pet.position) < 3);
  for (const s of stores) s.petStays = { x: 95, y: 226 };
  tick(12); click(a.pet.position.x, a.pet.position.y - 8); ok("dog bar", a.prompt === "pet"); a.carePet(2); tick(3);
  ok("fed", a.petPose(now).kind === "eat" && b.petPose(now).kind === "eat");
  click(a.pet.position.x, a.pet.position.y - 8); a.callPet(); tick(0.2); ok("it follows me", b.petFollows === a.me); a.callPet(); ok("and stops", !b.petFollows);
  for (const s of stores) s.petStays = { x: 540, y: 320 };

  // The hammock and the arcade
  roster[0].room = 3; tick(8); click(BED.x, BED.y - 8); tick(6); ok("in the hammock", b.lies(seen()) === "flat");
  click(385, 225); tick(6); ok("the arcade opens", a.screen?.k === "arcade" && b.someoneAtArcade);
  a.arcadeScore(120); a.arcadeScore(80); ok("the team's best", b.arcadeBest?.score === 120 && b.arcadeBest.name === "Ann"); a.closeScreen();
  let best = 0;
  for (const seed of [5, 77, 901, 4242, 9]) {
    const r = new RooftopRun(seed); r.press();
    for (let i = 0; i < 60 * 40 && r.phase === "running"; i++) { if (r.onRoof && r.nextEdge < 14) r.press(); r.step(1 / 60); }
    best = Math.max(best, r.score);
  }
  ok(`Rooftop Run can be played (${best})`, best > 200);

  // Taking it easy
  roster[0].room = roster[1].room = 0; tick(2);
  a.start("fire"); tick(9); ok("toasting", a.doing?.item === "toast" && b.effects.get(a.me)?.act === "fire"); while (now - a.doing!.itemSince < 6) tick(0.1); a.eat(); ok("golden", /golden/.test(a.note ?? "")); a.stopDoing(); tick(2);
  dice = [0, 0.99]; a.start("fish"); tick(10 + 3.6 - 8); for (let i = 0; i < 400 && a.doing?.item !== "bite"; i++) tick(0.1);
  ok("a bite", a.doing?.item === "bite"); a.pull(); ok("caught", /^got/.test(a.doing?.item ?? "")); tick(0.2); ok("everyone sees it", b.effects.get(a.me)?.item === a.doing?.item); a.stopDoing(); tick(3);
  a.start("castle"); tick(9); for (let i = 0; i < 14; i++) { a.build(); tick(0.7); }
  ok("the castle is finished", a.castle(now).level === CASTLE_TOP && b.castle(now).level === CASTLE_TOP); tick(30); ok("it stands a while", a.castle(now).level === CASTLE_TOP); tick(20); ok("the tide takes it", a.castle(now).level === 0 && b.castle(now).level === 0); a.stopDoing(); tick(2);
  a.start("swim"); tick(9); ok("swimming", b.isSwimming(a.me, now)); a.keys.add("up"); tick(0.5); a.keys.clear(); ok("walking off ends it", !a.doing); tick(1);
  const same: P = ACT_SPOTS.fire[0]; a.start("fire"); b.start("fire"); tick(9);
  ok("two at once get their own log", a.doing && b.doing && near(a.doing.spot, b.doing.spot) > 1 && near(a.doing.spot, same) < 30); a.stopDoing(); b.stopDoing(); tick(1);

  // Nonsense and older versions
  const before = JSON.stringify([...a.shared.records]);
  for (const bad of [null, 5, {}, { kind: "set", from: "x" }, { kind: "ball", from: uuid(3), room: 9, n: 99, x: 1, y: 1 }, { kind: "set", from: uuid(3), record: { key: "hoop", n: 1e12, by: uuid(3), v: [5, 5] } },
    { kind: "set", from: uuid(3), record: { key: "nope", n: 5, by: uuid(3), v: [1] } }, { kind: "board", from: uuid(3), board: { room: 1, wipes: "a" } }, { kind: "rps", from: uuid(3), x: 4 }]) { const s = readSignal(bad); if (s) a.receive(s); }
  ok("nonsense changes nothing", JSON.stringify([...a.shared.records]) === before);
  ok("an older version's message still reads", readSignal({ kind: "me", from: uuid(3).toUpperCase(), x: null, y: null, talking: true, muted: false, dnd: false, hand: false, sharing: false })?.from === uuid(3));
  ok("whole numbers where the Mac wants them", sent.every((s) => [s.n, s.room, s.shot, s.record?.n, s.board?.room, s.board?.wipes, ...(s.board?.lines ?? []).flatMap((l) => [l.n, l.c, l.at, ...l.p])].every((v) => v === undefined || Number.isInteger(v))));

  // The tunes loop cleanly
  for (const t of TUNE_LIST) { const w = await renderTune(t); ok(`${t.name} renders`, w.length > 22_050 * 20 && w.every(Number.isFinite) && Math.abs(w[0] - w[w.length - 1]) < 0.06); }
  officeSounds.on = true;
  return { passed, failed };
}

/** For comparing seats and the floor with the Mac's. */
export const seatsFor = (people: Person[]) => [...places(people)].map(([id, s]) => [id, s.point.x, s.point.y]);
