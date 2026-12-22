// The Games window: coin flip, ping pong and tennis for the people in my room, the
// same games (and the same messages) as the Mac app's Games.swift, Tennis.swift and
// Coin.swift, so Mac and Windows players play together.
//
// The panel window owns the call. It forwards "games" messages from the room to this
// window, sends ours to the room, and tells us who's who.
import { invoke } from "@tauri-apps/api/core";
import { emitTo, listen } from "@tauri-apps/api/event";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { clickOffice, clickedRoom, drawOffice, look, office, type OfficeStyle, onPlan, type Person, stepOffice } from "./office";

// ------------------------------------------------------------------ context

interface Context {
  me: string;
  inRoom: boolean;
  peers: string[];
  names: Record<string, string>;
  colors: Record<string, string>;
}
let ctx: Context = { me: "", inRoom: false, peers: [], names: {}, colors: {} };
const me = () => ctx.me || undefined;
const inRoom = () => ctx.inRoom;
const nameFor = (id: string) => (id === ctx.me ? "You" : ctx.names[id] ?? "Teammate");
const colorFor = (id: string) => ctx.colors[id] ?? "#ff2d55";
const lower = (id?: string | null) => (id ? id.toLowerCase() : undefined);
/** The Mac compares ids in upper case; so must we, to agree on who keeps a seat. */
const before = (a: string, b: string) => a.toUpperCase() < b.toUpperCase();

interface Msg {
  t: string;
  heads?: boolean; flip?: string; side?: string;
  left?: string; right?: string; scoreL?: number; scoreR?: number; phase?: string; winner?: string;
  bx?: number; by?: number; vx?: number; vy?: number; y?: number; x?: number; bz?: number; vz?: number;
  server?: string; swinging?: boolean; lob?: boolean; cx?: number; cy?: number;
}
function send(m: Msg, reliable: boolean) {
  if (!inRoom()) return;
  void emitTo("main", "games-send", { text: JSON.stringify(m), reliable });
}

// ------------------------------------------------------------------ sounds

const soundsOn = () => localStorage.getItem("playSounds") !== "0";
let audio: AudioContext | undefined;
const buffers = new Map<string, AudioBuffer>();
function noise(n: number): Float32Array<ArrayBuffer> {
  let seed = 0x9e3779b9;
  const out = new Float32Array(n);
  for (let i = 0; i < n; i++) { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; out[i] = (seed / 0xffffffff) * 2 - 1; }
  return out;
}
function playBuffer(key: string, volume: number, make: (rate: number) => Float32Array<ArrayBuffer>) {
  if (!soundsOn()) return;
  audio ??= new AudioContext();
  void audio.resume();
  let buf = buffers.get(key);
  if (!buf) {
    const data = make(audio.sampleRate);
    buf = audio.createBuffer(1, data.length, audio.sampleRate);
    buf.copyToChannel(data, 0);
    buffers.set(key, buf);
  }
  const src = audio.createBufferSource();
  const gain = audio.createGain();
  gain.gain.value = volume;
  src.buffer = buf;
  src.connect(gain).connect(audio.destination);
  src.start();
}
const coinSounds = {
  flick: () => playBuffer("flick", 0.55, (rate) => {
    const n = Math.floor(0.09 * rate), h = noise(n), out = new Float32Array(n);
    for (let i = 0; i < n; i++) { const t = i / rate; out[i] = (h[i] * Math.exp(-t * 180) * 0.9 + Math.sin(2 * Math.PI * 4200 * t) * Math.exp(-t * 60) * 0.25) * 0.9; }
    return out;
  }),
  whoosh: () => playBuffer("whoosh", 0.25, (rate) => {
    const n = Math.floor(1.1 * rate), h = noise(n), out = new Float32Array(n);
    let low = 0;
    for (let i = 0; i < n; i++) { const t = i / n; low += (h[i] - low) * 0.06; out[i] = low * Math.sin(Math.PI * t) * (0.6 + 0.4 * Math.sin(2 * Math.PI * 15.4 * t)) * 1.4; }
    return out;
  }),
  clink: (strength: number) => playBuffer("clink" + Math.round(strength * 10), 0.35 + 0.45 * strength, (rate) => {
    const n = Math.floor((0.25 + 0.45 * strength) * rate), h = noise(n), out = new Float32Array(n);
    const partials = [[2340, 1, 9], [3910, 0.7, 13], [6080, 0.45, 20], [8150, 0.3, 28], [11200, 0.18, 40]];
    for (let i = 0; i < n; i++) {
      const t = i / rate;
      let s = h[i] * Math.exp(-t * 400) * 0.6;
      for (const [f, a, d] of partials) s += Math.sin(2 * Math.PI * f * t) * a * Math.exp((-t * d) / Math.max(strength, 0.3));
      out[i] = s * 0.32;
    }
    return out;
  }),
};
function blip() {
  if (!soundsOn()) return;
  audio ??= new AudioContext();
  const o = audio.createOscillator(), g = audio.createGain();
  o.frequency.value = 1318.5; g.gain.setValueAtTime(0.08, audio.currentTime); g.gain.exponentialRampToValueAtTime(0.0001, audio.currentTime + 0.12);
  o.connect(g).connect(audio.destination); o.start(); o.stop(audio.currentTime + 0.13);
}

// ------------------------------------------------------------------ coin

