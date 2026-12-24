// The two games that travel over the call, so everyone in the room can play or watch,
// older versions included: who's in my room, and messages to and from them. The panel owns
// the call; it forwards "games" messages from the room to the office window, sends ours to
// the room, and tells us who's who.
import { emitTo, listen } from "@tauri-apps/api/event";
import { sound, soundsOn } from "./synth";

export interface CallPeople {
  me: string;
  inRoom: boolean;
  peers: string[];
  names: Record<string, string>;
  colors: Record<string, string>;
}
let ctx: CallPeople = { me: "", inRoom: false, peers: [], names: {}, colors: {} };
export const me = () => ctx.me || undefined;
export const inRoom = () => ctx.inRoom;
export const isPeer = (id: string) => ctx.peers.includes(id);
export const nameFor = (id: string) => (id === ctx.me ? "You" : ctx.names[id] ?? "Teammate");
export const colorFor = (id: string) => ctx.colors[id] ?? "#ff2d55";
export const lower = (id?: string | null) => (id ? id.toLowerCase() : undefined);
/** The Mac compares ids in upper case; so must we, to agree on who keeps a seat. */
export const before = (a: string, b: string) => a.toUpperCase() < b.toUpperCase();

export interface CallMessage {
  t: string;
  heads?: boolean; flip?: string; side?: string;
  left?: string; right?: string; scoreL?: number; scoreR?: number; phase?: string; winner?: string;
  bx?: number; by?: number; vx?: number; vy?: number; y?: number; x?: number; bz?: number; vz?: number;
  server?: string; swinging?: boolean; lob?: boolean; cx?: number; cy?: number;
}
export function sendCall(m: CallMessage, reliable: boolean) {
  if (inRoom()) void emitTo("main", "games-send", { text: JSON.stringify(m), reliable }).catch(() => {});
}

/** Starts listening. `heard` gets each message with its sender's id, `changed` hears of people coming and going. */
export function listenToCall(heard: (m: CallMessage, from: string) => void, changed: () => void) {
  void listen<CallPeople>("games-context", (e) => { ctx = e.payload; changed(); }).catch(() => {});
  void listen<{ text: string; from: string }>("games-message", (e) => {
    let m: CallMessage;
    try { m = JSON.parse(e.payload.text); } catch { return; }
    if (m && typeof m.t === "string") heard(m, e.payload.from.toLowerCase());
  }).catch(() => {});
  void emitTo("main", "games-ready", {}).catch(() => {});
}
/** For the preview and the self-test: a call without the panel. */
export function pretendCall(people: CallPeople, changed: () => void) { ctx = people; changed(); }

export function blip() {
  if (!soundsOn()) return;
  const audio = sound(), o = audio.createOscillator(), g = audio.createGain();
  o.frequency.value = 1318.5; g.gain.setValueAtTime(0.08, audio.currentTime); g.gain.exponentialRampToValueAtTime(0.0001, audio.currentTime + 0.12);
  o.connect(g).connect(audio.destination); o.start(); o.stop(audio.currentTime + 0.13);
}
