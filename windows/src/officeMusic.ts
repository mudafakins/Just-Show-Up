// The music players in the virtual office: three original tunes, written out as notes and
// played by a small synthesiser, the same as the Mac app's OfficeMusic.swift. Everyone in
// a room is at the same place in the tune.

import { sound } from "./synth";

export interface Tune {
  name: string; emoji: string; tempo: number;
  /** One chord a bar, as MIDI notes, bass first. */
  chords: number[][];
  /** Melody: beat, MIDI note, length in beats. */
  melody: number[][];
  /** Beats in a bar with a soft drum, and with a brushed one. */
  drum?: number[]; brush?: number[];
  /** How long a pad or a plucked note rings. */
  ring?: number;
}
export const TUNE_LIST: Tune[] = [
        { name: "Sunny Desk", emoji: "☀️", tempo: 92,
                   chords: [[48, 64, 67, 71], [45, 60, 64, 67], [41, 60, 65, 69], [43, 59, 62, 67], [48, 64, 67, 71], [52, 59, 64, 67], [41, 60, 65, 69], [43, 59, 65, 67],
                            [45, 60, 64, 67], [40, 59, 64, 67], [41, 60, 65, 69], [48, 60, 64, 67], [50, 60, 65, 69], [43, 59, 62, 67], [41, 60, 65, 69], [43, 59, 65, 67]],
                   melody: [[0, 76, 1], [1.5, 79, 0.5], [2, 83, 1.5], [4, 81, 1], [5.5, 79, 0.5], [6, 76, 1.5], [8, 77, 1], [9, 81, 1], [10.5, 84, 1.5], [13, 83, 1], [14, 79, 2],
                            [16, 76, 0.5], [16.5, 79, 0.5], [17, 84, 2], [20, 83, 1], [21.5, 79, 1.5], [24, 81, 1.5], [26, 77, 1], [27, 76, 1], [28, 74, 3],
                            [32, 72, 1], [33.5, 76, 0.5], [34, 81, 2], [36, 79, 1], [37.5, 76, 1.5], [40, 77, 1], [41, 79, 0.5], [41.5, 81, 2], [44, 79, 1], [45.5, 76, 2],
                            [48, 77, 1], [49, 81, 1], [50, 86, 1.5], [52, 83, 1], [53.5, 81, 0.5], [54, 79, 2], [56, 81, 1], [57.5, 77, 0.5], [58, 76, 1.5], [60, 74, 1], [61, 71, 1], [62, 74, 2]],
                   drum: [0, 2.5], brush: [1, 3] },
        { name: "Slow Tide", emoji: "🌊", tempo: 66,
                   chords: [[41, 57, 60, 64], [38, 57, 60, 65], [46, 58, 62, 65], [36, 58, 60, 64], [41, 57, 60, 64], [45, 55, 60, 64], [46, 58, 62, 69], [36, 55, 60, 64], [43, 58, 62, 65], [41, 57, 60, 69]],
                   melody: [[0, 72, 3], [3, 69, 1], [4, 74, 3], [8, 77, 2], [10, 74, 2], [12, 72, 3], [15.5, 70, 0.5], [16, 69, 3], [20, 76, 2], [22, 72, 2], [24, 74, 1.5], [26, 77, 2],
                            [28, 79, 3], [32, 77, 2], [34, 74, 2], [36, 72, 3.5]],
                   ring: 4.2 },
        { name: "Night Lights", emoji: "🌙", tempo: 78,
                   chords: [[45, 55, 60, 64], [50, 57, 60, 65], [43, 59, 65, 69], [48, 59, 64, 67], [41, 57, 60, 64], [50, 57, 60, 65], [40, 56, 62, 67], [45, 55, 60, 64],
                            [45, 55, 60, 64], [50, 57, 60, 65], [43, 59, 65, 69], [48, 59, 64, 71]],
                   melody: [[0.67, 76, 0.7], [1.33, 79, 1], [3, 76, 1], [4.67, 77, 0.7], [5.33, 74, 2], [8.67, 71, 0.7], [9.33, 74, 0.7], [10, 77, 1.5], [12, 76, 2.5],
                            [16.67, 72, 0.7], [17.33, 76, 1], [19, 72, 1], [20.67, 74, 0.7], [21.33, 77, 2], [24.67, 80, 1], [26, 76, 1.5], [28, 72, 3],
                            [32.67, 81, 0.7], [33.33, 79, 1], [35, 76, 1], [36.67, 77, 0.7], [37.33, 81, 2], [40.67, 79, 0.7], [41.33, 77, 0.7], [42, 74, 1.5], [44, 71, 3]],
                   drum: [0, 1.67, 2.67], brush: [0.67, 1, 1.67, 2.67, 3, 3.67], ring: 2.8 },
    ];
export const TUNE_RATE = 22_050;
export const tuneSeconds = (t: Tune) => (t.chords.length * 4 * 60) / t.tempo;