const COIN = { duration: 2.2, airTime: 1.25, turns: 8 };
const impacts: [number, number][] = [[COIN.airTime, 1], [COIN.airTime + 0.32, 0.45]];
function coinFrame(heads: boolean, t: number) {
  const end = 360 * COIN.turns + (heads ? 0 : 180);
  if (t <= COIN.airTime) {
    const p = t / COIN.airTime;
    return { height: 4 * p * (1 - p), angle: (end - 70) * (1 - Math.pow(1 - p, 1.4)), tilt: 0 };
  }
  const after = t - COIN.airTime;
  if (after < 0.32) { const p = after / 0.32; return { height: 0.11 * 4 * p * (1 - p), angle: end - 70 * (1 - p) * (1 - p), tilt: 0 }; }
  const s = after - 0.32, amp = 16 * Math.exp(-s * 5.5);
  return { height: 0, angle: end + amp * 0.35 * Math.sin(s * 30), tilt: amp * Math.cos(s * 34) };
}

const coin = { heads: true, startedAt: 0, by: "", landed: true, lastID: "" };
function flipCoin() {
  if (coin.startedAt && performance.now() - coin.startedAt < COIN.duration * 1000) return;
  const heads = Math.random() < 0.5, id = crypto.randomUUID().toUpperCase();
  startFlip(heads, "You", id);
  send({ t: "coin", heads, flip: id }, true);
}
function startFlip(heads: boolean, by: string, id: string) {
  if (id === coin.lastID) return;
  Object.assign(coin, { heads, by, lastID: id, startedAt: performance.now(), landed: false });
  coinSounds.flick();
  setTimeout(() => coin.lastID === id && coinSounds.whoosh(), 50);
  for (const [at, strength] of impacts) setTimeout(() => coin.lastID === id && coinSounds.clink(strength), at * 1000);
  setTimeout(() => { if (coin.lastID === id) { coin.landed = true; renderUI(); } }, COIN.duration * 1000);
  renderUI();
}

/** The two faces, drawn once each at high resolution. */
const faces = new Map<boolean, HTMLCanvasElement>();
function face(tails: boolean, size: number) {
  const cached = faces.get(tails);
  if (cached && cached.width === size * 2) return cached;
  const c = document.createElement("canvas");
  c.width = c.height = size * 2;
  const g = c.getContext("2d")!;
  g.scale(2, 2);
  const r = size / 2;
  const steel = g.createRadialGradient(size * 0.38, size * 0.32, 2, r, r, size * 0.62);
  steel.addColorStop(0, "#eeeeee"); steel.addColorStop(0.55, "#bdbdbd"); steel.addColorStop(1, "#8f8f8f");
  g.fillStyle = steel; g.beginPath(); g.arc(r, r, r, 0, Math.PI * 2); g.fill();
  g.strokeStyle = "#f2f2f2"; g.lineWidth = size * 0.035; g.beginPath(); g.arc(r, r, r - size * 0.047, 0, Math.PI * 2); g.stroke();
  g.strokeStyle = "rgba(115,115,115,0.7)"; g.lineWidth = 1; g.beginPath(); g.arc(r, r, r - size * 0.068, 0, Math.PI * 2); g.stroke();
  const emboss = (draw: () => void) => {
    g.save(); g.fillStyle = "rgba(0,0,0,0.45)"; g.strokeStyle = g.fillStyle; g.translate(0.8, 1); draw(); g.restore();
    g.save(); g.fillStyle = "rgba(255,255,255,0.6)"; g.strokeStyle = g.fillStyle; g.translate(-0.5, -0.6); draw(); g.restore();
    const metal = g.createLinearGradient(0, 0, 0, size); metal.addColorStop(0, "#f7f7f7"); metal.addColorStop(1, "#b3b3b3");
    g.save(); g.fillStyle = metal; g.strokeStyle = metal; draw(); g.restore();
  };
  g.textAlign = "center"; g.textBaseline = "middle";
  const font = (px: number, weight = 700) => `${weight} ${px}px "Segoe UI Variable", "Segoe UI", "Nirmala UI", sans-serif`;
  if (tails) {
    emboss(() => {
      g.font = font(size * 0.2, 600); g.fillText("₹", r, size * 0.24);
      g.font = font(size * 0.46, 800); g.fillText("1", r, size * 0.52);
      g.font = font(size * 0.075, 600); g.fillText("2024", r, size * 0.8);
    });
  } else {
    emboss(() => {
      g.font = font(size * 0.11); g.fillText("भारत", r, size * 0.24);
      lotus(g, r, size * 0.6, size * 0.36, size * 0.24);
      g.font = font(size * 0.09); g.fillText("I N D I A", r, size * 0.7);
      g.font = font(size * 0.06, 600); g.fillText("2024", r, size * 0.8);
    });
  }
  faces.set(tails, c);
  return c;
}
function lotus(g: CanvasRenderingContext2D, cx: number, base: number, w: number, h: number) {
  for (const [angle, length, width] of [[-62, 0.75, 0.2], [-32, 0.9, 0.22], [0, 1, 0.24], [32, 0.9, 0.22], [62, 0.75, 0.2]]) {
    const ph = h * length, pw = w * width;
    g.save(); g.translate(cx, base); g.rotate((angle * Math.PI) / 180);
    g.beginPath(); g.moveTo(0, 0); g.quadraticCurveTo(pw, -ph * 0.55, 0, -ph); g.quadraticCurveTo(-pw, -ph * 0.55, 0, 0); g.fill();
    g.restore();
  }
  g.fillRect(cx - w * 0.35, base - h * 0.06, w * 0.7, h * 0.08);
}

