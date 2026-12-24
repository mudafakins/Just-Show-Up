// Things to do in the virtual office: drinks, the ball, lying down and reactions. The
// pictures and quiet sounds, the same as the Mac app's OfficeFun.swift.

import { Pix } from "./pix";
import { drawSnack } from "./officePantry";
import { left, type P, type Snack, SNACKS } from "./officePlan";
import type { Ball } from "./officeShared";
import { personSprite, STANDING } from "./officeSprites";
import { noise, playBuffer } from "./synth";

const INK = 0x1a1830, int = Math.trunc;

export type Reaction = "wave" | "dance" | "five" | "heart" | "laugh" | "party";
export const REACTIONS: { id: Reaction; emoji: string; help: string }[] = [
  { id: "wave", emoji: "👋", help: "Wave" }, { id: "dance", emoji: "💃", help: "Dance" }, { id: "five", emoji: "🙌", help: "High-five someone next to you" },
  { id: "heart", emoji: "❤️", help: "Heart" }, { id: "laugh", emoji: "😂", help: "Laugh" }, { id: "party", emoji: "🎉", help: "Celebrate" },
];
export const isReaction = (s?: string): s is Reaction => REACTIONS.some((r) => r.id === s);
export const REACTION_SECONDS = 2.6;

// ------------------------------------------------------------------ the ball

export const HAND_HEIGHT = 9, RIM = 45;
/** The floor under the hoop, which hangs on Room 1's wall. */
export const hoopAt = (room: number): P => ({ x: left(room) + 90, y: 106 });
export const airTime = (a: P, b: P) => 0.3 + Math.hypot(b.x - a.x, b.y - a.y) / 300;
export const shotTime = (from: P, room: number) => 0.45 + Math.hypot(from.x - hoopAt(room).x, from.y - hoopAt(room).y) / 330;
export interface BallPlace { ground: P; height: number; moving: boolean }

const between = (a: P, b: P, q: number): P => ({ x: a.x + (b.x - a.x) * q, y: a.y + (b.y - a.y) * q });
/** Two small bounces, then still. */
function settle(at: P, since: number): BallPlace {
  for (const [length, high] of [[0.36, 9], [0.22, 3.5]]) {
    if (since < length) { const q = since / length; return { ground: at, height: 4 * high * q * (1 - q), moving: true }; }
    since -= length;
  }
  return { ground: at, height: 0, moving: false };
}

/** Where a ball is at `t`. `hands` is where its holder stands, if they're in the room. */
export function placeBall(b: Ball, t: number, hands?: P): BallPlace {
  if (b.shot !== undefined && !hands) return placeShot(b, t);
  const end = hands ?? b.rest, endHeight = hands ? HAND_HEIGHT : 0;
  if (b.start === undefined || t < b.start) return { ground: end, height: endHeight, moving: false };
  const air = airTime(b.from, end), age = t - b.start;
  if (age < air) {
    const q = age / air, arc = Math.min(46, Math.hypot(end.x - b.from.x, end.y - b.from.y) * 0.3) + 5;
    return { ground: between(b.from, end, q), height: HAND_HEIGHT * (1 - q) + endHeight * q + 4 * arc * q * (1 - q), moving: true };
  }
  return hands ? { ground: end, height: endHeight, moving: false } : settle(end, age - air);
}

/** Up to the rim, then through it or off it, and two bounces. */
function placeShot(b: Ball, t: number): BallPlace {
  if (b.start === undefined || t < b.start) return { ground: b.rest, height: 0, moving: false };
  const up = shotTime(b.from, b.zone), age = t - b.start, hoop = hoopAt(b.zone);
  if (age < up) {
    const q = age / up, arc = 16 + Math.hypot(hoop.x - b.from.x, hoop.y - b.from.y) * 0.14;
    return { ground: between(b.from, hoop, q), height: HAND_HEIGHT * (1 - q) + (RIM + 4) * q + 4 * arc * q * (1 - q), moving: true };
  }
  const since = age - up, fall = b.shot === 1 ? 0.36 : 0.55, arc = b.shot === 1 ? 0 : 9;
  if (since < fall) {
    const q = since / fall;
    return { ground: between(hoop, b.rest, q), height: (RIM + 4) * (1 - q * q) + 4 * arc * q * (1 - q), moving: true };
  }
  return settle(b.rest, since - fall);
}

// ------------------------------------------------------------------ sounds: quiet, and only for me

