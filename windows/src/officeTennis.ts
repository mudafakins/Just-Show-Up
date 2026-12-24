// Tennis on the court in Room 3, the same game (and the same messages) as the Mac app's
// Tennis.swift, so Mac and Windows players play together.
import { before, blip, colorFor, inRoom, isPeer, lower, me, nameFor, sendCall as send, type CallMessage as Msg } from "./officeCall";

// ------------------------------------------------------------------ tennis
// Same rules as Tennis.swift: side A referees (and runs the computer player when B
// is the computer), side B sends where they stand and when they swing.

export const C = { length: 2.2, net: 1.1, netH: 0.07, service: 0.55, g: 2.4, reach: 0.2, reachH: 0.5, swing: 0.3, run: 2.1, win: 11 };
export const CPU = "c0c0c0c0-0000-4000-8000-000000000001";
export type Level = "Easy" | "Medium" | "Hard";
const LEVELS: Record<Level, { speed: number; reaction: number; miss: number; lob: number; aim: number }> = {
  Easy: { speed: 0.55, reaction: 0.35, miss: 0.25, lob: 0.05, aim: 0.15 },
  Medium: { speed: 0.8, reaction: 0.2, miss: 0.12, lob: 0.2, aim: 0.28 },
  Hard: { speed: 1, reaction: 0.1, miss: 0.05, lob: 0.35, aim: 0.4 },
};
type P3 = { x: number; y: number; z: number };
export const ten = {
  a: undefined as string | undefined, b: undefined as string | undefined,
  scoreA: 0, scoreB: 0, phase: "lobby", winner: undefined as string | undefined, server: undefined as string | undefined, level: "Medium" as Level,
  ball: { x: 0, y: 0.2, z: 0.2 } as P3, v: { x: 0, y: 0, z: 0 } as P3,
  posA: { x: 0.1, y: -0.15, z: 0 } as P3, posB: { x: -0.1, y: 2.35, z: 0 } as P3, movedA: 0, movedB: 0,
  target: undefined as P3 | undefined, swingA: 0, swingB: 0, lobA: false, lobB: false,
  lastHitter: undefined as string | undefined, bounces: 0, rally: 0, pointAt: 0, pointTo: undefined as string | undefined,
  receivedAt: 0, lastFromRef: 0, lastSent: 0, lastTable: 0, played: 0,
  cpuGoal: { x: 0, y: 2.35, z: 0 } as P3, cpuNextLook: 0, cpuMiss: false, cpuDecided: -1, cpuServeAt: 0,
};
export const tenRef = () => !!me() && ten.a === me();
export const tenB = () => !!me() && ten.b === me();
export const tenPlayer = () => tenRef() || tenB();
export const vsCPU = () => ten.b === CPU;
const swinging = (start: number, now: number) => start > 0 && now - start < C.swing * 1000;
export const tenName = (id: string) => (id === CPU ? `Computer (${ten.level})` : nameFor(id));
export const tenColor = (id: string) => (id === CPU ? "#bfbfc7" : colorFor(id));