function drawCoin(c: CanvasRenderingContext2D, W: number, H: number) {
  // Fit the coin and its toss to the space, resting near the bottom.
  const size = Math.max(60, Math.min(130, H * 0.36));
  const t = coin.startedAt ? (performance.now() - coin.startedAt) / 1000 : COIN.duration;
  const f = coinFrame(coin.heads, Math.min(t, COIN.duration));
  const cx = W / 2, rest = H - size * 0.85, rise = f.height * size * 0.95;
  // Table
  const table = c.createRadialGradient(cx, rest + size * 0.5, 10, cx, rest + size * 0.5, size * 1.4);
  table.addColorStop(0, "rgba(33,33,33,1)"); table.addColorStop(0.6, "rgba(10,10,10,1)"); table.addColorStop(1, "rgba(0,0,0,0)");
  c.fillStyle = table; c.beginPath(); c.ellipse(cx, rest + size * 0.5, size * 1.4, size * 0.35, 0, 0, Math.PI * 2); c.fill();
  // Shadow
  c.save(); c.filter = `blur(${3 + 14 * f.height}px)`; c.fillStyle = `rgba(0,0,0,${0.75 - 0.5 * f.height})`;
  c.beginPath(); c.ellipse(cx, rest + size * 0.48, (size * (0.95 - 0.45 * f.height)) / 2, (size * (0.22 - 0.1 * f.height)) / 2, 0, 0, Math.PI * 2); c.fill(); c.restore();
  // Coin
  const scale = 1 + 0.22 * f.height, s = size * scale;
  const rad = (f.angle * Math.PI) / 180;
  const squash = Math.max(Math.abs(Math.cos(rad)), 0.02);
  const norm = ((f.angle % 360) + 360) % 360;
  const tails = norm > 90 && norm < 270;
  const edge = Math.abs(Math.sin(rad)) * s * 0.075;
  const cy = rest - rise;
  const tiltX = Math.cos((f.tilt * Math.PI) / 180);
  c.save(); c.translate(cx, cy); c.scale(tiltX, 1);
  for (let i = 5; i >= 0; i--) {
    const g = c.createLinearGradient(-s / 2, 0, s / 2, 0); g.addColorStop(0, "#9e9e9e"); g.addColorStop(0.5, "#616161"); g.addColorStop(1, "#8c8c8c");
    c.fillStyle = g; c.beginPath(); c.ellipse(0, (edge * i) / 5, s / 2, (s / 2) * squash, 0, 0, Math.PI * 2); c.fill();
  }
  c.save(); c.scale(1, squash);
  c.drawImage(face(tails, 130), -s / 2, -s / 2, s, s);
  // A highlight sliding round as it spins.
  const sheen = (c as any).createConicGradient ? (c as any).createConicGradient((f.angle * 0.6 * Math.PI) / 180, 0, 0) : null;
  if (sheen) {
    sheen.addColorStop(0, "rgba(255,255,255,0)"); sheen.addColorStop(0.25, "rgba(255,255,255,0.4)"); sheen.addColorStop(0.5, "rgba(255,255,255,0)");
    sheen.addColorStop(0.75, "rgba(255,255,255,0.22)"); sheen.addColorStop(1, "rgba(255,255,255,0)");
    c.globalCompositeOperation = "screen"; c.fillStyle = sheen; c.beginPath(); c.arc(0, 0, s / 2, 0, Math.PI * 2); c.fill();
  }
  c.restore(); c.restore();
}

// ------------------------------------------------------------------ ping pong

const T = { height: 0.6, paddleH: 0.15, paddleW: 0.014, inset: 0.035, ball: 0.013, win: 11, start: 0.55, max: 1.5 };
const pong = {
  left: undefined as string | undefined, right: undefined as string | undefined,
  scoreL: 0, scoreR: 0, phase: "lobby", winner: undefined as string | undefined,
  ball: { x: 0.5, y: T.height / 2 }, v: { x: 0, y: 0 }, pl: T.height / 2, pr: T.height / 2,
  receivedAt: 0, lastFromRef: 0, serveAt: Infinity, serveLeft: false, lastSent: 0, lastTable: 0,
};
const pongRef = () => !!me() && pong.left === me();
const pongRight = () => !!me() && pong.right === me();
const pongPlayer = () => pongRef() || pongRight();