const TAU = 2 * Math.PI, { sin, exp, min, PI } = Math;
export const officeSounds = {
  /** Off in the self-test. */
  on: true,
  pour: () => make("pour", 0.16, 1.2, (t, _, low) => low * 1.6 * min(1, t * 8) * min(1, (1.2 - t) * 6) * (0.7 + 0.3 * sin(t * 60)) + sin(TAU * (380 + 420 * t) * t) * 0.05),
  rustle: () => make("rustle", 0.12, 0.5, (t, hiss) => hiss * (0.4 + 0.6 * Math.abs(sin(t * 47) * sin(t * 19))) * min(1, (0.5 - t) * 6) * 0.7),
  nibble: () => make("nibble", 0.13, 0.7, (t, hiss, low) => (hiss * 0.4 + low) * exp(-(t % 0.23) * 34)),
  glide: () => make("glide", 0.09, 0.7, (t, hiss, low) => (hiss - low) * 0.5 * sin((PI * t) / 0.7)),
  bat: () => make("bat", 0.3, 0.12, (t, hiss) => (sin(TAU * 720 * t) * 0.8 + hiss * 0.3) * exp(-60 * t)),
  table: () => make("table", 0.22, 0.12, (t, hiss) => (sin(TAU * 1250 * t) * 0.8 + hiss * 0.2) * exp(-75 * t)),
  whoosh: () => make("whoosh", 0.05, 0.12, (t, hiss) => hiss * sin(PI * min(1, t / 0.12))),
  brew: () => make("brew", 0.15, 1.6, (t, hiss, low) => (low * 1.5 * (0.6 + 0.4 * sin(t * 130)) + hiss * 0.12) * min(1, t * 5) * min(1, (1.6 - t) * 4)),
  sip: () => make("sip", 0.14, 0.28, (t, hiss) => hiss * 0.35 * sin((PI * t) / 0.28) * (0.6 + 0.4 * sin(t * 240))),
  bounce: (strength: number) => make(`bounce${int(strength * 10)}`, 0.3 * strength, 0.16, (t, _, low) => sin(TAU * (150 - 300 * t) * t) * exp(-t * 26) + low * exp(-t * 90)),
  toss: () => make("toss", 0.14, 0.3, (t, _, low) => low * 2.2 * sin((PI * t) / 0.3)),
  clap: () => make("clap", 0.3, 0.12, (t, hiss) => hiss * exp(-t * 55) * 0.9),
  pop: () => make("pop", 0.2, 0.1, (t) => sin(TAU * (420 + 2600 * t) * t) * exp(-t * 34)),
  click: () => make("click", 0.25, 0.05, (t, hiss) => hiss * exp(-t * 190) * 0.6 + sin(TAU * 1500 * t) * exp(-t * 130) * 0.5),
  swish: () => make("swish", 0.25, 0.35, (t, hiss, low) => (hiss - low) * 0.5 * sin(PI * min(1, t / 0.35)) * exp(-t * 6)),
  rim: () => make("rim", 0.2, 0.45, (t) => (sin(TAU * 410 * t) + 0.5 * sin(TAU * 1130 * t)) * exp(-t * 13) * 0.5),
  /** Three rising notes. */
  cheer: () => make("cheer", 0.16, 0.7, (t) => [523.25, 659.25, 783.99].reduce((sum, f, n) => { const s = t - n * 0.11; return s < 0 ? sum : sum + sin(TAU * f * s) * exp(-s * 7) * 0.5; }, 0)),
  yip: () => make("yip", 0.2, 0.3, (t, hiss) => { const s = t < 0.15 ? t : t - 0.15; return sin(TAU * (520 + 500 * s) * s) * exp(-s * 26) * 0.8 + hiss * exp(-s * 50) * 0.15; }),
  munch: () => make("munch", 0.22, 1.5, (t, hiss, low) => (hiss * 0.35 + low) * exp(-(t % 0.3) * 26)),
  hop: () => make("hop", 0.14, 0.16, (t) => sin(TAU * (300 + 1500 * t) * t) * exp(-t * 16)),
  star: () => make("star", 0.13, 0.3, (t) => sin(TAU * (t < 0.07 ? 988 : 1319) * t) * exp(-t * 10)),
  splash: () => make("splash", 0.22, 0.7, (t, hiss, low) => (hiss * 0.25 + low * 1.4) * min(1, t * 40) * exp(-t * 6)),
  puff: () => make("puff", 0.24, 0.22, (t, hiss, low) => (low * 2.2 + hiss * 0.18) * exp(-t * 20)),
  jingle: () => make("jingle", 0.12, 0.5, (t) => [0, 0.07, 0.15].reduce((sum, at) => { const s = t - at; return s < 0 ? sum : sum + (sin(TAU * 2637 * s) + 0.6 * sin(TAU * 3951 * s)) * exp(-s * 16) * 0.4; }, 0)),
  thud: () => make("thud", 0.22, 0.16, (t, hiss, low) => (sin(TAU * 150 * t) + low * 1.5 + hiss * 0.2) * exp(-t * 38)),
  /** What each animal says. */
  greet(kind: string) {
    if (kind === "cat") make("meow", 0.16, 0.55, (t) => { // up, then down
      const f = 520 + 260 * sin(PI * min(1, t / 0.5)), a = TAU * f * t;
      return (sin(a) + 0.35 * sin(2 * a)) * sin(PI * min(1, t / 0.55)) * 0.7;
    });
    else if (kind === "penguin") make("honk", 0.14, 0.4, (t) => {
      const s = t < 0.2 ? t : t - 0.2;
      return (sin(TAU * 330 * s) + 0.5 * sin(TAU * 660 * s) + 0.3 * sin(TAU * 990 * s)) * exp(-s * 16) * 0.6;
    });
    else if (kind === "parrot") make("chirp", 0.14, 0.45, (t) => { const s = t % 0.15; return sin(TAU * (1500 + 5200 * s) * s) * exp(-s * 24) * 0.7; });
    else if (kind === "ray") make("bubbles", 0.2, 0.6, (t) => { const s = t % 0.14; return sin(TAU * (300 + 2600 * s) * s) * exp(-s * 30) * 0.8; });
    else officeSounds.yip();
  },
  pat: () => make("pat", 0.3, 0.14, (t, hiss, low) => low * 2.2 * exp(-t * 34) + hiss * exp(-t * 80) * 0.2),
};
function make(key: string, volume: number, seconds: number, wave: (t: number, hiss: number, low: number) => number) {
  if (!officeSounds.on) return;
  playBuffer(`office-${key}`, volume, (rate) => {
    const n = int(seconds * rate), out = noise(n), k = 1 - (1 - 0.12) ** (44_100 / rate);
    let low = 0;
    for (let i = 0; i < n; i++) { low += (out[i] - low) * k; out[i] = wave(i / rate, out[i], low); }
    return out;
  });
}