export function tenPlay() {
  const id = me(); if (!id || !inRoom() || tenPlayer()) return;
  if (!ten.a) { ten.a = id; send({ t: "tennisSeat", side: "A" }, true); }
  else if (!ten.b || vsCPU()) { ten.b = id; send({ t: "tennisSeat", side: "B" }, true); }
  else return;
  tenSeats(true);
}
export function tenPlayComputer(level: Level) {
  const id = me(); if (!id || (ten.a && ten.a !== id) || (ten.b && !vsCPU())) return;
  Object.assign(ten, { level, a: id, b: CPU });
  send({ t: "tennisSeat", side: "A" }, true);
  tenStart();
}
function tenSeats(newPlayer: boolean) { if (tenRef() && ten.b && (newPlayer || ten.phase === "lobby" || ten.phase === "over")) tenStart(); }
function tenStart() {
  Object.assign(ten, { scoreA: 0, scoreB: 0, winner: undefined, played: 0, posA: { x: 0.1, y: -0.15, z: 0 }, posB: { x: -0.1, y: C.length + 0.15, z: 0 } });
  tenServe();
}
function tenServe() {
  ten.server = Math.floor(ten.played / 2) % 2 === 0 ? ten.a : ten.b;
  Object.assign(ten, { phase: "serving", lastHitter: undefined, bounces: 0, rally: 0, cpuServeAt: ten.server === CPU ? performance.now() + 900 + Math.random() * 600 : 0 });
  tenPlaceBall(); tenTable();
}
function tenPlaceBall() { const p = ten.server === ten.a ? ten.posA : ten.posB; ten.ball = { x: p.x + 0.06, y: p.y, z: 0.2 }; ten.v = { x: 0, y: 0, z: 0 }; }
function tenTable() { ten.lastTable = performance.now(); send({ t: "tennisTable", side: vsCPU() ? ten.level : undefined, left: ten.a, right: ten.b, scoreL: ten.scoreA, scoreR: ten.scoreB, phase: ten.phase, winner: ten.winner, server: ten.server }, true); }
function tenLeft(id: string) {
  if (id !== ten.a && id !== ten.b) return;
  const other = id === ten.a ? ten.b : ten.a;
  if ((ten.phase === "playing" || ten.phase === "serving") && other && other !== CPU) { ten.winner = other; ten.phase = "over"; }
  else if (ten.phase !== "over") ten.phase = "lobby";
  if (id === ten.a) ten.a = undefined;
  if (id === ten.b) ten.b = undefined;
  if (!ten.a && ten.b === CPU) ten.b = undefined;
  if (!ten.a && !ten.b) Object.assign(ten, { phase: "lobby", winner: undefined, scoreA: 0, scoreB: 0 });
  if (!ten.a && ten.b) {
    ten.a = ten.b; ten.b = undefined; [ten.scoreA, ten.scoreB] = [ten.scoreB, ten.scoreA];
    [ten.posA, ten.posB] = [{ ...ten.posB, y: C.length - ten.posB.y }, { ...ten.posA, y: C.length - ten.posA.y }];
  }
  if (tenRef()) tenTable();
 
}
export function tenReceive(m: Msg, user: string) {
  const now = performance.now();
  switch (m.t) {
    case "tennisSeat":
      if (m.side === "A") {
        if (!ten.a || ten.a === user) ten.a = user;
        else if (before(user, ten.a)) { const cur = ten.a; ten.a = user; if (!ten.b) ten.b = cur; }
        else if (!ten.b || vsCPU()) ten.b = user;
      } else if (!ten.b || ten.b === user || vsCPU()) ten.b = user;
      if (ten.a === ten.b) ten.b = undefined;
      return tenSeats(true);
    case "tennisTable":
      Object.assign(ten, { a: lower(m.left), b: lower(m.right), scoreA: m.scoreL ?? 0, scoreB: m.scoreR ?? 0, winner: lower(m.winner), server: lower(m.server), phase: m.phase ?? "lobby", lastFromRef: now });
      if (m.side && m.side in LEVELS) ten.level = m.side as Level;
      return
    case "tennisBall":
      if (tenRef() || m.bx == null || m.by == null || m.bz == null) return;
      Object.assign(ten, { ball: { x: m.bx, y: m.by, z: m.bz }, v: { x: m.vx ?? 0, y: m.vy ?? 0, z: m.vz ?? 0 }, receivedAt: now, lastFromRef: now });
      if (m.x != null && m.y != null) { if (Math.hypot(m.x - ten.posA.x, m.y - ten.posA.y) > 0.002) ten.movedA = now; ten.posA = { x: m.x, y: m.y, z: 0 }; }
      if (vsCPU() && m.cx != null && m.cy != null) {
        if (Math.hypot(m.cx - ten.posB.x, m.cy - ten.posB.y) > 0.002) ten.movedB = now;
        ten.posB = { x: m.cx, y: m.cy, z: 0 };
        if (m.lob && !swinging(ten.swingB, now)) ten.swingB = now;
      }
      if (m.swinging && !swinging(ten.swingA, now)) ten.swingA = now;
      return;
    case "tennisPlayer":
      if (user !== ten.b || m.x == null || m.y == null) return;
      if (Math.hypot(m.x - ten.posB.x, m.y - ten.posB.y) > 0.002) ten.movedB = now;
      ten.posB = { x: m.x, y: m.y, z: 0 }; return;
    case "tennisSwing":
      if (user !== ten.b) return;
      if (m.x != null && m.y != null) ten.posB = { x: m.x, y: m.y, z: 0 };
      ten.swingB = now; ten.lobB = !!m.lob; return;
    case "tennisLeave": return tenLeft(user);
    case "tennisAgain": if (tenRef() && ten.phase === "over") tenStart(); return;
  }
}
export function tenPointer(p: P3) {
  if (!tenPlayer()) return;
  const y = tenRef() ? Math.min(Math.max(p.y, -0.4), C.net - 0.12) : Math.min(Math.max(p.y, C.net + 0.12), C.length + 0.4);
  ten.target = { x: Math.min(Math.max(p.x, -0.8), 0.8), y, z: 0 };
}
export function tenSwing(lob: boolean) {
  if (!tenPlayer() || (ten.phase !== "serving" && ten.phase !== "playing")) return;
  const now = performance.now();
  if (tenRef()) { if (!swinging(ten.swingA, now)) { ten.swingA = now; ten.lobA = lob; } }
  else if (!swinging(ten.swingB, now)) { ten.swingB = now; ten.lobB = lob; send({ t: "tennisSwing", x: ten.posB.x, y: ten.posB.y, lob }, true); }
}
function runTo(p: P3, goal: P3, speed: number, dt: number) {
  const dx = goal.x - p.x, dy = goal.y - p.y, d = Math.hypot(dx, dy);
  if (d <= 0.004) return false;
  const s = Math.min(d, speed * dt); p.x += (dx / d) * s; p.y += (dy / d) * s; return true;
}
function tenHit(by: string, lob: boolean, serve: boolean, angle = 0, aimX?: number) {
  const from = ten.ball, towardB = by === ten.a;
  let ty: number, time: number;
  if (serve) { ty = towardB ? C.net + C.service : C.net - C.service; time = 0.95; }
  else if (lob) { ty = towardB ? C.length - 0.18 : 0.18; time = Math.max(1.2, 1.6 * Math.pow(0.98, ten.rally)); }
  else { ty = towardB ? C.length - 0.35 : 0.35; time = Math.max(0.48, 0.95 * Math.pow(0.95, ten.rally)); }
  const tx = serve ? -from.x * 0.5 + (Math.random() - 0.5) * 0.16
    : aimX != null ? Math.max(-0.46, Math.min(0.46, aimX))
    : Math.max(-0.46, Math.min(0.46, from.x * 0.3 + angle + (Math.random() - 0.5) * 0.1));
  ten.rally++;
  const z0 = Math.max(from.z, 0.12);
  ten.v = { x: (tx - from.x) / time, y: (ty - from.y) / time, z: (0.5 * C.g * time * time - z0) / time };
  ten.ball.z = z0; ten.lastHitter = by; ten.bounces = 0; blip();
}
function tenEnd(winner?: string) { if (!ten.pointAt) { ten.pointTo = winner; ten.pointAt = performance.now() + 800; } }
function cpuStep(dt: number, now: number) {
  const L = LEVELS[ten.level];
  const coming = ten.phase === "playing" && !!ten.lastHitter && ten.lastHitter !== CPU;
  if (now >= ten.cpuNextLook) {
    ten.cpuNextLook = now + L.reaction * 1000;
    if (coming && ten.v.y > 0.01) {
      const depth = Math.max(C.net + 0.35, Math.min(C.length + 0.25, ten.ball.y + ten.v.y * 0.9));
      const t = Math.max(0, (depth - ten.ball.y) / ten.v.y);
      const x = ten.ball.x + ten.v.x * t + (Math.random() - 0.5) * 0.1 * (1.2 - L.speed);
      ten.cpuGoal = { x: x - 0.06, y: depth, z: 0 };
    } else ten.cpuGoal = { x: 0, y: C.length + 0.15, z: 0 };
  }
  if (runTo(ten.posB, ten.cpuGoal, C.run * L.speed, dt)) ten.movedB = now;
  if (ten.phase === "serving" && ten.server === CPU && ten.cpuServeAt && now >= ten.cpuServeAt) { ten.cpuServeAt = 0; ten.swingB = now; ten.lobB = false; }
  if (!coming || swinging(ten.swingB, now)) return;
  if (ten.cpuDecided !== ten.rally) { ten.cpuDecided = ten.rally; ten.cpuMiss = Math.random() < L.miss; }
  if (ten.cpuMiss) return;
  if (Math.hypot(ten.ball.x - (ten.posB.x + 0.06), ten.ball.y - ten.posB.y) < C.reach * 0.75 && ten.ball.z < C.reachH) {
    ten.swingB = now;
    const nearNet = ten.posA.y > C.net - 0.5;
    ten.lobB = Math.random() < (nearNet ? L.lob * 2 : L.lob * 0.3);
  }
}
export function tenStep(dt: number, now: number) {
  if (ten.target && tenPlayer()) {
    const p = tenRef() ? ten.posA : ten.posB;
    if (runTo(p, ten.target, C.run, dt)) { if (tenRef()) ten.movedA = now; else ten.movedB = now; }
  }
  if (tenRef()) {
    if (vsCPU()) cpuStep(dt, now);
    if (ten.phase === "serving") {
      tenPlaceBall();
      const swung = ten.server === ten.a ? swinging(ten.swingA, now) : swinging(ten.swingB, now);
      if (swung && ten.server) { tenHit(ten.server, false, true); ten.phase = "playing"; tenTable(); }
    } else if (ten.phase === "playing") {
      if (ten.pointAt) {
        if (now >= ten.pointAt) {
          ten.pointAt = 0;
          if (ten.pointTo === ten.a) ten.scoreA++; else ten.scoreB++;
          ten.played++;
          if (ten.scoreA >= C.win || ten.scoreB >= C.win) { ten.phase = "over"; ten.winner = ten.scoreA > ten.scoreB ? ten.a : ten.b; tenTable(); }
          else tenServe();
        }
      } else {
        const prevY = ten.ball.y, b = ten.ball;
        b.x += ten.v.x * dt; b.y += ten.v.y * dt; ten.v.z -= C.g * dt; b.z += ten.v.z * dt;
        const hitter = ten.lastHitter, receiver = hitter === ten.a ? ten.b : ten.a;
        if ((prevY - C.net) * (b.y - C.net) < 0 && b.z < C.netH) { ten.v = { x: 0, y: -ten.v.y * 0.15, z: 0 }; b.y = prevY; tenEnd(receiver); }
        else if (b.z <= 0 && ten.v.z < 0) {
          b.z = 0; ten.v.z = -ten.v.z * 0.62; ten.v.x *= 0.85; ten.v.y *= 0.85; ten.bounces++;
          const onReceiver = hitter === ten.a ? b.y > C.net : b.y < C.net, inside = Math.abs(b.x) <= 0.5 && b.y >= 0 && b.y <= C.length;
          if (ten.bounces === 1 && !(inside && onReceiver)) tenEnd(receiver);
          else if (ten.bounces >= 2) tenEnd(hitter);
        } else if (ten.bounces >= 1 && (b.y < -1 || b.y > C.length + 1 || Math.abs(b.x) > 1.4)) tenEnd(hitter);
        for (const [id, pos, start, lob] of [[ten.a, ten.posA, ten.swingA, ten.lobA], [ten.b, ten.posB, ten.swingB, ten.lobB]] as [string | undefined, P3, number, boolean][]) {
          if (!id || !swinging(start, now) || ten.lastHitter === id || ten.pointAt) continue;
          const dx = b.x - (pos.x + 0.06), dy = b.y - pos.y;
          if (Math.hypot(dx, dy) < C.reach && b.z < C.reachH) {
            const timing = (now - start) / (C.swing * 1000) - 0.5;
            const aimX = id === CPU ? (ten.posA.x > 0 ? -1 : 1) * LEVELS[ten.level].aim + (Math.random() - 0.5) * 0.2 : undefined;
            tenHit(id, lob, false, timing * 0.9 - dx * 1.5, aimX);
          }
        }
      }
    }
    if (now - ten.lastSent > 1000 / 30) {
      ten.lastSent = now;
      send({ t: "tennisBall", bx: ten.ball.x, by: ten.ball.y, bz: ten.ball.z, vx: ten.v.x, vy: ten.v.y, vz: ten.v.z, x: ten.posA.x, y: ten.posA.y, swinging: swinging(ten.swingA, now),
        ...(vsCPU() ? { cx: ten.posB.x, cy: ten.posB.y, lob: swinging(ten.swingB, now) } : {}) }, false);
    }
    if (now - ten.lastTable > 1000) tenTable();
  } else {
    if (tenB() && now - ten.lastSent > 1000 / 30) { ten.lastSent = now; send({ t: "tennisPlayer", x: ten.posB.x, y: ten.posB.y }, false); }
    if ((ten.phase === "playing" || ten.phase === "serving") && now - ten.lastFromRef > 4000 && ten.a) tenLeft(ten.a);
  }
}
export function tenBallNow(now: number): P3 {
  if (tenRef() || ten.phase !== "playing") return ten.ball;
  const t = Math.min((now - ten.receivedAt) / 1000, 0.15);
  return { x: ten.ball.x + ten.v.x * t, y: ten.ball.y + ten.v.y * t, z: Math.max(0, ten.ball.z + ten.v.z * t - 0.5 * C.g * t * t) };
}