function pongPlay() {
  const id = me(); if (!id || !inRoom() || pongPlayer()) return;
  if (!pong.left) { pong.left = id; send({ t: "seat", side: "L" }, true); }
  else if (!pong.right) { pong.right = id; send({ t: "seat", side: "R" }, true); }
  else return;
  pongSeats();
}
function pongSeats() { if (pongRef() && pong.right && (pong.phase === "lobby" || pong.phase === "over")) pongStart(); renderUI(); }
function pongStart() { Object.assign(pong, { scoreL: 0, scoreR: 0, winner: undefined, pl: T.height / 2, pr: T.height / 2 }); pongServe(Math.random() < 0.5); pongTable(); }
function pongServe(towardLeft: boolean) { Object.assign(pong, { phase: "serving", ball: { x: 0.5, y: T.height / 2 }, v: { x: 0, y: 0 }, serveLeft: towardLeft, serveAt: performance.now() + 900 }); }
function pongTable() { pong.lastTable = performance.now(); send({ t: "table", left: pong.left, right: pong.right, scoreL: pong.scoreL, scoreR: pong.scoreR, phase: pong.phase, winner: pong.winner }, true); }
function pongLeft(id: string) {
  if (id !== pong.left && id !== pong.right) return;
  const other = id === pong.left ? pong.right : pong.left;
  if ((pong.phase === "playing" || pong.phase === "serving") && other) { pong.winner = other; pong.phase = "over"; }
  else if (pong.phase !== "over") pong.phase = "lobby";
  if (id === pong.left) pong.left = undefined;
  if (id === pong.right) pong.right = undefined;
  if (!pong.left && !pong.right) Object.assign(pong, { phase: "lobby", winner: undefined, scoreL: 0, scoreR: 0 });
  if (!pong.left && pong.right) { pong.left = pong.right; pong.right = undefined; [pong.scoreL, pong.scoreR] = [pong.scoreR, pong.scoreL]; }
  if (pongRef()) pongTable();
  renderUI();
}
function pongReceive(m: Msg, user: string) {
  switch (m.t) {
    case "seat":
      if (m.side === "L") {
        if (!pong.left || pong.left === user) pong.left = user;
        else if (before(user, pong.left)) { const cur = pong.left; pong.left = user; if (!pong.right) pong.right = cur; }
        else if (!pong.right) pong.right = user;
      } else if (!pong.right || pong.right === user) pong.right = user;
      if (pong.left === pong.right) pong.right = undefined;
      return pongSeats();
    case "table":
      Object.assign(pong, { left: lower(m.left), right: lower(m.right), scoreL: m.scoreL ?? 0, scoreR: m.scoreR ?? 0, winner: lower(m.winner), phase: m.phase ?? "lobby", lastFromRef: performance.now() });
      return renderUI();
    case "ball":
      if (pongRef() || m.bx == null || m.by == null) return;
      Object.assign(pong, { ball: { x: m.bx, y: m.by }, v: { x: m.vx ?? 0, y: m.vy ?? 0 }, receivedAt: performance.now(), lastFromRef: performance.now() });
      if (m.y != null) pong.pl = m.y;
      return;
    case "paddle": if (user === pong.right && m.y != null) pong.pr = m.y; return;
    case "leave": return pongLeft(user);
    case "again": if (pongRef() && pong.phase === "over") pongStart(); return;
  }
}
function pongStep(dt: number, now: number) {
  if (pongRef()) {
    if (pong.phase === "serving" && now >= pong.serveAt) {
      const a = Math.random() - 0.5, dir = pong.serveLeft ? -1 : 1;
      pong.v = { x: dir * Math.cos(a) * T.start, y: Math.sin(a) * T.start }; pong.phase = "playing"; pongTable(); renderUI();
    }
    if (pong.phase === "playing") {
      const b = { x: pong.ball.x + pong.v.x * dt, y: pong.ball.y + pong.v.y * dt }, r = T.ball;
      if (b.y < r) { b.y = r; pong.v.y = Math.abs(pong.v.y); }
      if (b.y > T.height - r) { b.y = T.height - r; pong.v.y = -Math.abs(pong.v.y); }
      const lf = T.inset + T.paddleW / 2, rf = 1 - T.inset - T.paddleW / 2;
      const bounce = (paddle: number, toRight: boolean) => {
        const speed = Math.min(Math.hypot(pong.v.x, pong.v.y) * 1.06, T.max);
        const angle = Math.max(-1, Math.min(1, (b.y - paddle) / (T.paddleH / 2))) * 0.9;
        pong.v = { x: (toRight ? 1 : -1) * Math.cos(angle) * speed, y: Math.sin(angle) * speed }; blip();
      };
      if (pong.v.x < 0 && b.x - r <= lf && b.x - r >= lf - 0.03 && Math.abs(b.y - pong.pl) <= T.paddleH / 2 + r) { bounce(pong.pl, true); b.x = lf + r; }
      if (pong.v.x > 0 && b.x + r >= rf && b.x + r <= rf + 0.03 && Math.abs(b.y - pong.pr) <= T.paddleH / 2 + r) { bounce(pong.pr, false); b.x = rf - r; }
      pong.ball = b;
      if (b.x < -0.02 || b.x > 1.02) {
        if (b.x > 1.02) pong.scoreL++; else pong.scoreR++;
        if (pong.scoreL >= T.win || pong.scoreR >= T.win) { pong.phase = "over"; pong.winner = pong.scoreL > pong.scoreR ? pong.left : pong.right; pong.ball = { x: 0.5, y: T.height / 2 }; pong.v = { x: 0, y: 0 }; }
        else pongServe(b.x > 1.02 ? false : true);
        pongTable(); renderUI();
      }
    }
    if (now - pong.lastSent > 1000 / 30) { pong.lastSent = now; send({ t: "ball", bx: pong.ball.x, by: pong.ball.y, vx: pong.v.x, vy: pong.v.y, y: pong.pl }, false); }
    if (now - pong.lastTable > 1000) pongTable();
  } else {
    if (pongRight() && now - pong.lastSent > 1000 / 30) { pong.lastSent = now; send({ t: "paddle", y: pong.pr }, false); }
    if ((pong.phase === "playing" || pong.phase === "serving") && now - pong.lastFromRef > 4000 && pong.left) pongLeft(pong.left);
  }
}
function pongBallNow(now: number) {
  if (pongRef() || pong.phase !== "playing") return pong.ball;
  const t = Math.min((now - pong.receivedAt) / 1000, 0.15), r = T.ball;
  let y = pong.ball.y + pong.v.y * t;
  if (y < r) y = 2 * r - y; else if (y > T.height - r) y = 2 * (T.height - r) - y;
  return { x: pong.ball.x + pong.v.x * t, y };
}
function drawPong(c: CanvasRenderingContext2D, W: number, H: number) {
  const sc = W;
  c.fillStyle = "#0f0f0f"; roundRect(c, 0, 0, W, H, 12); c.fill();
  c.strokeStyle = "rgba(255,255,255,0.18)"; c.setLineDash([6, 8]); c.lineWidth = 2; c.beginPath(); c.moveTo(W / 2, 6); c.lineTo(W / 2, H - 6); c.stroke(); c.setLineDash([]);
  for (const [x, y, id] of [[T.inset, pong.pl, pong.left], [1 - T.inset, pong.pr, pong.right]] as [number, number, string | undefined][]) {
    if (!id) continue;
    c.fillStyle = colorFor(id); roundRect(c, (x - T.paddleW / 2) * sc, (y - T.paddleH / 2) * sc, T.paddleW * sc, T.paddleH * sc, (T.paddleW * sc) / 2); c.fill();
  }
  if (pong.phase === "playing" || pong.phase === "serving") {
    const b = pongBallNow(performance.now());
    c.fillStyle = "#fff"; c.beginPath(); c.arc(b.x * sc, b.y * sc, T.ball * sc, 0, Math.PI * 2); c.fill();
  }
}