// ------------------------------------------------------------------ pictures

export function drawBall(m: Pix, x: number, y: number, turn: number) {
  m.ellipse(x, y, 6, 6, INK); m.ellipse(x, y, 5, 5, 0xfff4e0);
  const k = (turn % 3) - 1;
  m.rect(x - 1 + k * 2, y - 4, 2, 9, 0xe8505b); m.rect(x - 4, y - 1 + k, 3, 3, 0xffd873); m.rect(x + 2, y - 1 - k, 3, 3, 0x3fa0c8);
  m.rect(x - 3, y - 3, 2, 1, 0xffffff, 0.8);
}

/** A cup with its top left at (x, y). "coffee" is a coconut: what older versions pour on the beach. */
export function drawCup(m: Pix, x: number, y: number, kind: string, t: number) {
  if (SNACKS.includes(kind as Snack)) return drawSnack(m, x, y, kind as Snack);
  if (kind === "mug") { // coffee: a red mug, steaming
    m.rect(x, y + 1, 6, 6, INK); m.rect(x + 6, y + 2, 2, 4, INK); m.rect(x + 1, y + 2, 4, 4, 0xe8505b); m.rect(x + 1, y + 2, 4, 1, 0x5a3320); m.rect(x + 6, y + 3, 1, 2, 0xe8505b);
    for (let i = 0; i < 2; i++) {
      const q = (t * 0.7 + i * 0.5) % 1;
      m.rect(x + 1 + i * 2 + Math.round(Math.sin(q * 6 + i)), y - int(q * 6), 1, 2, 0xffffff, 0.8 * (1 - q));
    }
    return;
  }
  if (kind === "coffee") {
    m.soft(x - 1, y, 8, 8, INK); m.soft(x, y + 1, 6, 6, 0x8a5a34); m.rect(x + 1, y + 1, 4, 2, 0xfff4e0); m.rect(x + 4, y - 3, 1, 4, 0xe8505b);
  } else {
    m.rect(x, y, 6, 7, INK); m.rect(x + 1, y + 1, 4, 5, 0xd8f3ff); m.rect(x + 1, y + 3, 4, 3, 0x5fb8ea);
  }
}