/** A simple perspective from behind the near baseline (B sees the court turned round). */
export const PW = 256, PH = 190;
export function projection(W: number, H: number, flipped: boolean) {
  const c = 1.6, nearY = H * 0.95, farY = H * 0.2;
  const k = (nearY - farY) / (1 / (c - 0.45) - 1 / (C.length + 0.45 + c));
  const horizon = nearY - k / (c - 0.45), widthPx = W * 0.62;
  const fy = (y: number) => (flipped ? C.length - y : y);
  return {
    point(p: P3) { const x = flipped ? -p.x : p.x, y = fy(p.y), s = c / (y + c); return { x: W / 2 + x * widthPx * s, y: horizon + k / (y + c) - p.z * H * 0.55 * s }; },
    scale(y: number) { return c / (fy(y) + c); },
    ground(qx: number, qy: number): P3 {
      const yy = k / Math.max(1, qy - horizon) - c, s = c / (yy + c), xx = (qx - W / 2) / (widthPx * s);
      return flipped ? { x: -xx, y: C.length - yy, z: 0 } : { x: xx, y: yy, z: 0 };
    },
  };
}

// Original pixel art: a 12 × 14 player (h hair, s skin, b shirt, d shirt shade, w shorts, k shoes).
const STAND = ["....hhhh....", "...hhhhhh...", "...hssssh...", "....ssss....", "...bbbbbb...", "..bbbbbbbb..", "..sbbddbbs..",
  "..sbbbbbbs..", "...bbbbbb...", "...wwwwww...", "...ww..ww...", "...ss..ss...", "...ss..ss...", "...kk..kk..."];