// ------------------------------------------------------------------ tennis
// Same rules as Tennis.swift: side A referees (and runs the computer player when B
// is the computer), side B sends where they stand and when they swing.

const C = { length: 2.2, net: 1.1, netH: 0.07, service: 0.55, g: 2.4, reach: 0.2, reachH: 0.5, swing: 0.3, run: 2.1, win: 11 };
const CPU = "c0c0c0c0-0000-4000-8000-000000000001";
type Level = "Easy" | "Medium" | "Hard";
const LEVELS: Record<Level, { speed: number; reaction: number; miss: number; lob: number; aim: number }> = {
  Easy: { speed: 0.55, reaction: 0.35, miss: 0.25, lob: 0.05, aim: 0.15 },
  Medium: { speed: 0.8, reaction: 0.2, miss: 0.12, lob: 0.2, aim: 0.28 },
  Hard: { speed: 1, reaction: 0.1, miss: 0.05, lob: 0.35, aim: 0.4 },
};
type P3 = { x: number; y: number; z: number };
const ten = {
  a: undefined as string | undefined, b: undefined as string | undefined,
  scoreA: 0, scoreB: 0, phase: "lobby", winner: undefined as string | undefined, server: undefined as string | undefined, level: "Medium" as Level,
  ball: { x: 0, y: 0.2, z: 0.2 } as P3, v: { x: 0, y: 0, z: 0 } as P3,
  posA: { x: 0.1, y: -0.15, z: 0 } as P3, posB: { x: -0.1, y: 2.35, z: 0 } as P3, movedA: 0, movedB: 0,
  target: undefined as P3 | undefined, swingA: 0, swingB: 0, lobA: false, lobB: false,
  lastHitter: undefined as string | undefined, bounces: 0, rally: 0, pointAt: 0, pointTo: undefined as string | undefined,
  receivedAt: 0, lastFromRef: 0, lastSent: 0, lastTable: 0, played: 0,
  cpuGoal: { x: 0, y: 2.35, z: 0 } as P3, cpuNextLook: 0, cpuMiss: false, cpuDecided: -1, cpuServeAt: 0,
};
let chosenLevel: Level = "Medium";
const tenRef = () => !!me() && ten.a === me();
const tenB = () => !!me() && ten.b === me();
const tenPlayer = () => tenRef() || tenB();
const vsCPU = () => ten.b === CPU;
const swinging = (start: number, now: number) => start > 0 && now - start < C.swing * 1000;
const tenName = (id: string) => (id === CPU ? `Computer (${ten.level})` : nameFor(id));
const tenColor = (id: string) => (id === CPU ? "#bfbfc7" : colorFor(id));

