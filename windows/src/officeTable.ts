// Table tennis in Room 2, for two people in the room (everyone else watching) or against the
// computer: the same game, and the same messages, as the Mac app's TableTennis.swift, so Mac
// and Windows players play together. The first player (side A) is the referee and runs the
// ball, the score, the serve and the computer player; the second (side B) sends where their
// bat is and when they swing.
//
// The table, in units of its width: x across (-0.5 … 0.5 is on it), y along (0 = A's end,
// `length` = B's end, net in the middle), z up from the table top.

import { before, colorFor, inRoom, isPeer, lower, me, nameFor, sendCall as send, type CallMessage } from "./officeCall";
import { officeSounds as sounds } from "./officeFun";
import { drawCourtScore, drawWaiting } from "./officeGames";
import { CHRISTMAS, idiv, left, type P } from "./officePlan";
import { mix, Pix } from "./pix";

const LENGTH = 1.8, NET = LENGTH / 2;
export const PONG = {
  length: LENGTH, net: NET, netHeight: 0.1, gravity: 2.4, bounce: 0.85, drag: 0.95, reach: 0.2, reachHeight: 0.55,
  /** How far below the table top the ball is out of play. */
  floor: -0.35,
  swing: 0.3, batSpeed: 4, win: 11,
};
/** The seat the computer player sits in, the same on every Mac and PC. */
export const CPU = "c0c0c0c0-0000-4000-8000-000000000001";
export type Level = "Easy" | "Medium" | "Hard";
/** How well the computer plays. */
export const LEVELS: Record<Level, { speed: number; reaction: number; miss: number; aim: number }> = {
  Easy: { speed: 0.55, reaction: 0.35, miss: 0.25, aim: 0.12 },
  Medium: { speed: 0.8, reaction: 0.2, miss: 0.16, aim: 0.24 },
  Hard: { speed: 1, reaction: 0.1, miss: 0.08, aim: 0.36 },
};
export interface P3 { x: number; y: number; z: number }
const p3 = (x: number, y: number, z: number): P3 => ({ x, y, z });
const between = (from: number, to: number) => from + Math.random() * (to - from);
const clamp = (x: number, from: number, to: number) => Math.min(to, Math.max(from, x));

/** The time in milliseconds (the self-test plays whole matches with a faster one), and whether I'm close enough to hear a match I only watch. */
export const tableHost = { now: () => performance.now(), hears: () => false };

export const pong = {
  a: undefined as string | undefined, b: undefined as string | undefined,
  scoreA: 0, scoreB: 0, phase: "lobby" as "lobby" | "serving" | "playing" | "over",
  winner: undefined as string | undefined, server: undefined as string | undefined, level: "Medium" as Level,
  ball: p3(0, 0.2, 0.2), v: p3(0, 0, 0), posA: p3(0.1, -0.12, 0), posB: p3(-0.1, LENGTH + 0.12, 0),
  /** When each player last moved, and last swung. */
  movedA: -1e9, movedB: -1e9, swingA: -1e9, swingB: -1e9,
  target: undefined as P3 | undefined, lastHitter: undefined as string | undefined,
  /** Bounces on the hitter's own side (a serve's first) and on the other. */
  here: 0, there: 0, isServe: false, rally: 0, pointAt: undefined as number | undefined, pointTo: undefined as string | undefined,
  receivedAt: 0, lastFromRef: 0, lastSent: 0, lastTable: 0, lastStep: 0, played: 0,
  // The computer player's thinking
  cpuGoal: p3(0, LENGTH + 0.12, 0), cpuNextLook: 0, cpuMiss: false, cpuDecided: -1, cpuServeAt: undefined as number | undefined,
};
export const isReferee = () => !!me() && pong.a === me();
export const isSideB = () => !!me() && pong.b === me();
export const isPlayer = () => isReferee() || isSideB();
export const vsComputer = () => pong.b === CPU;
export const pongName = (id: string) => (id === CPU ? `Computer (${pong.level})` : nameFor(id));
export const pongColor = (id: string) => (id === CPU ? "#bfbfc7" : colorFor(id));
const swinging = (start: number, now: number) => now >= start && now - start < PONG.swing * 1000;