const RUN_A = [...STAND.slice(0, 10), "..ww....ww..", "..ss....ss..", ".ss......ss.", ".kk......kk."];
const RUN_B = [...STAND.slice(0, 10), "....wwww....", "....s..s....", "....s..s....", "....kk.kk..."];
const DIGITS: Record<string, string[]> = {
  "0": ["###", "#.#", "#.#", "#.#", "###"], "1": [".#.", "##.", ".#.", ".#.", "###"], "2": ["###", "..#", "###", "#..", "###"],
  "3": ["###", "..#", ".##", "..#", "###"], "4": ["#.#", "#.#", "###", "..#", "..#"], "5": ["###", "#..", "###", "..#", "###"],
  "6": ["###", "#..", "###", "#.#", "###"], "7": ["###", "..#", ".#.", ".#.", ".#."], "8": ["###", "#.#", "###", "#.#", "###"], "9": ["###", "#.#", "###", "..#", "###"],
};
const pixelCanvas = document.createElement("canvas");
pixelCanvas.width = PW; pixelCanvas.height = PH;
const pc = pixelCanvas.getContext("2d")!;
function shade(hex: string, k: number) {
  const n = parseInt(hex.replace("#", "").slice(0, 6), 16);
  return `rgb(${Math.round(((n >> 16) & 255) * k)},${Math.round(((n >> 8) & 255) * k)},${Math.round((n & 255) * k)})`;
}

