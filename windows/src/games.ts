// The Games window: coin flip, ping pong and tennis for the people in my room, the
// same games (and the same messages) as the Mac app's Games.swift, Tennis.swift and
// Coin.swift, so Mac and Windows players play together.
//
// The panel window owns the call. It forwards "games" messages from the room to this
// window, sends ours to the room, and tells us who's who.
import { emitTo, listen } from "@tauri-apps/api/event";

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
  server?: string; swinging?: boolean;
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

const C = { length: 2.2, net: 1.1, netH: 0.07, service: 0.55, g: 2.4, reach: 0.17, reachH: 0.45, swing: 0.28, run: 1.5, win: 11 };
type P3 = { x: number; y: number; z: number };
const ten = {
  a: undefined as string | undefined, b: undefined as string | undefined,
  scoreA: 0, scoreB: 0, phase: "lobby", winner: undefined as string | undefined, server: undefined as string | undefined,
  ball: { x: 0, y: 0.2, z: 0.3 } as P3, v: { x: 0, y: 0, z: 0 } as P3,
  posA: { x: 0.1, y: -0.15, z: 0 } as P3, posB: { x: -0.1, y: 2.35, z: 0 } as P3,
  target: undefined as P3 | undefined, swingA: 0, swingB: 0,
  lastHitter: undefined as string | undefined, bounces: 0, rally: 0, pointAt: 0, pointTo: undefined as string | undefined,
  receivedAt: 0, lastFromRef: 0, lastSent: 0, lastTable: 0, played: 0,
};
const tenRef = () => !!me() && ten.a === me();
const tenB = () => !!me() && ten.b === me();
const tenPlayer = () => tenRef() || tenB();
const swinging = (start: number, now: number) => start > 0 && now - start < C.swing * 1000;