const HEART = [".##.##.", "#oo#oo#", "#ooooo#", "#ooooo#", ".#ooo#.", "..#o#..", "...#..."];
const FACE = ["...#####...", "..#ooooo#..", ".#ooooooo#.", "#oo#ooo#oo#", "#o#o#o#o#o#", "#ooooooooo#", "#b#######b#", "#b#wwwww#b#", ".#o#rrr#o#.", "..#o###o#..", "...#####..."];
const NOTE = ["..##", "..#.", "..#.", "###.", "###."];

/** What floats over someone's head; (x, y) is just above it. */
export function drawReaction(m: Pix, kind: Reaction, x: number, y: number, age: number) {
  const fade = Math.min(1, Math.max(0, (REACTION_SECONDS - age) * 3));
  if (kind === "heart") for (let i = 0; i < 3; i++) {
    const a = age - i * 0.45;
    if (a > 0) m.picture(HEART, x - 3 + [0, -8, 8][i] + int(2 * sin(a * 5)), y - 8 - int(a * 11), { "#": INK, o: 0xff4d6d }, fade);
  } else if (kind === "laugh") m.picture(FACE, x - 5, y - 11 - (int(age * 9) % 2), { "#": INK, o: 0xffd84d, w: 0xffffff, r: 0xe8505b, b: 0x64b4ff }, fade);
  else if (kind === "party") for (let i = 0; i < 22; i++) {
    const side = ((i * 37) % 23) - 11, up = 26 + ((i * 53) % 17);
    m.rect(int(x + side * Math.min(1.6, age * 1.8)), int(y + 4 - up * age * 1.7 + 27 * age * age), 2, (i % 2) + 1, [0xff4d6d, 0xffd84d, 0x4be08a, 0x5fb8ea, 0xc58bff][i % 5], fade);
  } else if (kind === "dance") for (let i = 0; i < 2; i++) {
    const a = (age * 0.8 + i * 0.5) % 1;
    m.picture(NOTE, x + (i === 0 ? -13 : 9), y + 4 - int(a * 12), { "#": i === 0 ? 0xffffff : 0xffd84d }, fade * (1 - a * 0.6));
  }
}

/** Notes drifting up from a music player. */
export function drawNotes(m: Pix, x: number, y: number, t: number) {
  for (let i = 0; i < 2; i++) {
    const q = (t * 0.45 + i * 0.5) % 1;
    m.picture(NOTE, x + (i === 0 ? -10 : 5) + int(3 * sin(q * 7 + i)), y - int(q * 15), { "#": i === 0 ? 0xffffff : 0xffd84d }, 1 - q);
  }
}

export function drawSpark(m: Pix, x: number, y: number, age: number) {
  if (age <= 0.15 || age >= 0.75) return;
  const r = 2 + int((age - 0.15) * 12);
  for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [-1, -1], [1, -1], [-1, 1]]) m.rect(x + dx * r, y + dy * r, 2, 2, 0xffe066);
  m.rect(x - 1, y - 1, 3, 3, 0xffffff);
}

const flat = new WeakMap<Pix, Pix>();
/** Someone lying on their back with their eyes shut, head to the left. */
export function lying(id: string, shirt: number): Pix {
  const s = personSprite(id, shirt, { ...STANDING, blink: true });
  let m = flat.get(s);
  if (!m) {
    flat.set(s, (m = new Pix(s.h, s.w)));
    const from = s.g.getImageData(0, 0, s.w, s.h), to = m.g.createImageData(m.w, m.h);
    for (let y = 0; y < s.h; y++) for (let x = 0; x < s.w; x++) for (let k = 0; k < 4; k++) to.data[((s.w - 1 - x) * m.w + y) * 4 + k] = from.data[(y * s.w + x) * 4 + k];
    m.g.putImageData(to, 0, 0);
  }
  return m;
}

const lit = new WeakMap<Pix, Pix>();
/** A picture with a bright line round it, one pixel bigger on every side. */
export function glow(p: Pix): Pix {
  let m = lit.get(p);
  if (!m) {
    m = new Pix(p.w + 2, p.h + 2);
    m.blit(p, 1, 1);
    lit.set(p, m.outlined(0xffffff));
  }
  return m;
}