// ------------------------------------------------------------------ seats

export function pongPlay() {
  const id = me();
  if (!id || !inRoom() || isPlayer()) return;
  if (!pong.a) { pong.a = id; send({ t: "pongSeat", side: "A" }, true); }
  else if (!pong.b || vsComputer()) { pong.b = id; send({ t: "pongSeat", side: "B" }, true); }
  else return;
  seatsChanged(true);
}
/** I play the computer: I take side A, it takes side B. Works outside a room too. */
export function pongPlayComputer(level: Level) {
  const id = me();
  if (!id || (pong.a && pong.a !== id) || (pong.b && !vsComputer())) return;
  Object.assign(pong, { level, a: id, b: CPU });
  send({ t: "pongSeat", side: "A" }, true);
  startMatch();
}
export function pongLeave() {
  const id = me();
  if (!id || !isPlayer()) return;
  send({ t: "pongLeave" }, true);
  if (vsComputer()) pong.b = undefined;
  playerLeft(id);
}
export function pongAgain() {
  if (!isPlayer() || pong.phase !== "over" || !pong.a || !pong.b) return;
  if (isReferee()) startMatch(); else send({ t: "pongAgain" }, true);
}
function seatsChanged(newPlayer: boolean) {
  if (isReferee() && pong.b && (newPlayer || pong.phase === "lobby" || pong.phase === "over")) startMatch();
}
function startMatch() {
  Object.assign(pong, { scoreA: 0, scoreB: 0, winner: undefined, played: 0, pointAt: undefined, posA: p3(0.1, -0.12, 0), posB: p3(-0.1, LENGTH + 0.12, 0) });
  newServe();
}
/** Serve changes every two points. */
function newServe() {
  const server = idiv(pong.played, 2) % 2 === 0 ? pong.a : pong.b;
  Object.assign(pong, { server, phase: "serving", lastHitter: undefined, here: 0, there: 0, isServe: false, rally: 0,
    cpuServeAt: server === CPU ? tableHost.now() + between(900, 1500) : undefined });
  placeBallWithServer();
  sendTable();
}
function placeBallWithServer() {
  const p = pong.server === pong.a ? pong.posA : pong.posB;
  pong.ball = p3(p.x, pong.server === pong.a ? -0.1 : LENGTH + 0.1, 0.216);
  pong.v = p3(0, 0, 0);
}
function playerLeft(id: string) {
  if (id !== pong.a && id !== pong.b) return;
  const other = id === pong.a ? pong.b : pong.a;
  if ((pong.phase === "playing" || pong.phase === "serving") && other && other !== CPU) { pong.winner = other; pong.phase = "over"; }
  else if (pong.phase !== "over") pong.phase = "lobby";
  if (id === pong.a) pong.a = undefined;
  if (id === pong.b) pong.b = undefined;
  if (!pong.a && pong.b === CPU) pong.b = undefined;
  if (!pong.a && !pong.b) Object.assign(pong, { phase: "lobby", winner: undefined, scoreA: 0, scoreB: 0 });
  if (!pong.a && pong.b) {
    pong.a = pong.b; pong.b = undefined;
    [pong.scoreA, pong.scoreB] = [pong.scoreB, pong.scoreA];
    [pong.posA, pong.posB] = [{ ...pong.posB, y: LENGTH - pong.posB.y }, { ...pong.posA, y: LENGTH - pong.posA.y }];
  }
  if (isReferee()) sendTable();
}
/** Someone left the call, or I did. */
export function pongPeersChanged() {
  for (const id of [pong.a, pong.b]) if (id && id !== me() && id !== CPU && !isPeer(id)) playerLeft(id);
  // Out of a room, only my game against the computer carries on.
  if (!inRoom() && !(isReferee() && vsComputer())) Object.assign(pong, { a: undefined, b: undefined, phase: "lobby", winner: undefined });
}

// ------------------------------------------------------------------ messages

