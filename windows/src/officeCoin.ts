// The coin in Room 1: the toss, its sounds and its two faces, the same as the Mac app's
// Coin.swift. A flip travels over the call, so everyone in the room sees the same one.
import { sendCall } from "./officeCall";
import { noise, playBuffer } from "./synth";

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

export const coin = { heads: true, startedAt: 0, by: "", landed: true, lastID: "" };
export const FLIP_SECONDS = COIN.duration;
export function flipCoin() {
  if (coin.startedAt && performance.now() - coin.startedAt < COIN.duration * 1000) return;
  const heads = Math.random() < 0.5, id = crypto.randomUUID().toUpperCase();
  startFlip(heads, "You", id);
  sendCall({ t: "coin", heads, flip: id }, true);
}
/** False if it's the flip we have just seen. */
export function startFlip(heads: boolean, by: string, id: string) {
  if (id === coin.lastID) return false;
  Object.assign(coin, { heads, by, lastID: id, startedAt: performance.now(), landed: false });
  coinSounds.flick();
  setTimeout(() => coin.lastID === id && coinSounds.whoosh(), 50);
  for (const [at, strength] of impacts) setTimeout(() => coin.lastID === id && coinSounds.clink(strength), at * 1000);
  setTimeout(() => { if (coin.lastID === id) coin.landed = true; }, COIN.duration * 1000);
  return true;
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

export function drawCoin(c: CanvasRenderingContext2D, W: number, H: number, size = 76) {
  const t = coin.startedAt ? (performance.now() - coin.startedAt) / 1000 : COIN.duration;
  const f = coinFrame(coin.heads, Math.min(t, COIN.duration));
  const cx = W / 2, rest = H / 2 + size * 0.55, rise = f.height * size * 0.95;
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