function tenPlay() {
  const id = me(); if (!id || !inRoom() || tenPlayer()) return;
  if (!ten.a) { ten.a = id; send({ t: "tennisSeat", side: "A" }, true); }
  else if (!ten.b) { ten.b = id; send({ t: "tennisSeat", side: "B" }, true); }
  else return;
  tenSeats();
}
function tenSeats() { if (tenRef() && ten.b && (ten.phase === "lobby" || ten.phase === "over")) tenStart(); renderUI(); }
function tenStart() {
  Object.assign(ten, { scoreA: 0, scoreB: 0, winner: undefined, played: 0, posA: { x: 0.1, y: -0.15, z: 0 }, posB: { x: -0.1, y: C.length + 0.15, z: 0 } });
  tenServe();
}
function tenServe() {
  ten.server = Math.floor(ten.played / 2) % 2 === 0 ? ten.a : ten.b;
  Object.assign(ten, { phase: "serving", lastHitter: undefined, bounces: 0, rally: 0 });
  tenPlaceBall(); tenTable(); renderUI();
}
function tenPlaceBall() { const p = ten.server === ten.a ? ten.posA : ten.posB; ten.ball = { x: p.x + 0.06, y: p.y, z: 0.2 }; ten.v = { x: 0, y: 0, z: 0 }; }
function tenTable() { ten.lastTable = performance.now(); send({ t: "tennisTable", left: ten.a, right: ten.b, scoreL: ten.scoreA, scoreR: ten.scoreB, phase: ten.phase, winner: ten.winner, server: ten.server }, true); }
function tenLeft(id: string) {
  if (id !== ten.a && id !== ten.b) return;
  const other = id === ten.a ? ten.b : ten.a;
  if ((ten.phase === "playing" || ten.phase === "serving") && other) { ten.winner = other; ten.phase = "over"; }
  else if (ten.phase !== "over") ten.phase = "lobby";
  if (id === ten.a) ten.a = undefined;
  if (id === ten.b) ten.b = undefined;
  if (!ten.a && !ten.b) Object.assign(ten, { phase: "lobby", winner: undefined, scoreA: 0, scoreB: 0 });
  if (!ten.a && ten.b) {
    ten.a = ten.b; ten.b = undefined; [ten.scoreA, ten.scoreB] = [ten.scoreB, ten.scoreA];
    [ten.posA, ten.posB] = [{ ...ten.posB, y: C.length - ten.posB.y }, { ...ten.posA, y: C.length - ten.posA.y }];
  }
  if (tenRef()) tenTable();
  renderUI();
}
function tenReceive(m: Msg, user: string) {
  switch (m.t) {
    case "tennisSeat":
      if (m.side === "A") {
        if (!ten.a || ten.a === user) ten.a = user;
        else if (before(user, ten.a)) { const cur = ten.a; ten.a = user; if (!ten.b) ten.b = cur; }
        else if (!ten.b) ten.b = user;
      } else if (!ten.b || ten.b === user) ten.b = user;
      if (ten.a === ten.b) ten.b = undefined;
      return tenSeats();
    case "tennisTable":
      Object.assign(ten, { a: lower(m.left), b: lower(m.right), scoreA: m.scoreL ?? 0, scoreB: m.scoreR ?? 0, winner: lower(m.winner), server: lower(m.server), phase: m.phase ?? "lobby", lastFromRef: performance.now() });
      return renderUI();
    case "tennisBall":
      if (tenRef() || m.bx == null || m.by == null || m.bz == null) return;
      Object.assign(ten, { ball: { x: m.bx, y: m.by, z: m.bz }, v: { x: m.vx ?? 0, y: m.vy ?? 0, z: m.vz ?? 0 }, receivedAt: performance.now(), lastFromRef: performance.now() });
      if (m.x != null && m.y != null) ten.posA = { x: m.x, y: m.y, z: 0 };
      if (m.swinging && !swinging(ten.swingA, performance.now())) ten.swingA = performance.now();
      return;
    case "tennisPlayer": if (user === ten.b && m.x != null && m.y != null) ten.posB = { x: m.x, y: m.y, z: 0 }; return;
    case "tennisSwing":
      if (user !== ten.b) return;
      if (m.x != null && m.y != null) ten.posB = { x: m.x, y: m.y, z: 0 };
      ten.swingB = performance.now(); return;
    case "tennisLeave": return tenLeft(user);
    case "tennisAgain": if (tenRef() && ten.phase === "over") tenStart(); return;
  }
}
function tenPointer(p: P3) {
  if (!tenPlayer()) return;
  const y = tenRef() ? Math.min(Math.max(p.y, -0.4), C.net - 0.12) : Math.min(Math.max(p.y, C.net + 0.12), C.length + 0.4);
  ten.target = { x: Math.min(Math.max(p.x, -0.8), 0.8), y, z: 0 };
}
function tenSwing() {
  if (!tenPlayer() || (ten.phase !== "serving" && ten.phase !== "playing")) return;
  const now = performance.now();
  if (tenRef()) { if (!swinging(ten.swingA, now)) ten.swingA = now; }
  else if (!swinging(ten.swingB, now)) { ten.swingB = now; send({ t: "tennisSwing", x: ten.posB.x, y: ten.posB.y }, true); }
}
function tenHit(by: string, ty: number, serve: boolean, angle = 0) {
  const from = ten.ball;
  const tx = serve ? -from.x * 0.5 + (Math.random() - 0.5) * 0.16 : Math.max(-0.46, Math.min(0.46, from.x * 0.3 + angle + (Math.random() - 0.5) * 0.1));
  ten.rally++;
  const time = Math.max(0.62, 1.05 * Math.pow(0.96, ten.rally)), z0 = Math.max(from.z, 0.12);
  ten.v = { x: (tx - from.x) / time, y: (ty - from.y) / time, z: (0.5 * C.g * time * time - z0) / time };
  ten.ball.z = z0; ten.lastHitter = by; ten.bounces = 0; blip();
}
function tenEnd(winner?: string) { if (!ten.pointAt) { ten.pointTo = winner; ten.pointAt = performance.now() + 800; } }
function tenStep(dt: number, now: number) {
  if (ten.target && tenPlayer()) {
    const p = tenRef() ? ten.posA : ten.posB, dx = ten.target.x - p.x, dy = ten.target.y - p.y, d = Math.hypot(dx, dy), s = Math.min(d, C.run * dt);
    if (d > 0.0001) { p.x += (dx / d) * s; p.y += (dy / d) * s; }
  }
  if (tenRef()) {
    if (ten.phase === "serving") {
      tenPlaceBall();
      const swung = ten.server === ten.a ? swinging(ten.swingA, now) : swinging(ten.swingB, now);
      if (swung && ten.server) { tenHit(ten.server, ten.server === ten.a ? C.net + C.service : C.net - C.service, true); ten.phase = "playing"; tenTable(); }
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
        for (const [id, pos, start] of [[ten.a, ten.posA, ten.swingA], [ten.b, ten.posB, ten.swingB]] as [string | undefined, P3, number][]) {
          if (!id || !swinging(start, now) || ten.lastHitter === id || ten.pointAt) continue;
          const dx = b.x - (pos.x + 0.07), dy = b.y - pos.y;
          if (Math.hypot(dx, dy) < C.reach && b.z < C.reachH) {
            const timing = (now - start) / (C.swing * 1000) - 0.5;
            tenHit(id, id === ten.a ? C.length - 0.35 : 0.35, false, timing * 0.9 - dx * 1.5);
          }
        }
      }
    }
    if (now - ten.lastSent > 1000 / 30) {
      ten.lastSent = now;
      send({ t: "tennisBall", bx: ten.ball.x, by: ten.ball.y, bz: ten.ball.z, vx: ten.v.x, vy: ten.v.y, vz: ten.v.z, x: ten.posA.x, y: ten.posA.y, swinging: swinging(ten.swingA, now) }, false);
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
function projection(W: number, H: number, flipped: boolean) {
  const c = 1.6, nearY = H * 0.92, farY = H * 0.16;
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
function drawTennis(g: CanvasRenderingContext2D, W: number, H: number) {
  const now = performance.now(), proj = projection(W, H, tenB());
  g.fillStyle = "rgb(13,23,18)"; roundRect(g, 0, 0, W, H, 12); g.fill();
  const poly = (pts: [number, number][], fill: string) => { g.beginPath(); pts.forEach(([x, y], i) => { const q = proj.point({ x, y, z: 0 }); i ? g.lineTo(q.x, q.y) : g.moveTo(q.x, q.y); }); g.closePath(); g.fillStyle = fill; g.fill(); };
  poly([[-0.85, -0.45], [0.85, -0.45], [0.85, C.length + 0.45], [-0.85, C.length + 0.45]], "rgb(31,77,51)");
  poly([[-0.5, 0], [0.5, 0], [0.5, C.length], [-0.5, C.length]], "rgb(41,122,77)");
  g.strokeStyle = "rgba(255,255,255,0.9)"; g.lineWidth = 1.6;
  const line = (a: [number, number], b: [number, number]) => { const p = proj.point({ x: a[0], y: a[1], z: 0 }), q = proj.point({ x: b[0], y: b[1], z: 0 }); g.beginPath(); g.moveTo(p.x, p.y); g.lineTo(q.x, q.y); g.stroke(); };
  line([-0.5, 0], [0.5, 0]); line([0.5, 0], [0.5, C.length]); line([0.5, C.length], [-0.5, C.length]); line([-0.5, C.length], [-0.5, 0]);
  for (const y of [C.net - C.service, C.net + C.service]) line([-0.5, y], [0.5, y]);
  line([0, C.net - C.service], [0, C.net + C.service]); line([0, 0], [0, 0.04]); line([0, C.length], [0, C.length - 0.04]);
  const b = tenBallNow(now), ballFar = tenB() ? b.y < C.net : b.y > C.net;
  const far: [string | undefined, P3] = tenB() ? [ten.a, ten.posA] : [ten.b, ten.posB];
  const near: [string | undefined, P3] = tenB() ? [ten.b, ten.posB] : [ten.a, ten.posA];
  if (far[0]) drawPlayer(g, proj, far[0], far[1], now);
  if (ballFar) drawBall(g, proj, b);
  const nl = proj.point({ x: -0.6, y: C.net, z: 0 }), nr = proj.point({ x: 0.6, y: C.net, z: 0 }), tl = proj.point({ x: -0.6, y: C.net, z: C.netH }), tr = proj.point({ x: 0.6, y: C.net, z: C.netH });
  g.fillStyle = "rgba(0,0,0,0.45)"; g.beginPath(); g.moveTo(nl.x, nl.y); g.lineTo(nr.x, nr.y); g.lineTo(tr.x, tr.y); g.lineTo(tl.x, tl.y); g.closePath(); g.fill();
  g.beginPath(); g.moveTo(tl.x, tl.y); g.lineTo(tr.x, tr.y); g.stroke();
  if (!ballFar) drawBall(g, proj, b);
  if (near[0]) drawPlayer(g, proj, near[0], near[1], now);
}
function drawBall(g: CanvasRenderingContext2D, proj: ReturnType<typeof projection>, b: P3) {
  if (ten.phase !== "serving" && ten.phase !== "playing") return;
  const s = proj.scale(b.y), sh = proj.point({ ...b, z: 0 }), c = proj.point(b);
  g.fillStyle = "rgba(0,0,0,0.35)"; g.beginPath(); g.ellipse(sh.x, sh.y, 6 * s, 2.5 * s, 0, 0, Math.PI * 2); g.fill();
  g.fillStyle = "rgb(224,247,89)"; g.beginPath(); g.arc(c.x, c.y, 5 * s, 0, Math.PI * 2); g.fill();
}
function drawPlayer(g: CanvasRenderingContext2D, proj: ReturnType<typeof projection>, id: string, pos: P3, now: number) {
  const s = proj.scale(pos.y), f = proj.point(pos);
  g.fillStyle = "rgba(0,0,0,0.35)"; g.beginPath(); g.ellipse(f.x, f.y, 11 * s, 3 * s, 0, 0, Math.PI * 2); g.fill();
  g.fillStyle = colorFor(id); roundRect(g, f.x - 6 * s, f.y - 30 * s, 12 * s, 26 * s, 6 * s); g.fill();
  g.fillStyle = "rgb(235,235,235)"; g.beginPath(); g.arc(f.x, f.y - 36.5 * s, 5.5 * s, 0, Math.PI * 2); g.fill();
  const side = proj.point({ x: pos.x + 0.07, y: pos.y, z: 0 }).x > f.x ? 1 : -1;
  const swing = id === ten.a ? swinging(ten.swingA, now) : swinging(ten.swingB, now);
  const arm = { x: f.x + side * 6 * s, y: f.y - 22 * s }, ang = swing ? -0.2 : -1.1;
  const tip = { x: arm.x + side * Math.cos(ang) * 16 * s, y: arm.y + Math.sin(ang) * 16 * s };
  g.strokeStyle = "rgba(255,255,255,0.85)"; g.lineWidth = 2 * s; g.beginPath(); g.moveTo(arm.x, arm.y); g.lineTo(tip.x, tip.y); g.stroke();
  g.strokeStyle = "rgba(255,255,255,0.9)"; g.lineWidth = 1.6 * s; g.beginPath(); g.ellipse(tip.x, tip.y, 5 * s, 6 * s, 0, 0, Math.PI * 2); g.stroke();
}

// ------------------------------------------------------------------ page

function roundRect(c: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number) {
  c.beginPath(); c.roundRect(x, y, w, h, r);
}
const esc = (s: string) => s.replace(/[&<>"]/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[ch]!);

let tab: "coin" | "pong" | "tennis" = "coin";
const ui = document.getElementById("ui")!;
const canvas = document.getElementById("stage") as HTMLCanvasElement;
const g2 = canvas.getContext("2d")!;

function seatName(id: string | undefined, leading: boolean) {
  const text = id ? `<i style="background:${colorFor(id)}"></i>${esc(nameFor(id))}` : `<span class="empty">Empty seat</span>`;
  return `<div class="seat ${leading ? "l" : "r"}">${text}</div>`;
}
function renderUI() {
  const tabs = (["coin", "pong", "tennis"] as const).map((t) => `<button data-tab="${t}" class="${tab === t ? "on" : ""}">${{ coin: "Coin Flip", pong: "Ping Pong", tennis: "Tennis" }[t]}</button>`).join("");
  let top = "", bottom = "", overlay = "";
  if (tab === "coin") {
    const caption = !coin.by ? "Heads or tails?" : coin.landed ? `${esc(coin.by)} flipped: ${coin.heads ? "Heads" : "Tails"}` : `${esc(coin.by)} flipped…`;
    bottom = `<div class="caption">${caption}</div><button class="pill primary big" data-act="flip">Flip</button>
      <div class="hint">${inRoom() ? "Everyone in your room sees the flip." : "Only you see it. Join a room to flip for everyone."}</div>`;
  } else {
    const isPong = tab === "pong";
    const st = isPong ? { l: pong.left, r: pong.right, sl: pong.scoreL, sr: pong.scoreR, phase: pong.phase, winner: pong.winner, player: pongPlayer() }
      : tenB() ? { l: ten.b, r: ten.a, sl: ten.scoreB, sr: ten.scoreA, phase: ten.phase, winner: ten.winner, player: true }
      : { l: ten.a, r: ten.b, sl: ten.scoreA, sr: ten.scoreB, phase: ten.phase, winner: ten.winner, player: tenPlayer() };
    top = `<div class="score">${seatName(st.l, true)}<b>${st.sl}&nbsp;&nbsp;:&nbsp;&nbsp;${st.sr}</b>${seatName(st.r, false)}</div>`;
    const full = !!(st.l && st.r);
    if (!inRoom()) overlay = `Join a room to play ${isPong ? "ping pong" : "tennis"} with your teammates.`;
    else if (st.phase === "over" && st.winner) overlay = st.winner === me() ? `You win! ${isPong ? "🏓" : "🎾"}` : `${esc(nameFor(st.winner))} wins!`;
    else if (!full) overlay = st.player ? "Waiting for someone to join…" : `Two players needed. Click Play to take a ${isPong ? "paddle" : "side"}.`;
    else if (!isPong && ten.phase === "serving" && ten.server === me()) overlay = "Your serve: click to serve";
    if (st.player) {
      bottom = `${st.phase === "over" && full ? `<button class="pill primary" data-act="again">Play again</button>` : ""}<button class="pill" data-act="leave">${isPong ? "Leave table" : "Leave court"}</button>
        <span class="hint">${isPong ? `Move your mouse up and down over the table. First to ${T.win}.` : `Move with the mouse, click to swing. First to ${C.win}.`}</span>`;
    } else if (inRoom()) {
      bottom = `${!full ? `<button class="pill primary" data-act="play">Play</button>` : ""}<span class="hint">${full ? "Watching" : "Anyone else in the room can watch."}</span>`;
    }
  }
  ui.innerHTML = `<div class="tabs">${tabs}</div><div class="top">${top}</div>
    <div class="stage-wrap ${tab}">${overlay ? `<div class="overlay">${overlay}</div>` : ""}</div>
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
  if (tab === "coin") drawCoin(g2, W, H); else if (tab === "pong") drawPong(g2, W, H); else drawTennis(g2, W, H);
  requestAnimationFrame(frame);
}

let last = performance.now();
setInterval(() => {
  const now = performance.now(), dt = Math.min((now - last) / 1000, 0.05);
  last = now;
  if (pong.left || pong.right) pongStep(dt, now);
  if (ten.a || ten.b) tenStep(dt, now);
}, 1000 / 60);

ui.addEventListener("click", (e) => {
  const el = (e.target as HTMLElement).closest<HTMLElement>("[data-tab],[data-act]");
  if (!el) return;
  if (el.dataset.tab) { tab = el.dataset.tab as typeof tab; return renderUI(); }
  const act = el.dataset.act, isPong = tab === "pong";
  if (act === "flip") flipCoin();
  else if (act === "play") isPong ? pongPlay() : tenPlay();
  else if (act === "leave") {
    const id = me()!;
    if (isPong) { send({ t: "leave" }, true); pongLeft(id); } else { send({ t: "tennisLeave" }, true); tenLeft(id); }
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
  } else if (tab === "tennis") tenPointer(projection(r.width, r.height, tenB()).ground(x, y));
});
canvas.addEventListener("mousedown", () => { if (tab === "tennis") tenSwing(); });
document.addEventListener("keydown", (e) => { if (e.code === "Space" && tab === "coin") { e.preventDefault(); flipCoin(); } });

function receive(text: string, from: string) {
  let m: Msg;
  try { m = JSON.parse(text); } catch { return; }
  const user = from.toLowerCase();
  if (m.t === "coin") {
    if (typeof m.heads !== "boolean" || !m.flip) return;
    tab = "coin";
    startFlip(m.heads, ctx.names[user] ?? "Teammate", m.flip);
  } else if (m.t.startsWith("tennis")) tenReceive(m, user);
  else pongReceive(m, user);
}

function peersChanged() {
  for (const id of [pong.left, pong.right]) if (id && id !== ctx.me && !ctx.peers.includes(id)) pongLeft(id);
  for (const id of [ten.a, ten.b]) if (id && id !== ctx.me && !ctx.peers.includes(id)) tenLeft(id);
  if (!ctx.inRoom) {
    Object.assign(pong, { left: undefined, right: undefined, phase: "lobby", winner: undefined });
    Object.assign(ten, { a: undefined, b: undefined, phase: "lobby", winner: undefined });
  }
}

void listen<Context>("games-context", (e) => { ctx = e.payload; peersChanged(); renderUI(); });
void listen<{ text: string; from: string }>("games-message", (e) => receive(e.payload.text, e.payload.from));
void listen("games-show-coin", () => { tab = "coin"; renderUI(); });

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
    if (ten.a === "me" && !ten.b) { ten.b = "bot"; tenSeats(); }
    if (ten.b === "bot") {
      const goal = { x: ten.ball.x - 0.07, y: Math.max(C.net + 0.3, Math.min(ten.ball.y, C.length + 0.2)) };
      const dx = goal.x - ten.posB.x, dy = goal.y - ten.posB.y, d = Math.hypot(dx, dy), st = Math.min(d, C.run / 30);
      if (d > 0.001) { ten.posB.x += (dx / d) * st; ten.posB.y += (dy / d) * st; }
      const now = performance.now();
      const near = Math.hypot(ten.ball.x - (ten.posB.x + 0.07), ten.ball.y - ten.posB.y) < 0.12;
      if ((near || (ten.phase === "serving" && ten.server === "bot" && Math.random() < 0.03)) && !swinging(ten.swingB, now)) ten.swingB = now;
    }
  }, 1000 / 30);
}