export function pongReceive(m: CallMessage, user: string) {
  const now = tableHost.now();
  switch (m.t) {
    case "pongSeat":
      if (m.side === "A") {
        if (!pong.a || pong.a === user) pong.a = user;
        else if (before(user, pong.a)) { const current = pong.a; pong.a = user; if (!pong.b) pong.b = current; }
        else if (!pong.b || vsComputer()) pong.b = user;
      } else if (!pong.b || pong.b === user || vsComputer()) pong.b = user;
      if (pong.a === pong.b) pong.b = undefined;
      return seatsChanged(true);
    case "pongTable":
      Object.assign(pong, { a: lower(m.left), b: lower(m.right), scoreA: m.scoreL ?? 0, scoreB: m.scoreR ?? 0, winner: lower(m.winner), server: lower(m.server),
        phase: ["serving", "playing", "over"].includes(m.phase ?? "") ? m.phase : "lobby", lastFromRef: now });
      if (m.side && m.side in LEVELS) pong.level = m.side as Level;
      return;
    case "pongBall":
      if (isReferee() || m.bx == null || m.by == null || m.bz == null) return;
      if (pong.phase === "playing" && m.vy != null && m.vz != null && tableHost.hears()) {
        if (m.vy * pong.v.y < 0 || (pong.v.y === 0 && m.vy !== 0)) sounds.bat();
        else if (pong.v.z < 0 && m.vz > 0) sounds.table();
      }
      Object.assign(pong, { ball: p3(m.bx, m.by, m.bz), v: p3(m.vx ?? 0, m.vy ?? 0, m.vz ?? 0), receivedAt: now, lastFromRef: now });
      if (m.x != null && m.y != null) { if (Math.hypot(m.x - pong.posA.x, m.y - pong.posA.y) > 0.002) pong.movedA = now; pong.posA = p3(m.x, m.y, 0); }
      // When B is the computer, the referee sends its spot and swing too.
      if (vsComputer() && m.cx != null && m.cy != null) {
        if (Math.hypot(m.cx - pong.posB.x, m.cy - pong.posB.y) > 0.002) pong.movedB = now;
        pong.posB = p3(m.cx, m.cy, 0);
        if (m.swingingB && !swinging(pong.swingB, now)) pong.swingB = now;
      }
      if (m.swinging && !swinging(pong.swingA, now)) pong.swingA = now;
      return;
    case "pongPlayer":
      if (user !== pong.b || m.x == null || m.y == null) return;
      if (Math.hypot(m.x - pong.posB.x, m.y - pong.posB.y) > 0.002) pong.movedB = now;
      pong.posB = p3(m.x, m.y, 0);
      return;
    case "pongSwing":
      if (user !== pong.b) return;
      if (m.x != null && m.y != null) pong.posB = p3(m.x, m.y, 0);
      pong.swingB = now;
      return;
    case "pongLeave": return playerLeft(user);
    case "pongAgain": if (isReferee() && pong.phase === "over" && pong.b) startMatch();
  }
}
function sendTable() {
  pong.lastTable = tableHost.now();
  send({ t: "pongTable", side: vsComputer() ? pong.level : undefined, left: pong.a, right: pong.b, scoreL: pong.scoreA, scoreR: pong.scoreB, phase: pong.phase, winner: pong.winner, server: pong.server }, true);
}

// ------------------------------------------------------------------ me

/** The pointer moved over the table; my bat follows it, round my end. */
export function pongPointer(p: P3) {
  if (!isPlayer()) return;
  const ref = isReferee(), back = clamp(ref ? p.y : LENGTH - p.y, -0.4, 0.3);
  pong.target = p3(clamp(p.x, -0.8, 0.8), ref ? back : LENGTH - back, 0);
}
/** Click: hit the ball. */
export function pongSwing() {
  if (!isPlayer() || (pong.phase !== "serving" && pong.phase !== "playing")) return;
  const now = tableHost.now();
  if (swinging(isReferee() ? pong.swingA : pong.swingB, now)) return;
  if (isReferee()) pong.swingA = now;
  else { pong.swingB = now; send({ t: "pongSwing", x: pong.posB.x, y: pong.posB.y }, true); }
  sounds.whoosh();
}

// ------------------------------------------------------------------ the clock