export function drawTennis(g: CanvasRenderingContext2D, W: number, H: number) {
  const now = performance.now(), proj = projection(PW, PH, tenB());
  const px = (x: number, y: number, w: number, h: number, c: string) => { pc.fillStyle = c; pc.fillRect(Math.round(x), Math.round(y), w, h); };
  const gp = (x: number, y: number) => proj.point({ x, y, z: 0 });
  const poly = (pts: [number, number][], c: string) => {
    pc.beginPath(); pts.forEach(([x, y], i) => { const q = gp(x, y); i ? pc.lineTo(Math.round(q.x), Math.round(q.y)) : pc.moveTo(Math.round(q.x), Math.round(q.y)); });
    pc.closePath(); pc.fillStyle = c; pc.fill();
  };
  const line = (a: { x: number; y: number }, b: { x: number; y: number }, c: string) => {
    let x0 = Math.round(a.x), y0 = Math.round(a.y); const x1 = Math.round(b.x), y1 = Math.round(b.y);
    const dx = Math.abs(x1 - x0), sx = x0 < x1 ? 1 : -1, dy = -Math.abs(y1 - y0), sy = y0 < y1 ? 1 : -1;
    let err = dx + dy; pc.fillStyle = c;
    for (;;) { pc.fillRect(x0, y0, 1, 1); if (x0 === x1 && y0 === y1) break; const e2 = 2 * err; if (e2 >= dy) { err += dy; x0 += sx; } if (e2 <= dx) { err += dx; y0 += sy; } }
  };
  px(0, 0, PW, PH, "rgb(10,16,13)");
  const crowdBottom = Math.round(gp(0, tenB() ? -0.45 : C.length + 0.45).y) - 2;
  for (let row = 0; row < crowdBottom; row += 4) for (let col = ((row / 4) % 2) * 3; col < PW; col += 6) px(col, row, 2, 2, "rgb(30,38,52)");
  poly([[-0.85, -0.45], [0.85, -0.45], [0.85, C.length + 0.45], [-0.85, C.length + 0.45]], "rgb(150,82,46)");
  poly([[-0.5, 0], [0.5, 0], [0.5, C.length], [-0.5, C.length]], "rgb(46,140,74)");
  const white = "rgb(240,240,235)";
  for (const [p, q] of [[[-0.5, 0], [0.5, 0]], [[0.5, 0], [0.5, C.length]], [[0.5, C.length], [-0.5, C.length]], [[-0.5, C.length], [-0.5, 0]],
    [[-0.5, C.net - C.service], [0.5, C.net - C.service]], [[-0.5, C.net + C.service], [0.5, C.net + C.service]],
    [[0, C.net - C.service], [0, C.net + C.service]], [[0, 0], [0, 0.05]], [[0, C.length], [0, C.length - 0.05]]] as [number, number][][]) line(gp(p[0], p[1]), gp(q[0], q[1]), white);
  const b = tenBallNow(now), ballFar = tenB() ? b.y < C.net : b.y > C.net;
  const drawBall = () => {
    if (ten.phase !== "serving" && ten.phase !== "playing") return;
    const size = proj.scale(b.y) > 0.75 ? 3 : 2, sh = gp(b.x, b.y), c = proj.point(b);
    px(Math.floor(sh.x) - Math.floor(size / 2) - 1, Math.floor(sh.y), size + 2, 1, "rgb(20,60,34)");
    px(Math.floor(c.x) - Math.floor(size / 2), Math.floor(c.y) - size, size, size, "rgb(226,248,92)");
  };
  const far: [string | undefined, P3] = tenB() ? [ten.a, ten.posA] : [ten.b, ten.posB];
  const near: [string | undefined, P3] = tenB() ? [ten.b, ten.posB] : [ten.a, ten.posA];
  if (far[0]) drawPlayer(proj, far[0], far[1], now, px);
  if (ballFar) drawBall();
  // Seen from side B the court is mirrored, so sort the posts into screen left and right.
  const p1 = gp(-0.6, C.net), p2 = gp(0.6, C.net);
  const [nl, nr] = p1.x <= p2.x ? [p1, p2] : [p2, p1];
  const top = Math.round(proj.point({ x: -0.6, y: C.net, z: C.netH }).y);
  const netHeight = Math.max(4, Math.round(nl.y) - top);
  for (let x = Math.floor(nl.x); x <= Math.floor(nr.x); x++) for (let y = top; y < top + netHeight; y++) if ((x + y) % 2 === 0) px(x, y, 1, 1, "rgb(20,24,22)");
  px(Math.floor(nl.x), top - 1, Math.floor(nr.x - nl.x) + 1, 2, white);
  px(Math.floor(nl.x) - 1, top - 2, 2, netHeight + 2, "rgb(90,90,96)"); px(Math.floor(nr.x), top - 2, 2, netHeight + 2, "rgb(90,90,96)");
  if (!ballFar) drawBall();
  if (near[0]) drawPlayer(proj, near[0], near[1], now, px);
  const [left, right] = tenB() ? [ten.scoreB, ten.scoreA] : [ten.scoreA, ten.scoreB];
  const number = (s: string, x: number) => [...s].forEach((ch, i) => DIGITS[ch]?.forEach((row, r) => [...row].forEach((cell, k) => cell === "#" && px(x + i * 8 + k * 2, 6 + r * 2, 2, 2, "#fff"))));
  number(String(left).padStart(2, "0"), 8);
  number(String(right).padStart(2, "0"), PW - 8 - 14);
  // Show the small picture with big square pixels.
  g.imageSmoothingEnabled = false;
  g.drawImage(pixelCanvas, 0, 0, W, H);
}
function drawPlayer(proj: ReturnType<typeof projection>, id: string, pos: P3, now: number, px: (x: number, y: number, w: number, h: number, c: string) => void) {
  const scale = proj.scale(pos.y) > 0.75 ? 2 : 1, feet = proj.point(pos), shirt = tenColor(id);
  const palette: Record<string, string> = { h: "rgb(64,41,26)", s: "rgb(242,194,153)", b: shade(shirt, 1), d: shade(shirt, 0.7), w: "rgb(242,242,242)", k: "rgb(38,38,46)" };
  const moved = id === ten.a ? ten.movedA : ten.movedB;
  const frame = now - moved < 120 ? (Math.floor(now / 125) % 2 === 0 ? RUN_A : RUN_B) : STAND;
  const w = 12 * scale, h = 14 * scale, x0 = Math.round(feet.x) - w / 2, y0 = Math.round(feet.y) - h;
  px(x0 + scale, Math.floor(feet.y), w - 2 * scale, Math.max(1, scale), "rgb(16,52,28)");
  frame.forEach((row, r) => [...row].forEach((cell, k) => palette[cell] && px(x0 + k * scale, y0 + r * scale, scale, scale, palette[cell])));
  const side = proj.point({ x: pos.x + 0.06, y: pos.y, z: 0 }).x >= feet.x ? 1 : -1;
  const hand = { x: x0 + (side > 0 ? 10 : 1) * scale, y: y0 + 7 * scale };
  const start = id === ten.a ? ten.swingA : ten.swingB;
  let head: { x: number; y: number };
  if (swinging(start, now)) {
    const p = (now - start) / (C.swing * 1000);
    head = p < 0.3 ? { x: hand.x + side * scale, y: hand.y - 6 * scale } : p < 0.6 ? { x: hand.x + side * 5 * scale, y: hand.y - scale } : { x: hand.x - side * 9 * scale, y: hand.y - 3 * scale };
  } else head = { x: hand.x + side * 3 * scale, y: hand.y - 4 * scale };
  const white = "rgb(245,245,245)";
  for (let i = 0; i <= 4; i++) px(hand.x + Math.trunc(((head.x - hand.x) * i) / 6), hand.y + Math.trunc(((head.y - hand.y) * i) / 6), scale, scale, white);
  for (const [dx, dy] of [[0, -2], [1, -2], [-1, -1], [2, -1], [-1, 0], [2, 0], [-1, 1], [2, 1], [0, 2], [1, 2]]) px(head.x + dx * scale, head.y + dy * scale, scale, scale, white);
}

export function tenLeave() {
  const id = me();
  if (!id || !tenPlayer()) return;
  send({ t: "tennisLeave" }, true);
  if (vsCPU()) ten.b = undefined;
  tenLeft(id);
}
export function tenAgain() { if (tenRef()) tenStart(); else send({ t: "tennisAgain" }, true); }
/** Someone left the call, or I did. */
export function tenPeersChanged() {
  for (const id of [ten.a, ten.b]) if (id && id !== me() && id !== CPU && !isPeer(id)) tenLeft(id);
  // Out of a room, only my game against the computer carries on.
  if (!inRoom() && !(tenRef() && vsCPU())) Object.assign(ten, { a: undefined, b: undefined, phase: "lobby", winner: undefined });
}
/** How far into a swing someone is, 0 to 1. */
export function swingAt(id: string, now = performance.now()) {
  const start = id === ten.a ? ten.swingA : id === ten.b ? ten.swingB : 0;
  return swinging(start, now) ? (now - start) / (C.swing * 1000) : undefined;
}
