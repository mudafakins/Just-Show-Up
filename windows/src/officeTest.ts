// A self-test of the virtual office, for development only (nothing imports it): with the
// dev server running, `await (await import("/src/officeTest.ts")).runTests()` in the
// console of office.html?demo. Two offices talk to each other as a Mac and a PC would.

import { FAN, LAMP, OfficeStore, PARTY } from "./office";
import { pretendCall } from "./officeCall";
import { coin, startFlip } from "./officeCoin";
import { ORNAMENT_PLACES } from "./officeFestive";
import { RooftopRun } from "./officeArcade";
import { hoopAt, officeSounds, type Reaction } from "./officeFun";
import { FourGame, type Game, GAMES, gameSpots } from "./officeGames";
import { renderTune, TUNE_LIST } from "./officeMusic";
import { BED, drinkSpots, free, isFree, isOpen, left, near, open, type P, path, type Person, places, roomAt, SHIRTS, spots, treeSpots } from "./officePlan";
import { HAUNTS, PET_KINDS, petAllows } from "./officePets";
import { placeOf } from "./officePopup";
import { ACT_SPOTS, ACTIVITIES } from "./officeRelax";
import { CASTLE_TOP, type OfficeSignal, readSignal, refNow, Shared } from "./officeShared";
import { CPU, ten, tenPeersChanged, tenPlayComputer } from "./officeTennis";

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
    o.pets.onlyDog = true;
    o.pets.dogStays = { x: 540, y: 330 };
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
        Object.assign(roster[i], { target: undefined, lie: undefined, drink: undefined, react: undefined, act: undefined, item: undefined, itemN: undefined, wear: undefined }, me);
      }
    }
  };
  const me = () => a.walkers.get(a.me)!, seen = () => b.walkers.get(a.me)!;
  const click = (x: number, y: number) => a.click({ x, y });
  localStorage.removeItem("officeGift");
  tick(0.2);

  // The floor
  ok("haunts are open", PET_KINDS.every((k) => HAUNTS[k].every((h) => petAllows(k, h.point))));
  ok("things to use are reachable", ACTIVITIES.flatMap((k) => ACT_SPOTS[k]).concat([1, 2, 3].flatMap((n) => [...drinkSpots(n), ...treeSpots(n)]), GAMES.flatMap(gameSpots)).every(isOpen));
  ok("the free floor is part of the open floor", free.every((f, i) => !f || open[i]));
  let blocked = 0;
  for (const from of spots(3)) for (const to of spots(2)) for (const [i, p] of path(from.point, to.point, true).entries()) if (i > 0 && roomAt(p) === 3 && !isFree(p) && near(p, to.point) > 1 && !isOpen(p)) blocked++;
  ok("walks keep to the floor", blocked === 0);

  // The boat
  ok("everyone without a room is in the boat", [a.me, b.me, uuid(3)].every((id) => a.walkers.get(id)!.sits && a.walkers.get(id)!.person.room === 0 && a.walkers.get(id)!.position.x > 420));
  click(200, 415); tick(1); ok("fishing from the boat", a.doing?.act === "fish" && b.effects.get(a.me)?.act === "fish" && roster[0].room === 0);
  a.stopDoing(); tick(0.2);

  // The beach is Room 3
  click(110, 350); roster[1].room = 3; tick(9); ok("walked over the pier into room 3", roster[0].room === 3 && me().person.room === 3);
  click(drinkSpots(3)[0].x - 14, 268); tick(8);
  ok("a coconut on the beach", a.myDrink === "coffee" && seen().person.drink === "coffee");
  tick(50); ok("it runs out", !a.myDrink && !seen().person.drink);
  const chair = spots(3).slice(0, 6).find((s) => near(s.point, a.walkers.get(b.me)!.goal) > 2 && near(s.point, me().goal) > 2)!.point, seat = a.thingAt({ x: chair.x, y: chair.y - 6 });
  click(chair.x, chair.y - 6); tick(6);
  ok("lying in a deck chair", seat?.k === "seat" && a.lies(me()) === "dozing" && b.lies(seen()) === "dozing");
  click(chair.x, chair.y - 6); tick(0.3); ok("sitting up", !a.myLie && !b.lies(seen()));

  // The ball
  const beach = a.balls[3].rest;
  click(beach.x, beach.y - 5); tick(6);
  ok("I hold the ball", a.holding && b.holderOf(b.balls[3])?.person.id === a.me);
  const to = a.walkers.get(b.me)!.position;
  click(to.x, to.y - 12); tick(2);
  ok("Ben has it", b.holding && !a.holding);
  b.click({ x: 110, y: 350 }); tick(2);
  ok("kicked away", !b.holding && near(a.balls[3].rest, b.balls[3].rest) < 0.2 && a.balls[3].n === b.balls[3].n);

  // Snowballs
  const at = a.walkers.get(b.me)!.position; click(at.x, at.y - 14); tick(1.5);
  ok("a snowball hits", a.snow.snowedOn.has(b.me) && b.snow.snowedOn.has(b.me) && /Ann got you/.test(b.note ?? "")); tick(7); ok("and melts", !b.snow.snowedOn.size);

  // Basketball in Room 1
  roster[0].room = roster[1].room = 1; tick(9);
  let dice = [0, 0.5]; a.random = () => dice.shift() ?? 0.5;
  const hoop: P = { x: left(1) + 90, y: 52 };
  click(a.balls[1].rest.x, a.balls[1].rest.y - 5); tick(6); ok("fetched it", a.holding);
  const far = near(me().position, hoopAt(1)) > 100 ? 3 : 2;
  click(hoop.x, hoop.y); tick(3); ok("a basket for all", a.hoopScore(1) === far && b.hoopScore(1) === far && a.hoopScore(2) === 0);
  click(a.balls[1].rest.x, a.balls[1].rest.y - 5); tick(6); dice = [0.999, 0.9, 0.5];
  click(hoop.x, hoop.y); tick(3); ok("a miss counts for nothing", a.hoopScore(1) === far && !a.holding);
  roster[0].room = roster[1].room = 3; tick(9);

  // Reactions
  for (const r of ["wave", "dance", "heart", "laugh", "party", "five"] as Reaction[]) { a.react(r); tick(0.2); ok(`${r} is seen`, b.showing(a.me, now)?.kind === r); }
  tick(3); ok("and ends", !b.showing(a.me, now));

  // Only in my own room
  const L = left(1);
  for (const [x, y, k] of [[L + 7, 70, "lamp"], [L + 262, 70, "fan"], [L + 114, 20, "party"], [L + 200, 30, "board"], [L + 8, 210, "coffee"], [L + 68, 215, "game"], [left(2) + 94, 80, "arcade"], [left(1) + 256, 210, "tree"]] as const) { click(x, y); ok(`${k} works only from inside`, a.thingAt({ x, y })?.k === k && !a.screen && !a.prompt); }
  tick(0.2); ok("and joins no room", roster[0].room === 3 && !keeper.records.has("light1"));

  // The music, on the beach
  click(363, 312); ok("music bar", a.prompt?.k === "music"); a.putOn(2); tick(0.2);
  ok("the tune plays for the beach", a.music.tune === 2 && b.music.tune === 2 && b.tuneIn(3).tune === 2);
  roster[1].talking = true; tick(0.2); ok("quieter under talk", a.music.loudness < 0.1);
  roster[1].talking = false; roster[1].room = 1; tick(0.3); ok("not in the house", b.music.tune === 0 && a.music.tune === 2);
  a.putOn(0); tick(0.2); ok("and stops", a.music.tune === 0);

  // Rooms: lights, coffee, water
  click(L + 100, 220); tick(9);
  ok("walked into room 1", roster[0].room === 1 && me().person.room === 1);
  click(L + 7, 70); ok("lamp off", !a.isOn(LAMP, 1) && !b.isOn(LAMP, 1)); tick(1); ok("dark", a.light[1] === 0 && a.light[3] === 1); click(L + 7, 70);
  click(L + 262, 70); click(L + 114, 20); tick(1); ok("fan and party", b.isOn(FAN, 1) && b.isOn(PARTY, 1) && a.party[1] === 1); click(L + 114, 20);
  click(L + 8, 210); tick(8); ok("coffee", a.myDrink === "mug" && seen().person.drink === "mug");
  a.stopDoing(); const jug = drinkSpots(1)[1] ?? drinkSpots(1)[0]; ok("water stands beside it", !!jug);

  // The tree, and today's gift
  click(L + 256, 210); tick(8); ok("the tree's bar", a.prompt?.k === "tree");
  for (let i = 0; i < ORNAMENT_PLACES + 1; i++) a.hang((i % 5) + 1);
  ok("ornaments for all", b.ornaments(1).every((k) => k > 0) && b.ornaments(1)[0] === (ORNAMENT_PLACES % 5) + 1);
  dice = [0]; a.openGift(); tick(0.2); ok("a gift to wear", a.myWear === "scarf" && seen().person.wear === "scarf"); a.openGift();
  a.wearGift(false); tick(0.2); ok("taken off", !seen().person.wear); localStorage.removeItem("officeGift");

  // The coin
  pretendCall({ me: a.me, inRoom: true, peers: [b.me], names: { [b.me]: "Ben" }, colors: {} }, tenPeersChanged);
  a.closeScreen();
  ok("a new flip counts once", startFlip(true, "Ben", "f1") && !startFlip(true, "Ben", "f1") && coin.heads);
  a.showFlip("Ben", true); ok("Ben's flip opens beside the stand", a.atGame("coin")); a.closeScreen();
  click(L + 68, 215); tick(6); ok("the coin opens when I'm there", a.atGame("coin")); click(L + 100, 220); ok("a click beside it closes it", !a.screen);

  // The whiteboard
  click(L + 200, 30); ok("the board opens", a.screen?.k === "board");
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

  // The animals
  for (const s of stores) { s.pets.dogStays = undefined; s.pets.onlyDog = false; }
  tick(30); ok("the same animals everywhere", PET_KINDS.every((k) => near(a.pets.all[k].position, b.pets.all[k].position) < 3));
  for (const s of stores) { s.pets.dogStays = { x: L + 100, y: 226 }; s.pets.onlyDog = true; }
  tick(14); const dog = a.pets.all.pet; click(dog.position.x, dog.position.y - 8); ok("dog bar", a.prompt?.k === "pet"); a.carePet("pet", 2); tick(3);
  ok("fed", a.pets.pose("pet", now).kind === "eat" && b.pets.pose("pet", now).kind === "eat");
  click(dog.position.x, dog.position.y - 8); a.callPet("pet"); tick(0.2); ok("it follows me", b.pets.follows("pet") === a.me); a.callPet("pet"); ok("and stops", !b.pets.follows("pet"));
  for (const s of stores) s.pets.onlyDog = false;
  a.callPet("parrot"); tick(9); ok("a parrot on my shoulder", a.pets.all.parrot.carried && b.pets.all.parrot.carried); a.callPet("parrot");
  for (const s of stores) { s.pets.onlyDog = true; s.pets.dogStays = { x: 540, y: 330 }; }

  // Four in a row
  roster[0].room = roster[1].room = 2; tick(9);
  const M = left(2), open4 = (o: OfficeStore) => o.click({ x: M + 88, y: 205 });
  open4(a); tick(0.2); open4(b); tick(8); ok("both at the table", a.atGame("four") && b.atGame("four") && me().position.x !== a.walkers.get(b.me)!.position.x);
  a.sitAtFour(); b.sitAtFour(); ok("two seats", a.myFourSide === 0 && b.myFourSide === 1 && a.fourSeat(1) === b.me);
  a.key("up", true); ok("keys don't spoil a game", a.popupKey("ArrowUp", true, false, "up") && a.atGame("four")); a.keys.clear();
  if (a.four.turn === 1) b.dropFour(6);
  a.dropFour(0); a.dropFour(0); ok("one at a time", a.four.stacks[0].length === 1);
  for (let i = 0; i < 3; i++) { b.dropFour(1); a.dropFour(0); } tick(1);
  ok("four in a row wins", a.four.winner === 0 && b.four.winner === 0 && b.four.line.length === 4); a.newFour(); ok("a new game", b.four.moves.length === 0);
  b.closeScreen(); tick(0.2); ok("closing gives up the seat", !a.fourSeat(1)); a.closeScreen(); tick(0.2);
  ok("only fair boards", !FourGame.read([2]) && !FourGame.read([0, 0, 0, 0, 0, 0, 0, 0]) && !FourGame.read([0, 7]));

  // Darts
  click(M + 44, 30); tick(8); ok("the dartboard opens", a.atGame("darts"));
  for (const [x, y] of [[0, 0], [0, -0.61], [0, -0.95]]) { a.throwDart(x, y); tick(0.6); }
  ok("50 + 60 + 40, for the team", a.beatDarts && b.best("darts")?.score === 150 && b.best("darts")?.name === "Ann"); tick(1); a.throwDart(0, 0); ok("a new round", !a.darts.length); a.closeScreen();

  // Tennis against the computer
  roster[0].room = 3; tick(9); click(280, 300); tick(9); ok("the court opens", a.atGame("tennis"));
  tenPlayComputer("Easy"); ok("I play the computer", ten.a === a.me && ten.b === CPU && a.playingGame && !!a.onCourt(me(), now) && !!a.computerPlayer(now));
  click(200, 330); ok("a stray click doesn't end it", a.atGame("tennis")); a.closeScreen(); ok("closing does", !ten.a && !ten.b);
  pretendCall({ me: "", inRoom: false, peers: [], names: {}, colors: {} }, tenPeersChanged);
  // Pop-ups lie inside the picture and beside what they're about.
  for (const [W, H] of [[936, 720], [600, 462], [1280, 985]]) for (const s of [{ k: "board", room: 1 }, { k: "board", room: 2 }, { k: "arcade" }, ...GAMES.map((game: Game) => ({ k: "game", game, room: game === "coin" ? 1 : game === "tennis" ? 3 : 2 }))]) {
    const p = placeOf(s as Parameters<typeof placeOf>[0], W, H); ok(`${JSON.stringify(s)} fits in ${W}`, p.x >= 7 && p.y >= 7 && p.x + p.w * p.k <= W - 7 && p.y + p.h * p.k <= H - 7);
  }

  // The hammock and the arcade
  roster[0].room = 3; tick(8); click(BED.x, BED.y - 8); tick(6); ok("in the hammock", b.lies(seen()) === "flat");
  roster[0].room = roster[1].room = 2; tick(9); click(M + 94, 80); tick(6); ok("the arcade opens", a.screen?.k === "arcade" && b.someoneAtArcade);
  a.arcadeScore(120); a.arcadeScore(80); ok("the team's best", b.arcadeBest?.score === 120 && b.arcadeBest.name === "Ann"); a.closeScreen();
  let best = 0;
  for (const seed of [5, 77, 901, 4242, 9]) {
    const r = new RooftopRun(seed); r.press();
    for (let i = 0; i < 60 * 40 && r.phase === "running"; i++) { if (r.onRoof && r.nextEdge < 14) r.press(); r.step(1 / 60); }
    best = Math.max(best, r.score);
  }
  ok(`Rooftop Run can be played (${best})`, best > 200);

  // Taking it easy
  roster[0].room = roster[1].room = 3; tick(9);
  a.start("fire"); tick(9); ok("toasting", a.doing?.item === "toast" && b.effects.get(a.me)?.act === "fire"); while (now - a.doing!.itemSince < 6) tick(0.1); a.eat(); ok("golden", /golden/.test(a.note ?? "")); a.stopDoing(); tick(2);
  dice = [0, 0.99]; a.start("fish"); tick(10 + 3.6 - 8); for (let i = 0; i < 400 && a.doing?.item !== "bite"; i++) tick(0.1);
  ok("a bite", a.doing?.item === "bite"); a.pull(); ok("caught", /^got/.test(a.doing?.item ?? "")); tick(0.2); ok("everyone sees it", b.effects.get(a.me)?.item === a.doing?.item); a.stopDoing(); tick(3);
  a.start("castle"); tick(9); for (let i = 0; i < 14; i++) { a.build(); tick(0.7); }
  ok("the castle is finished", a.castle(now).level === CASTLE_TOP && b.castle(now).level === CASTLE_TOP); tick(30); ok("it stands a while", a.castle(now).level === CASTLE_TOP); tick(20); ok("the tide takes it", a.castle(now).level === 0 && b.castle(now).level === 0); a.stopDoing(); tick(2);
  a.start("swim"); tick(9); ok("swimming", b.isSwimming(a.me, now)); a.key("up", true); tick(0.5); a.key("up", false); ok("walking off ends it", !a.doing); tick(1);
  const same: P = ACT_SPOTS.fire[0]; a.start("fire"); b.start("fire"); tick(9);
  ok("two at once get their own log", a.doing && b.doing && near(a.doing.spot, b.doing.spot) > 1 && near(a.doing.spot, same) < 30); a.stopDoing(); b.stopDoing(); tick(1);

  // Off the end of the pier, back into the boat
  a.start("fish"); tick(9); a.key("down", true); tick(2); a.key("down", false); tick(3);
  ok("the pier leads to the boat", roster[0].room === 0 && me().sits && me().position.x > 420);

  // Nonsense and older versions
  const before = JSON.stringify([...a.shared.records]);
  for (const bad of [null, 5, {}, { kind: "set", from: "x" }, { kind: "ball", from: uuid(3), room: 9, n: 99, x: 1, y: 1 }, { kind: "set", from: uuid(3), record: { key: "hoop1", n: 1e12, by: uuid(3), v: [5, 5] } },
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