function runTo(p: P3, goal: P3, speed: number, dt: number) {
  const dx = goal.x - p.x, dy = goal.y - p.y, d = Math.hypot(dx, dy);
  if (d <= 0.004) return false;
  const step = Math.min(d, speed * dt);
  p.x += (dx / d) * step; p.y += (dy / d) * step;
  return true;
}
/** Sixty times a second or so while anyone sits at the table. */
export function pongStep() {
  const now = tableHost.now(), dt = clamp((now - pong.lastStep) / 1000, 0, 0.05);
  pong.lastStep = now;
  if (!pong.a && !pong.b) return;
  if (pong.target && isPlayer() && runTo(isReferee() ? pong.posA : pong.posB, pong.target, PONG.batSpeed, dt)) { if (isReferee()) pong.movedA = now; else pong.movedB = now; }
  if (isReferee()) {
    if (vsComputer()) computerStep(dt, now);
    return refereeStep(dt, now);
  }
  if (isSideB() && now - pong.lastSent > 1000 / 30) { pong.lastSent = now; send({ t: "pongPlayer", x: pong.posB.x, y: pong.posB.y }, false); }
  if ((pong.phase === "playing" || pong.phase === "serving") && now - pong.lastFromRef > 4000 && pong.a) playerLeft(pong.a);
}

/** The computer player: side B, run by the referee. */
function computerStep(dt: number, now: number) {
  const l = LEVELS[pong.level], coming = pong.phase === "playing" && !!pong.lastHitter && pong.lastHitter !== CPU;
  if (now >= pong.cpuNextLook) {
    pong.cpuNextLook = now + l.reaction * 1000;
    if (coming && pong.v.y > 0.01) {
      // Where will the ball be when it comes off the table?
      const depth = LENGTH + 0.1, t = Math.max(0, (depth - pong.ball.y) / pong.v.y);
      pong.cpuGoal = p3(pong.ball.x + pong.v.x * t + between(-0.05, 0.05) * (1.2 - l.speed), depth, 0);
    } else pong.cpuGoal = p3(0, LENGTH + 0.12, 0);
  }
  if (runTo(pong.posB, pong.cpuGoal, PONG.batSpeed * 0.5 * l.speed, dt)) pong.movedB = now;
  if (pong.phase === "serving" && pong.server === CPU && pong.cpuServeAt !== undefined && now >= pong.cpuServeAt) { pong.cpuServeAt = undefined; pong.swingB = now; }
  if (!coming || swinging(pong.swingB, now)) return;
  if (pong.cpuDecided !== pong.rally) { pong.cpuDecided = pong.rally; pong.cpuMiss = Math.random() < l.miss; }
  if (!pong.cpuMiss && pong.there > 0 && Math.hypot(pong.ball.x - pong.posB.x, pong.ball.y - pong.posB.y) < PONG.reach * 0.75 && pong.ball.z < PONG.reachHeight) pong.swingB = now;
}

function refereeStep(dt: number, now: number) {
  if (pong.phase === "serving") {
    placeBallWithServer();
    if (pong.server && swinging(pong.server === pong.a ? pong.swingA : pong.swingB, now)) { serve(pong.server); pong.phase = "playing"; sendTable(); }
  } else if (pong.phase === "playing") {
    if (pong.pointAt !== undefined) { if (now >= pong.pointAt) { pong.pointAt = undefined; finishPoint(); } }
    else {
      physics(dt);
      tryHit(pong.a, pong.posA, pong.swingA, now);
      tryHit(pong.b, pong.posB, pong.swingB, now);
    }
  }
  if (now - pong.lastSent > 1000 / 30) {
    pong.lastSent = now;
    send({ t: "pongBall", bx: pong.ball.x, by: pong.ball.y, bz: pong.ball.z, vx: pong.v.x, vy: pong.v.y, vz: pong.v.z, x: pong.posA.x, y: pong.posA.y, swinging: swinging(pong.swingA, now),
      ...(vsComputer() ? { cx: pong.posB.x, cy: pong.posB.y, swingingB: swinging(pong.swingB, now) } : {}) }, false);
  }
  if (now - pong.lastTable > 1000) sendTable();
}

