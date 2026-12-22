// Sounds worked out by the app itself rather than recorded, for the games and the office.

export const soundsOn = () => localStorage.getItem("playSounds") !== "0";
let audio: AudioContext | undefined;
/** This window's sound. */
export const sound = () => (audio ??= new AudioContext());
const buffers = new Map<string, AudioBuffer>();
export function noise(n: number): Float32Array<ArrayBuffer> {
  let seed = 0x9e3779b9;
  const out = new Float32Array(n);
  for (let i = 0; i < n; i++) { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; out[i] = (seed / 0xffffffff) * 2 - 1; }
  return out;
}
export function playBuffer(key: string, volume: number, make: (rate: number) => Float32Array<ArrayBuffer>) {
  if (!soundsOn()) return;
  const audio = sound();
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