/** The whole tune once, a bar at a time so the window doesn't stutter. Notes ringing past the end carry on at the start, so it loops cleanly. */
export async function renderTune(tune: Tune): Promise<Float32Array<ArrayBuffer>> {
  const { tempo, chords, melody, drum = [], brush = [], ring = 2.4 } = tune, rate = TUNE_RATE;
  const n = Math.trunc(tuneSeconds(tune) * rate), beat = 60 / tempo, out = new Float32Array(n), { sin, exp, min, PI } = Math;
  const add = (at: number, length: number, wave: (t: number) => number) => {
    const from = Math.trunc(at * beat * rate), count = Math.trunc(length * rate);
    for (let i = 0; i < count; i++) out[(from + i) % n] += wave(i / rate);
  };
  const pitch = (note: number) => 2 * PI * 440 * 2 ** ((note - 69) / 12), breathe = () => new Promise((r) => setTimeout(r, 0));
  for (const [bar, chord] of chords.entries()) {
    const at = bar * 4;
    chord.forEach((note, k) => {
      const w = pitch(note), long = 4 * beat + 0.8;
      if (k === 0) add(at, long, (t) => (sin(w * t) + 0.25 * sin(2 * w * t)) * min(1, t * 40) * exp(-t * 0.9) * min(1, (long - t) * 3) * 0.2);
      // A soft electric piano, the notes rolled slightly.
      else add(at + k * 0.03, long, (t) => (sin(w * t + 0.5 * exp(-t * 5) * sin(2 * w * t)) + 0.18 * sin(w * 1.003 * t)) * min(1, t * 60) * exp((-t / ring) * 1.6) * min(1, (long - t) * 3) * 0.085);
    });
    for (const b of drum) add(at + b, 0.22, (t) => sin(2 * PI * (52 * t + 1.1 * (1 - exp(-t * 32)))) * exp(-t * 17) * 0.24);
    let seed = (0x9e3779b9 + bar) >>> 0, low = 0;
    for (const b of brush) add(at + b, 0.09, (t) => {
      seed = (Math.imul(seed, 1_664_525) + 1_013_904_223) >>> 0;
      const hiss = (seed / 0xffffffff) * 2 - 1;
      low += (hiss - low) * 0.35;
      return (hiss - low) * exp(-t * 48) * 0.035;
    });
    await breathe();
  }
  for (const [i, [at, note, length]] of melody.entries()) {
    const w = pitch(note), long = length * beat + 0.9;
    add(at, long, (t) => (sin(w * t) + 0.3 * exp(-t * 7) * sin(3 * w * t) + 0.12 * sin(2 * w * t)) * min(1, t * 90) * exp((-t / ring) * 1.9) * min(1, (long - t) * 4) * 0.13);
    if (i % 6 === 5) await breathe();
  }
  let peak = 0.01;
  for (const v of out) peak = Math.max(peak, Math.abs(v));
  return out.map((v) => (v / peak) * 0.85);
}

export const MUSIC_NORMAL = 0.3, MUSIC_UNDER_TALK = 0.07;

/** Plays the tune of the room I'm in, only on this computer. */
export class OfficeMusic {
  /** What should be heard now, and how loud: also for the self-test. */
  tune = 0; loudness = 0;
  /** Off in the self-test. */
  on = true;
  private player?: { tune: number; source: AudioBufferSourceNode; gain: GainNode; volume: number; from: number; seconds: number };
  private ready = new Map<number, AudioBuffer>();
  private making = new Set<number>();

  get heard() {
    const p = this.player;
    return p && { tune: p.tune, volume: p.volume, at: (sound().currentTime - p.from) % p.seconds };
  }

  /** Called on every step. `tune` 0 is silence; `started` is when it was put on. */
  play(tune: number, started: number, now: number, talking: boolean, dt: number) {
    this.tune = tune;
    this.loudness = tune === 0 ? 0 : talking ? MUSIC_UNDER_TALK : MUSIC_NORMAL;
    if (!this.on) return;
    const old = this.player;
    if (old && old.tune !== tune) {
      // Fade the last one out first.
      this.setVolume(old.volume - dt * 0.8);
      if (old.volume > 0.005) return;
      this.silence();
    }
    if (tune <= 0) return;
    if (!this.player) {
      const buffer = this.ready.get(tune);
      if (!buffer) return void this.prepare(tune);
      const ctx = sound(), source = ctx.createBufferSource(), gain = ctx.createGain(), seconds = buffer.duration, at = (((now - started) % seconds) + seconds) % seconds;
      void ctx.resume();
      source.buffer = buffer;
      source.loop = true;
      gain.gain.value = 0;
      source.connect(gain).connect(ctx.destination);
      source.start(0, at);
      this.player = { tune, source, gain, volume: 0, from: ctx.currentTime - at, seconds };
    }
    const gap = this.loudness - this.player.volume, most = dt * (gap < 0 ? 0.9 : 0.25);
    if (gap) this.setVolume(this.player.volume + Math.max(-most, Math.min(most, gap)));
  }
  private setVolume(v: number) {
    const p = this.player!, ctx = sound();
    p.volume = Math.max(0, v);
    p.gain.gain.setTargetAtTime(p.volume, ctx.currentTime, 0.02);
  }
  /** Stops at once: my office closed. */
  silence() {
    this.player?.source.stop();
    this.player?.gain.disconnect();
    this.player = undefined;
  }
  private async prepare(tune: number) {
    if (this.making.has(tune) || !TUNE_LIST[tune - 1]) return;
    this.making.add(tune);
    const wave = await renderTune(TUNE_LIST[tune - 1]), buffer = sound().createBuffer(1, wave.length, TUNE_RATE);
    buffer.copyToChannel(wave, 0);
    this.ready.set(tune, buffer);
  }
}