function physics(dt: number) {
  const { ball, v } = pong, before = ball.y;
  ball.x += v.x * dt; ball.y += v.y * dt;
  v.z -= PONG.gravity * dt; ball.z += v.z * dt;
  const hitter = pong.lastHitter, receiver = hitter === pong.a ? pong.b : pong.a;
  if ((before - NET) * (ball.y - NET) < 0 && ball.z < PONG.netHeight && ball.z > PONG.floor && Math.abs(ball.x) < 0.6) {
    pong.v = p3(0, -v.y * 0.1, 0);
    ball.y = before;
    return endPoint(receiver);
  }
  if (ball.z <= 0 && v.z < 0 && ball.z > -0.12 && Math.abs(ball.x) <= 0.51 && ball.y >= -0.01 && ball.y <= LENGTH + 0.01) {
    ball.z = 0;
    v.z *= -PONG.bounce; v.x *= PONG.drag; v.y *= PONG.drag;
    sounds.table();
    if ((hitter === pong.a) === ball.y > NET) pong.there++; else pong.here++;
    // A serve bounces once on the server's side first; anything else only on the other.
    if (pong.here > (pong.isServe ? 1 : 0)) return endPoint(receiver);
    if (pong.isServe && pong.there === 1 && pong.here === 0) return endPoint(receiver);
    if (pong.there >= 2) return endPoint(hitter);
  }
  if (ball.z < PONG.floor || ball.y < -1.2 || ball.y > LENGTH + 1.2 || Math.abs(ball.x) > 1.5) endPoint(pong.there > 0 ? hitter : receiver);
}

function tryHit(player: string | undefined, pos: P3, start: number, now: number) {
  // Only once it has bounced on my side.
  if (!player || !swinging(start, now) || pong.lastHitter === player || pong.there !== 1 || pong.pointAt !== undefined) return;
  const { ball } = pong, dx = ball.x - pos.x;
  if (Math.hypot(dx, ball.y - pos.y) >= PONG.reach || ball.z >= PONG.reachHeight) return;
  // An early swing pulls it one way, a late one the other; so does hitting it off the middle of the bat.
  const timing = (now - start) / (PONG.swing * 1000) - 0.5;
  const tx = player === CPU ? (pong.posA.x > 0 ? -1 : 1) * LEVELS[pong.level].aim + between(-0.08, 0.08) : ball.x * 0.3 + timing * 0.7 + dx * 1.6 + between(-0.04, 0.04);
  hit(player, clamp(tx, -0.44, 0.44));
}
/** Down on my own side, over the net, and down on the other. */
function serve(player: string) {
  pong.v = p3((-pong.ball.x * 0.6 + between(-0.12, 0.12) - pong.ball.x) / 1.05, player === pong.a ? 1.404 : -1.404, -0.29);
  begin(player, true);
}
function hit(player: string, tx: number) {
  const { x, y } = pong.ball, ty = player === pong.a ? LENGTH - 0.34 : 0.34;
  // Every hit in a rally is a little quicker.
  const time = Math.max(0.54, 0.86 * Math.pow(0.96, pong.rally));
  pong.ball.z = Math.max(pong.ball.z, 0.12);
  pong.v = p3((tx - x) / time, (ty - y) / time, (0.5 * PONG.gravity * time * time - pong.ball.z) / time);
  begin(player, false);
}
function begin(player: string, isServe: boolean) {
  Object.assign(pong, { rally: pong.rally + 1, lastHitter: player, here: 0, there: 0, isServe });
  sounds.bat();
}
function endPoint(winner?: string) {
  if (pong.pointAt !== undefined) return;
  pong.pointTo = winner;
  pong.pointAt = tableHost.now() + 800;
}
function finishPoint() {
  if (pong.pointTo === pong.a) pong.scoreA++; else pong.scoreB++;
  pong.played++;
  if (pong.scoreA < PONG.win && pong.scoreB < PONG.win) return newServe();
  pong.phase = "over";
  pong.winner = pong.scoreA > pong.scoreB ? pong.a : pong.b;
  sendTable();
}