function tenPlay() {
  const id = me(); if (!id || !inRoom() || tenPlayer()) return;
  if (!ten.a) { ten.a = id; send({ t: "tennisSeat", side: "A" }, true); }
  else if (!ten.b || vsCPU()) { ten.b = id; send({ t: "tennisSeat", side: "B" }, true); }
  else return;
  tenSeats(true);
}
function tenPlayComputer(level: Level) {
  const id = me(); if (!id || (ten.a && ten.a !== id) || (ten.b && !vsCPU())) return;
  Object.assign(ten, { level, a: id, b: CPU });
  send({ t: "tennisSeat", side: "A" }, true);
  tenStart();
}
function tenSeats(newPlayer: boolean) { if (tenRef() && ten.b && (newPlayer || ten.phase === "lobby" || ten.phase === "over")) tenStart(); renderUI(); }
function tenStart() {
  Object.assign(ten, { scoreA: 0, scoreB: 0, winner: undefined, played: 0, posA: { x: 0.1, y: -0.15, z: 0 }, posB: { x: -0.1, y: C.length + 0.15, z: 0 } });
  tenServe();
}
function tenServe() {
  ten.server = Math.floor(ten.played / 2) % 2 === 0 ? ten.a : ten.b;
  Object.assign(ten, { phase: "serving", lastHitter: undefined, bounces: 0, rally: 0, cpuServeAt: ten.server === CPU ? performance.now() + 900 + Math.random() * 600 : 0 });
  tenPlaceBall(); tenTable(); renderUI();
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
  renderUI();
}
function tenReceive(m: Msg, user: string) {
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
      return renderUI();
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
function tenPointer(p: P3) {
  if (!tenPlayer()) return;
  const y = tenRef() ? Math.min(Math.max(p.y, -0.4), C.net - 0.12) : Math.min(Math.max(p.y, C.net + 0.12), C.length + 0.4);
  ten.target = { x: Math.min(Math.max(p.x, -0.8), 0.8), y, z: 0 };
}
function tenSwing(lob: boolean) {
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
function tenStep(dt: number, now: number) {
  if (ten.target && tenPlayer()) {
    const p = tenRef() ? ten.posA : ten.posB;
    if (runTo(p, ten.target, C.run, dt)) { if (tenRef()) ten.movedA = now; else ten.movedB = now; }
  }
  if (tenRef()) {
    if (vsCPU()) cpuStep(dt, now);
    if (ten.phase === "serving") {
      tenPlaceBall();
      const swung = ten.server === ten.a ? swinging(ten.swingA, now) : swinging(ten.swingB, now);
      if (swung && ten.server) { tenHit(ten.server, false, true); ten.phase = "playing"; tenTable(); renderUI(); }
    } else if (ten.phase === "playing") {
      if (ten.pointAt) {
        if (now >= ten.pointAt) {
          ten.pointAt = 0;
          if (ten.pointTo === ten.a) ten.scoreA++; else ten.scoreB++;
          ten.played++;
          if (ten.scoreA >= C.win || ten.scoreB >= C.win) { ten.phase = "over"; ten.winner = ten.scoreA > ten.scoreB ? ten.a : ten.b; tenTable(); renderUI(); }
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
function tenBallNow(now: number): P3 {
  if (tenRef() || ten.phase !== "playing") return ten.ball;
  const t = Math.min((now - ten.receivedAt) / 1000, 0.15);
  return { x: ten.ball.x + ten.v.x * t, y: ten.ball.y + ten.v.y * t, z: Math.max(0, ten.ball.z + ten.v.z * t - 0.5 * C.g * t * t) };
}

/** A simple perspective from behind the near baseline (B sees the court turned round). */
const PW = 256, PH = 190;
function projection(W: number, H: number, flipped: boolean) {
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

function drawTennis(g: CanvasRenderingContext2D, W: number, H: number) {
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
  g.save(); roundRect(g, 0, 0, W, H, 10); g.clip(); g.drawImage(pixelCanvas, 0, 0, W, H); g.restore();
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

// ------------------------------------------------------------------ page

function roundRect(c: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number) {
  c.beginPath(); c.roundRect(x, y, w, h, r);
}
const esc = (s: string) => s.replace(/[&<>"]/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[ch]!);

let tab: "coin" | "pong" | "tennis" | "office" = "coin";
/** The office needs a bigger window than the other games. */
const fitWindow = () => void invoke("fit_games", { office: tab === "office", island: tab === "office" && look.style === "island" }).catch(() => {});
/** Only my own view: teammates choose their own look. */
function setLook(next: OfficeStyle) {
  if (next === look.style) return;
  look.style = next;
  localStorage.setItem("officeStyle", next);
  fitWindow();
}
function setTab(next: typeof tab) {
  if (next === tab) return;
  const refit = (next === "office") !== (tab === "office");
  tab = next;
  if (refit) fitWindow();
  office.keys.clear();
  office.hovered = undefined;
  if (tab === "office") void officeHi();
}
const ui = document.getElementById("ui")!;
const canvas = document.getElementById("stage") as HTMLCanvasElement;
const g2 = canvas.getContext("2d")!;

function seatName(id: string | undefined, leading: boolean) {
  const text = id ? `<i style="background:${tenColor(id)}"></i>${esc(tenName(id))}` : `<span class="empty">Empty seat</span>`;
  return `<div class="seat ${leading ? "l" : "r"}">${text}</div>`;
}
function renderUI() {
  const tabs = (["coin", "pong", "tennis", "office"] as const).map((t) => `<button data-tab="${t}" class="${tab === t ? "on" : ""}">${{ coin: "Coin Flip", pong: "Ping Pong", tennis: "Tennis", office: "Office" }[t]}</button>`).join("");
  let top = "", bottom = "", overlay = "";
  if (tab === "coin") {
    const caption = !coin.by ? "Heads or tails?" : coin.landed ? `${esc(coin.by)} flipped: ${coin.heads ? "Heads" : "Tails"}` : `${esc(coin.by)} flipped…`;
    bottom = `<div class="caption">${caption}</div><button class="pill primary big" data-act="flip">Flip</button>
      <div class="hint">${inRoom() ? "Everyone in your room sees the flip." : "Only you see it. Join a room to flip for everyone."}</div>`;
  } else if (tab === "office") {
    bottom = `<span class="hint">${officeCaption()}</span><div class="levels" title="How the office looks to you. Teammates choose their own.">${
      (["office", "island"] as const).map((l) => `<button data-look="${l}" class="${look.style === l ? "on" : ""}">${l === "office" ? "Office" : "Island"}</button>`).join("")}</div>`;
  } else {
    const isPong = tab === "pong";
    const st = isPong ? { l: pong.left, r: pong.right, sl: pong.scoreL, sr: pong.scoreR, phase: pong.phase, winner: pong.winner, player: pongPlayer() }
      : tenB() ? { l: ten.b, r: ten.a, sl: ten.scoreB, sr: ten.scoreA, phase: ten.phase, winner: ten.winner, player: true }
      : { l: ten.a, r: ten.b, sl: ten.scoreA, sr: ten.scoreB, phase: ten.phase, winner: ten.winner, player: tenPlayer() };
    top = isPong
      ? `<div class="score">${seatName(st.l, true)}<b>${st.sl}&nbsp;&nbsp;:&nbsp;&nbsp;${st.sr}</b>${seatName(st.r, false)}</div>`
      : `<div class="score">${seatName(st.l, true)}${seatName(st.r, false)}</div>`;
    const full = !!(st.l && st.r);
    if (!inRoom() && (isPong || !tenPlayer())) overlay = isPong ? "Join a room to play ping pong with your teammates." : "Play the computer, or join a room to play a teammate.";
    else if (st.phase === "over" && st.winner) overlay = st.winner === me() ? `You win! ${isPong ? "🏓" : "🎾"}` : `${esc(nameFor(st.winner))} wins!`;
    else if (!full) overlay = st.player ? "Waiting for someone to join…" : isPong ? "Two players needed. Click Play to take a paddle." : "Click Play, or play the computer.";
    else if (!isPong && ten.phase === "serving" && ten.server === me()) overlay = "Your serve: click to serve";
    if (st.player) {
      bottom = `${st.phase === "over" && full ? `<button class="pill primary" data-act="again">Play again</button>` : ""}<button class="pill" data-act="leave">${isPong ? "Leave table" : "Leave court"}</button>
        <span class="hint">${isPong ? `Move your mouse up and down over the table. First to ${T.win}.` : `Click: shot · Right click or Shift-click: lob · First to ${C.win}`}</span>`;
    } else if (isPong) {
      if (inRoom()) bottom = `${!full ? `<button class="pill primary" data-act="play">Play</button>` : ""}<span class="hint">${full ? "Watching" : "Anyone else in the room can watch."}</span>`;
    } else {
      const canPlay = inRoom() && (!ten.a || !ten.b || vsCPU());
      const levels = (["Easy", "Medium", "Hard"] as Level[]).map((l) => `<button data-level="${l}" class="${chosenLevel === l ? "on" : ""}">${l}</button>`).join("");
      bottom = `${canPlay ? `<button class="pill primary" data-act="play">Play</button>` : ""}${!ten.a && !ten.b
        ? `<div class="levels">${levels}</div><button class="pill ${inRoom() ? "" : "primary"}" data-act="cpu">Play vs Computer</button>`
        : full ? `<span class="hint">Watching</span>` : ""}`;
    }
  }
  ui.innerHTML = `<div class="tabs">${tabs}</div><div class="top">${top}</div>
    <div class="stage-wrap ${tab} ${tab === "office" ? look.style : ""}">${overlay ? `<div class="overlay">${overlay}</div>` : ""}</div>
    <div class="bottom ${tab}">${bottom}</div>`;
  const wrap = ui.querySelector(".stage-wrap")!;
  wrap.prepend(canvas);
}

function sizeCanvas() {
  const r = canvas.getBoundingClientRect(), dpr = window.devicePixelRatio || 1;
  if (canvas.width !== Math.round(r.width * dpr) || canvas.height !== Math.round(r.height * dpr)) { canvas.width = Math.round(r.width * dpr); canvas.height = Math.round(r.height * dpr); }
  return { W: r.width, H: r.height, dpr };
}
function frame() {
  const { W, H, dpr } = sizeCanvas();
  g2.setTransform(dpr, 0, 0, dpr, 0, 0);
  g2.clearRect(0, 0, W, H);
  if (tab === "coin") drawCoin(g2, W, H); else if (tab === "pong") drawPong(g2, W, H); else if (tab === "tennis") drawTennis(g2, W, H); else drawOffice(g2, W, H, Date.now());
  requestAnimationFrame(frame);
}

let last = performance.now();
setInterval(() => {
  const now = performance.now(), dt = Math.min((now - last) / 1000, 0.05);
  last = now;
  if (pong.left || pong.right) pongStep(dt, now);
  if (ten.a || ten.b) tenStep(dt, now);
  if (tab === "office") { stepOffice(now); officeTarget(); }
}, 1000 / 60);

ui.addEventListener("click", (e) => {
  const el = (e.target as HTMLElement).closest<HTMLElement>("[data-tab],[data-act],[data-level],[data-look]");
  if (!el) return;
  if (el.dataset.level) { chosenLevel = el.dataset.level as Level; return renderUI(); }
  if (el.dataset.act === "cpu") { tenPlayComputer(chosenLevel); return renderUI(); }
  if (el.dataset.look) { setLook(el.dataset.look as OfficeStyle); return renderUI(); }
  if (el.dataset.tab) { setTab(el.dataset.tab as typeof tab); return renderUI(); }
  const act = el.dataset.act, isPong = tab === "pong";
  if (act === "flip") flipCoin();
  else if (act === "play") isPong ? pongPlay() : tenPlay();
  else if (act === "leave") {
    const id = me()!;
    if (isPong) { send({ t: "leave" }, true); pongLeft(id); } else { send({ t: "tennisLeave" }, true); if (vsCPU()) ten.b = undefined; tenLeft(id); }
  } else if (act === "again") {
    if (isPong) { if (pongRef()) pongStart(); else send({ t: "again" }, true); }
    else { if (tenRef()) tenStart(); else send({ t: "tennisAgain" }, true); }
  }
  renderUI();
});
canvas.addEventListener("mousemove", (e) => {
  const r = canvas.getBoundingClientRect(), x = e.clientX - r.left, y = e.clientY - r.top;
  if (tab === "pong") {
    const clamped = Math.min(Math.max(y / r.width, T.paddleH / 2), T.height - T.paddleH / 2);
    if (pongRef()) pong.pl = clamped; else if (pongRight()) pong.pr = clamped;
  } else if (tab === "office") officeHover(clickedRoom(onPlan(x / r.width, y / r.height)));
  else if (tab === "tennis") tenPointer(projection(PW, PH, tenB()).ground((x / r.width) * PW, (y / r.height) * PH));
});
canvas.addEventListener("mousedown", (e) => { if (tab === "tennis") tenSwing(e.button === 2 || e.shiftKey); });
canvas.addEventListener("click", (e) => {
  if (tab !== "office") return;
  const r = canvas.getBoundingClientRect();
  clickOffice(onPlan((e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height), performance.now());
});
canvas.addEventListener("mouseleave", () => officeHover(undefined));

// ------------------------------------------------------------------ office
//
// The panel knows the whole team: it sends this window everyone who's online while the
// office is open, and joins or leaves rooms when asked.

function officeCaption() {
  const mine = office.walkers.get(office.me)?.person.room ?? 0, room = office.hovered;
  if (room !== undefined && room !== mine) return room === 0 ? `Click to leave Room ${mine} and go to the ${look.style === "island" ? "beach" : "lounge"}` : `Click to join Room ${room}`;
  return "Click or use the arrow keys to walk · click a chair to sit · walk into a room to join it";
}
function officeHover(room: number | undefined) {
  if (tab !== "office") return;
  office.hovered = room;
  const hint = ui.querySelector(".bottom .hint"), text = officeCaption();
  if (hint && hint.textContent !== text) hint.textContent = text;
}
office.go = (room) => void emitTo("main", "office-go", { room });

let sentTarget = "null";
function officeTarget() {
  const target = office.myTarget ?? null, text = JSON.stringify(target);
  if (text === sentTarget) return;
  sentTarget = text;
  void emitTo("main", "office-target", { target });
}
/** While the office is really on screen, ask the team (through the panel) how they are. */
async function officeHi() {
  if (tab !== "office") return;
  try {
    const w = getCurrentWindow();
    if (!(await w.isVisible()) || (await w.isMinimized())) return;
  } catch { return; }
  void emitTo("main", "office-hi", {});
}
setInterval(() => void officeHi(), 15_000);
window.addEventListener("focus", () => void officeHi());
void listen<{ me: string; people: Person[] }>("office-roster", (e) => { office.me = e.payload.me; office.roster = e.payload.people; });

const KEYS: Record<string, "up" | "down" | "left" | "right"> = {
  ArrowUp: "up", KeyW: "up", ArrowDown: "down", KeyS: "down", ArrowLeft: "left", KeyA: "left", ArrowRight: "right", KeyD: "right",
};
for (const type of ["keydown", "keyup"] as const) document.addEventListener(type, (e) => {
  const direction = KEYS[e.code];
  if (tab !== "office" || !direction) return;
  if (type === "keyup") office.keys.delete(direction);
  else if (e.ctrlKey || e.altKey || e.metaKey) return;
  else office.keys.add(direction);
  e.preventDefault();
});
window.addEventListener("blur", () => office.keys.clear());

// Right click is a lob, not a menu.
canvas.addEventListener("contextmenu", (e) => { if (tab === "tennis") e.preventDefault(); });
document.addEventListener("keydown", (e) => { if (e.code === "Space" && tab === "coin") { e.preventDefault(); flipCoin(); } });

function receive(text: string, from: string) {
  let m: Msg;
  try { m = JSON.parse(text); } catch { return; }
  const user = from.toLowerCase();
  if (m.t === "coin") {
    if (typeof m.heads !== "boolean" || !m.flip) return;
    setTab("coin");
    startFlip(m.heads, ctx.names[user] ?? "Teammate", m.flip);
  } else if (m.t.startsWith("tennis")) tenReceive(m, user);
  else pongReceive(m, user);
}

function peersChanged() {
  for (const id of [pong.left, pong.right]) if (id && id !== ctx.me && !ctx.peers.includes(id)) pongLeft(id);
  for (const id of [ten.a, ten.b]) if (id && id !== ctx.me && id !== CPU && !ctx.peers.includes(id)) tenLeft(id);
  if (!ctx.inRoom) {
    Object.assign(pong, { left: undefined, right: undefined, phase: "lobby", winner: undefined });
    // Out of a room, only my game against the computer carries on.
    if (!(ten.a === ctx.me && vsCPU())) Object.assign(ten, { a: undefined, b: undefined, phase: "lobby", winner: undefined });
  }
}

void listen<Context>("games-context", (e) => { ctx = e.payload; peersChanged(); renderUI(); });
void listen<{ text: string; from: string }>("games-message", (e) => receive(e.payload.text, e.payload.from));
void listen("games-show-coin", () => { setTab("coin"); renderUI(); });

renderUI();
requestAnimationFrame(frame);
void emitTo("main", "games-ready", {});

// For a browser preview outside the app: `?demo` fakes a room with one teammate.
if (location.search.includes("demo")) {
  ctx = { me: "me", inRoom: true, peers: ["bot"], names: { bot: "Akshat" }, colors: { me: "#ff375f", bot: "#0a84ff" } };
  renderUI();
  // A pretend opponent who sits down once I do, follows the ball and swings.
  setInterval(() => {
    if (pong.left === "me" && !pong.right) { pong.right = "bot"; pongSeats(); }
    if (pong.right === "bot") pong.pr += Math.max(-0.012, Math.min(0.012, pong.ball.y + Math.sin(performance.now() / 770) * 0.06 - pong.pr));
  }, 1000 / 30);
  // And an office with a few pretend people, one of whom keeps changing rooms.
  const fake = (n: number, name: string, room: number, more: Partial<Person> = {}): Person => ({
    id: `${n}${n}${n}${n}0000-1111-4111-8111-00000000000${n}`, name, room, shirt: [0xff5c8a, 0x4d8dff, 0xff9f43, 0xa46bf5, 0xf7d046, 0x4cc26a][n - 1], ...more,
  });
  office.roster = [fake(1, "Me", 1), fake(2, "Akshat", 1, { talking: true }), fake(3, "Shazz", 1, { hand: true }), fake(4, "Aakriti", 2, { muted: true }), fake(5, "Yamla", 2, { sharing: true }), fake(6, "Ajeeb", 0, { dnd: true })];
  office.me = office.roster[0].id;
  office.go = (room) => setTimeout(() => { office.roster[0].room = room; }, 120);
  setInterval(() => { office.roster[1].room = (office.roster[1].room + 1) % 4; }, 9000);
  Object.assign(window, { office, look, drawOffice, stepOffice });
}