/** Where to draw the ball: the referee's own, or the last update carried forward. */
export function ballNow(now = tableHost.now()): P3 {
  const { ball: b, v } = pong;
  if (isReferee() || pong.phase !== "playing") return b;
  const t = Math.min((now - pong.receivedAt) / 1000, 0.15), z = b.z + v.z * t - 0.5 * PONG.gravity * t * t;
  return p3(b.x + v.x * t, b.y + v.y * t, b.z >= 0 && Math.abs(b.x) < 0.5 && b.y > 0 && b.y < LENGTH ? Math.max(0, z) : z);
}
/** How far into a swing someone is, 0 to 1. */
export function swingAt(id?: string, now = tableHost.now()): number | undefined {
  const start = id && id === pong.a ? pong.swingA : id && id === pong.b ? pong.swingB : -1e9;
  return swinging(start, now) ? (now - start) / (PONG.swing * 1000) : undefined;
}

// ------------------------------------------------------------------ in the room

// From table points to the floor plan. Players see themselves at the near end.
const FAR = 139, NEAR = 181, HALF_FAR = 20, HALF_NEAR = 26, RISE = 44, MIDDLE = left(2) + 100;
/** What the close-up picture covers. */
export const CLOSE = { x: MIDDLE - 52, y: 100, w: 104, h: 118 };
const halfAt = (y: number) => HALF_FAR + ((y - FAR) * (HALF_NEAR - HALF_FAR)) / (NEAR - FAR);
export function tablePoint(p: P3, flipped: boolean): P {
  const along = flipped ? LENGTH - p.y : p.y, across = flipped ? -p.x : p.x, y = NEAR - (along * (NEAR - FAR)) / LENGTH;
  return { x: MIDDLE + across * 2 * halfAt(y), y: y - p.z * RISE };
}
/** The way back, for the pointer. */
export function overTable(q: P, flipped: boolean): P3 {
  const along = ((NEAR - q.y) / (NEAR - FAR)) * LENGTH, across = (q.x - MIDDLE) / (2 * halfAt(clamp(q.y, FAR - 12, NEAR + 12)));
  return flipped ? p3(-across, LENGTH - along, 0) : p3(across, along, 0);
}
/** Players stand a little to the side of their bat. */
export const feetAt = (p: P3, near: boolean, flipped: boolean): P => ({ x: clamp(tablePoint(p, flipped).x + (near ? -10 : 10), MIDDLE - 33, MIDDLE + 33), y: near ? 211 : 134 });

// ------------------------------------------------------------------ pictures

const line = 0x3e2a20, white = 0xf6f2e6, int = Math.trunc;

/** `k` pixels to one of the plan's; its left top corner is the close-up's. */
function paint(m: Pix, k: number, detailed: boolean) {
  const cx = (MIDDLE - CLOSE.x) * k, y0 = (FAR - CLOSE.y) * k, y1 = (NEAR - CLOSE.y) * k, e = detailed ? 2 : 1;
  const half = (y: number) => Math.round(halfAt(y / k + CLOSE.y) * k);
  // Legs and the shade under it
  const wood = CHRISTMAS ? 0x8a5530 : 0xab8659, foot = y1 + 11 * k, w = half(y1);
  m.ellipse(cx, foot - k, w - 2 * k, 2 * k, 0x3a1a10);
  for (const side of [-1, 1]) {
    const x = cx + side * (w - 5 * k) - (side > 0 ? 3 * k : 0);
    m.rect(x - e, y1, 3 * k + 2 * e, foot - y1 + e, line); m.rect(x, y1, 3 * k, foot - y1, wood); m.rect(x, y1, k, foot - y1, mix(wood, 0xffffff, 0.2));
  }
  m.rect(cx - w - e, y1, w * 2 + 2 * e, 4 * k + e, line); m.rect(cx - w, y1, w * 2, 4 * k, wood); m.rect(cx - w, y1, w * 2, k, 0x24604a);
  if (CHRISTMAS) for (let x = cx - w + 2 * k; x < cx + w - 2 * k; x += 6 * k) { m.rect(x, y1 + 2 * k, 2 * k, k, 0xa8323a); m.rect(x + 3 * k, y1 + 2 * k, k, k, 0xe8b84a); }
  // The top, its white edge and middle line
  m.rect(cx - half(y0) - e, y0 - e, half(y0) * 2 + 2 * e, e, line);
  for (let y = y0; y < y1; y++) {
    const h = half(y), edge = y < y0 + e || y >= y1 - e;
    m.rect(cx - h - e, y, h * 2 + 2 * e, 1, line);
    m.rect(cx - h, y, h * 2, 1, edge ? white : mix(0x3f9470, 0x2f7d5a, (y - y0) / (y1 - y0)));
    if (!edge) { m.rect(cx - h, y, e, 1, white); m.rect(cx + h - e, y, e, 1, white); m.rect(cx - (detailed ? 1 : 0), y, detailed ? 2 : 1, 1, white, 0.8); }
  }
  if (detailed) for (let i = 0; i < 3; i++) for (let y = y0 + 8; y < y1 - 8; y += 2) m.rect(cx - half(y) + 24 + i * 46 + idiv(y1 - y, 4), y, 12, 1, 0xffffff, 0.05);
}
function net(m: Pix, k: number, detailed: boolean) {
  const cx = (MIDDLE - CLOSE.x) * k, y = ((NEAR + FAR) / 2 - CLOSE.y) * k, h = (halfAt((NEAR + FAR) / 2) + 2) * k, tall = int(PONG.netHeight * RISE * k);
  m.rect(cx - h, y, h * 2, detailed ? 3 : 1, 0x153a2b, 0.45);
  for (let yy = y - tall; yy < y; yy++) for (let x = cx - h; x < cx + h; x++) if (detailed ? x % 4 === 0 || yy % 4 === 0 : (x + yy) % 2 === 0) m.rect(x, yy, 1, 1, 0x1f2b2a);
  m.rect(cx - h, y - tall - (detailed ? 1 : 0), h * 2, detailed ? 4 : 1, 0xffffff);
  for (const x of [cx - h - idiv(k, 2), cx + h - idiv(k, 2)]) m.rect(x, y - tall - idiv(k, 2), k, tall + k, 0x4a4648);
}

const kept = new Map<string, Pix>();
function keep(key: string, draw: () => Pix) { let hit = kept.get(key); if (!hit) kept.set(key, (hit = draw())); return hit; }
/** The table as it stands in the room: the size of the close-up's area, one pixel to one. */
export const smallTable = () => keep("small", () => { const m = new Pix(CLOSE.w, CLOSE.h); paint(m, 1, false); net(m, 1, false); return m; });
/** With two bats and a ball on it, while nobody plays. */
export const resting = () => keep("resting", () => {
  const m = new Pix(CLOSE.w, CLOSE.h), cx = CLOSE.w / 2;
  m.blit(smallTable(), 0, 0);
  for (const [x, y, c] of [[cx - 15, 70, 0xc23a44], [cx + 7, 48, 0x35302f]]) { m.ellipse(x, y, 3, 2, c); m.rect(x + 3, y, 4, 1, 0xd6a56a); }
  m.rect(cx + 2, 72, 2, 2, 0xffffff);
  return m;
});

export const K = 4;
const bigTable = () => keep("big", () => { const m = new Pix(CLOSE.w * K, CLOSE.h * K); paint(m, K, true); return m; });
const bigNet = () => keep("net", () => { const m = new Pix(CLOSE.w * K, CLOSE.h * K); net(m, K, true); return m; });

/** A bat in someone's hand; `swing` 0 to 1 while they hit. */
function bat(m: Pix, x: number, y: number, r: number, c: number, near: boolean, swing?: number) {
  const q = swing === undefined ? 0 : Math.sin(swing * Math.PI), push = int(q * r * 0.9);
  x -= int(q * r * 0.4); y += near ? -push : push;
  const wide = Math.max(idiv(r, 2), r - int(q * r * 0.35)), hx = x + idiv(r, 4) - idiv(r, 6);
  for (let i = 0; i < r + 3; i++) { m.rect(hx + idiv(i, 3), y + r - 3 + i, Math.max(3, idiv(r, 3)), 1, line); m.rect(hx + idiv(i, 3) + 1, y + r - 3 + i, Math.max(1, idiv(r, 3) - 2), 1, 0xe0b077); }
  m.ellipse(x, y, wide + 1, r + 1, line); m.ellipse(x, y, wide, r, c); m.ellipse(x - idiv(wide, 4), y - idiv(r, 4), idiv(wide, 2), idiv(r, 2), 0xffffff, 0.14);
}

/** Four times the detail, with the bats, the ball and whoever is at the near end. */
export function drawClose(m: Pix, player?: { pic: Pix; at: P }) {
  const flipped = isSideB(), both = !!pong.a && !!pong.b, now = tableHost.now();
  const at = (p: P3) => { const q = tablePoint(p, flipped); return { x: Math.round((q.x - CLOSE.x) * K), y: Math.round((q.y - CLOSE.y) * K) }; };
  const b = ballNow(now), live = both && (pong.phase === "serving" || pong.phase === "playing"), fromMe = flipped ? LENGTH - b.y : b.y;
  const [nearPos, farPos, nearId, farId] = flipped ? [pong.posB, pong.posA, pong.b, pong.a] : [pong.posA, pong.posB, pong.a, pong.b];
  const ball = () => {
    if (!live) return;
    const r = fromMe > NET ? 4 : 5, p = at(b);
    if (Math.abs(b.x) < 0.5 && b.y > 0 && b.y < LENGTH && b.z > -0.02) { const s = at(p3(b.x, b.y, 0)); m.ellipse(s.x, s.y, r + 1, 2, 0x0d2a1f, 0.45); }
    m.ellipse(p.x, p.y - r, r + 1, r + 1, line); m.ellipse(p.x, p.y - r, r, r, 0xfff4d8); m.ellipse(p.x - 1, p.y - r - 1, idiv(r, 2), idiv(r, 2), 0xffffff);
  };
  m.g.clearRect(0, 0, m.w, m.h);
  if (fromMe > LENGTH + 0.03) ball(); // behind the table
  if (both) { const p = at(p3(farPos.x, farPos.y, 0.16)); bat(m, p.x, p.y, 14, 0x35302f, false, swingAt(farId, now)); }
  m.blit(bigTable(), 0, 0);
  if (fromMe > NET && fromMe <= LENGTH + 0.03) ball();
  m.blit(bigNet(), 0, 0);
  if (player) m.blit(player.pic.bigger(K), int(player.at.x - CLOSE.x) * K, int(player.at.y - CLOSE.y) * K);
  if (both) { const p = at(p3(nearPos.x, nearPos.y, 0.12)); bat(m, p.x, p.y, 19, 0xc23a44, true, swingAt(nearId, now)); }
  if (fromMe <= NET) ball();
  if (both) return;
  // Nobody plays yet
  const cx = m.w / 2;
  bat(m, cx - 56, 280, 13, 0xc23a44, true); bat(m, cx + 36, 190, 11, 0x35302f, true);
  m.ellipse(cx + 10, 292, 6, 5, line); m.ellipse(cx + 10, 292, 5, 4, 0xfff4d8);
}

/** The match as it looks from across the room. */
export function drawMatch(m: Pix, t: number) {
  if (!pong.a || !pong.b) { if (pong.a || pong.b) drawWaiting(m, MIDDLE, 124, 0xffffff, t); return; }
  const flipped = isSideB();
  drawCourtScore(m, MIDDLE, 187, flipped ? pong.scoreB : pong.scoreA, flipped ? pong.scoreA : pong.scoreB);
  if (pong.phase !== "playing" && pong.phase !== "serving") return;
  const b = ballNow(), at = tablePoint(b, flipped), shade = tablePoint(p3(b.x, b.y, 0), flipped);
  if (Math.abs(b.x) < 0.5 && b.y > 0 && b.y < LENGTH) m.rect(int(shade.x) - 1, int(shade.y), 2, 1, 0x0d2a1f, 0.5);
  m.rect(int(at.x) - 1, int(at.y) - 2, 2, 2, 0xffffff);
}
/** The small bat of someone at the table. */
export function smallBat(m: Pix, x: number, y: number, near: boolean, swing?: number) {
  const q = swing === undefined ? 0 : Math.sin(swing * Math.PI), bx = x + (near ? 10 : -10) - int(q * 3) * (near ? 1 : -1), by = y - 14 - int(q * 4);
  m.rect(bx - 1, by + 2, 2, 4, 0xd6a56a); m.ellipse(bx, by, 4, 4, line); m.ellipse(bx, by, 3, 3, near ? 0xc23a44 : 0x55504e);
}
