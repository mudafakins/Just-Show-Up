// The office's other look: an original little beach house alone on a tropical island,
// the same as the Mac app's OfficeIsland.swift. It uses the office's floor plan, so people
// on either look see each other in the same places; only the pictures differ.

import { center, DESK_H, DESKS, FLOOR_END, idiv, left, ROOM_W, SOFAS, WALL_H } from "./office";
import { mix, Pix, type Prop } from "./pix";

/** What the sky is doing at an hour of the day. `night` is 0 by day and 1 at night. */
export interface Sky { top: number; bottom: number; sea: number; tint: number; tintAmount: number; night: number }

const HOURS: [number, Sky][] = (() => {
  const night = { top: 0x22327c, bottom: 0x4d6bb4, sea: 0x2f62a0, tint: 0x0a1038, tintAmount: 0.42, night: 1 };
  const morning = { top: 0x86c5ee, bottom: 0xffd9b8, sea: 0x53bfd0, tint: 0xffa070, tintAmount: 0.12, night: 0 };
  const day = { top: 0x55b8f0, bottom: 0xc4eefa, sea: 0x35b9cc, tint: 0xffffff, tintAmount: 0, night: 0 };
  const sunset = { top: 0x7d5fb0, bottom: 0xffa56b, sea: 0x5a8fb8, tint: 0xff6a3c, tintAmount: 0.17, night: 0.25 };
  return [[0, night], [5, night], [6.5, morning], [8.5, day], [16.5, day], [18.5, sunset], [20, night], [24, night]];
})();

export function skyAt(hour: number): Sky {
  const h = Math.min(24, Math.max(0, hour)), i = Math.max(1, HOURS.findIndex(([at]) => at >= h));
  const [h0, a] = HOURS[i - 1], [h1, b] = HOURS[i], t = (h - h0) / (h1 - h0), m = (x: number, y: number) => x + (y - x) * t;
  return { top: mix(a.top, b.top, t), bottom: mix(a.bottom, b.bottom, t), sea: mix(a.sea, b.sea, t),
    tint: mix(a.tint, b.tint, t), tintAmount: m(a.tintAmount, b.tintAmount), night: m(a.night, b.night) };
}

/** The picture is bigger than the floor plan: sky above, sea and sand around. */
export const IW = 624, IH = 432, ILEFT = 32, ITOP = 44;
const INK = 0x2a1a24, WOOD = 0x9a6238, WOOD_DARK = 0x6e4228, WOOD_LIGHT = 0xc98f56;
export const ISLAND_THEMES = [
  { wall: 0xf09a84, floor: 0xd3a06a, rug: 0xd9604f, accent: 0xffb3a1 },
  { wall: 0x8fd0b4, floor: 0xcb9a68, rug: 0x3f9c86, accent: 0x9ff0d0 },
  { wall: 0xf4d27a, floor: 0xd6a466, rug: 0xe09a3a, accent: 0xffe08a },
];
const int = Math.trunc;

/** Where the sand ends at the bottom, for a column of the picture. */
const shore = (x: number) => 408 - int(50 * (Math.abs(x - 312) / 312) ** 14);
/** Where the sand begins down the sides of the house. */
const backShore = (x: number) => 214 - int(Math.min(x, IW - 1 - x) * 1.3);

// ------------------------------------------------------------------ painted once for each time of day

/** Sky, sea, sand and the rooms, without the roof. */
function paintGround(sky: Sky): Pix {
  const m = new Pix(IW, IH);
  for (let y = 0; y < 74; y++) m.rect(0, y, IW, 1, mix(sky.top, sky.bottom, y / 74));
  for (let y = 74; y < IH; y++) m.rect(0, y, IW, 1, mix(mix(sky.sea, 0x0a3a6a, 0.35), sky.sea, Math.min(1, (y - 74) / 130)));
  m.rect(0, 74, IW, 1, mix(sky.bottom, 0xffffff, 0.4));
  // Sun by day, moon by night
  if (sky.night < 0.6) {
    m.ellipse(46, 24, 13, 13, 0xfff3c0, 0.35); m.ellipse(46, 24, 9, 9, mix(0xfff0a8, 0xff9a5c, Math.min(1, sky.tintAmount * 5)));
  } else {
    m.ellipse(580, 22, 8, 8, 0xf6f2d8); m.ellipse(577, 20, 2, 2, 0xd9d3b4); m.ellipse(583, 25, 1, 1, 0xd9d3b4);
  }
  // The island
  for (let x = 0; x < IW; x++) {
    const from = x < 34 || x > IW - 35 ? backShore(x) : 214, to = shore(x);
    m.rect(x, from, 1, to - from, 0xf2d79c);
    m.rect(x, from, 1, 3, 0xffffff, 0.7);
    m.rect(x, to - 9, 1, 9, 0xd9b679);
  }
  // Speckles, shells and tufts of grass
  for (let i = 0; i < 330; i++) {
    const x = (i * 197 + 31) % IW, y = 306 + (i * 89) % 92;
    if (y < shore(x) - 10) m.rect(x, y, 2, 1, i % 3 === 0 ? 0xffedc2 : 0xdcbc80);
  }
  for (const [x, y] of [[150, 388], [424, 380], [268, 394], [560, 372]]) { m.soft(x, y, 5, 4, 0xffffff); m.rect(x + 1, y + 1, 1, 2, 0xf2a3a0); m.rect(x + 3, y + 1, 1, 2, 0xf2a3a0); }
  for (const [x, y] of [[12, 344], [604, 350], [10, 262], [610, 272]]) for (let k = 0; k < 4; k++) m.rect(x + k * 3 - 4, y - 4 - (k % 2) * 3, 1, 5 + (k % 2) * 3, 0x4f9d55);

  m.origin(ILEFT, ITOP);
  // Shade under the eaves and round the house
  m.rect(-2, 262, 564, 5, 0x8a5a3a, 0.35);
  for (let room = 1; room <= 3; room++) paintRoom(m, room, sky);
  for (let post = 0; post <= 3; post++) {
    const x = post * 185;
    m.rect(x, 0, 5, FLOOR_END, INK); m.rect(x + 1, 0, 3, FLOOR_END, WOOD); m.rect(x + 1, 0, 1, FLOOR_END, WOOD_LIGHT);
  }
  m.text("BEACH", 270, 322, 0xc9a566);
  m.origin(0, 0);
  return m;
}

const STAR = ["........#........", ".......###.......", ".......###.......", "......#####......", "################.", ".##############..", "...##########....", "....########.....", "....########.....", "...####..####....", "...###....###....", "..##........##..."];

function paintRoom(m: Pix, room: number, sky: Sky) {
  const t = ISLAND_THEMES[room - 1], x = left(room), w = ROOM_W, wall = WALL_H;
  // Floorboards running away from us
  const deep = FLOOR_END - wall, seam = mix(t.floor, 0x6a3c22, 0.22);
  for (let c = 0; c < 15; c++) {
    const bx = x + c * 12, joint = wall + 30 + (c * 71 + room * 17) % 150;
    m.rect(bx, wall, 12, deep, [t.floor, mix(t.floor, 0x7a4a2a, 0.07), mix(t.floor, 0xfff0d0, 0.1)][(c * 5 + room) % 3]);
    m.rect(bx, wall, 1, deep, seam);
    m.rect(bx, joint, 12, 1, seam); m.rect(bx + 3, joint - 3, 1, 1, seam); m.rect(bx + 9, joint + 3, 1, 1, seam);
    m.rect(bx + 4 + c % 4, wall + (c * 43) % 170, 1, 14, seam, 0.5);
  }
  m.rect(x, wall, w, 6, 0x3a1a10, 0.28); m.rect(x, wall, 3, FLOOR_END - wall, 0x3a1a10, 0.2);
  // Round woven rug
  m.ellipse(x + 90, 222, 34, 13, mix(t.rug, 0x3a1a10, 0.35));
  [t.rug, 0xfff0d0, t.rug, 0xfff0d0].forEach((c, i) => m.ellipse(x + 90, 221, 32 - i * 8, 12 - i * 3, c));
  // Light through the round window
  for (let row = 0; row < 90; row++) {
    const half = 19 + idiv(row, 9);
    m.rect(x + 40 + idiv(row, 3) - half, wall + row, half * 2, 1, 0xfff2c0, 0.16 * (1 - sky.night) * (1 - row / 90));
  }

  // Painted board wall
  m.rect(x, 0, w, wall, t.wall);
  for (let i = 0; i < w; i += 15) { m.rect(x + i, 4, 1, wall - 9, 0x5a2a20, 0.13); m.rect(x + i + 1, 4, 1, wall - 9, 0xffffff, 0.12); }
  m.rect(x, 0, w, 3, WOOD_DARK); m.rect(x, 3, w, 3, 0x5a2a20, 0.2);
  m.rect(x, wall - 6, w, 6, 0xfff4e0); m.rect(x, wall - 1, w, 1, INK);

  // Round window, looking out to sea
  m.ellipse(x + 40, 29, 21, 21, INK); m.ellipse(x + 40, 29, 20, 20, 0xfff4e0); m.ellipse(x + 40, 29, 17, 17, INK);
  for (let dy = -16; dy <= 16; dy++) {
    const half = int(Math.sqrt(16 * 16 - dy * dy));
    m.rect(x + 40 - half, 29 + dy, half * 2, 1, dy < 3 ? mix(sky.top, sky.bottom, (dy + 16) / 19) : mix(sky.sea, 0x0a3a6a, 0.2 - dy / 100));
  }
  m.rect(x + 28, 36, 7, 1, 0xffffff, 0.6); m.rect(x + 44, 39, 8, 1, 0xffffff, 0.6);
  if (room === 2) { m.rect(x + 42, 24, 1, 8, 0xffffff); m.rect(x + 38, 25, 4, 6, 0xffffff); m.rect(x + 37, 32, 10, 2, 0xd9604f); } // a far sail
  else m.soft(x + 30 + room * 2, 19, 12, 4, 0xffffff, 0.85);
  m.rect(x + 39, 13, 2, 33, 0xfff4e0); m.rect(x + 24, 28, 33, 2, 0xfff4e0);

  // Driftwood sign on a rope
  m.rect(x + 80, 5, 1, 5, 0xe9d9b0); m.rect(x + 99, 5, 1, 5, 0xe9d9b0);
  m.soft(x + 74, 9, 32, 12, INK); m.soft(x + 75, 10, 30, 10, WOOD_LIGHT); m.rect(x + 76, 18, 28, 1, WOOD);
  m.text(`ROOM ${room}`, x + 79, 12, 0x4a2a1c);
  if (room === 1) { // starfish
    m.stamp(STAR, x + 82, 27, 0xb8503f); m.stamp(STAR, x + 82, 26, 0xffcf5c);
    m.rect(x + 89, 31, 1, 3, 0xe09a3a); m.rect(x + 87, 33, 5, 1, 0xe09a3a);
  } else if (room === 2) { // life ring
    m.ellipse(x + 90, 34, 10, 10, INK); m.ellipse(x + 90, 34, 9, 9, 0xffffff);
    m.rect(x + 88, 25, 4, 5, 0xe05a4f); m.rect(x + 88, 39, 4, 5, 0xe05a4f); m.rect(x + 81, 32, 5, 4, 0xe05a4f); m.rect(x + 94, 32, 5, 4, 0xe05a4f);
    m.ellipse(x + 90, 34, 4, 4, INK); m.ellipse(x + 90, 34, 3, 3, t.wall);
  } else { // island map
    m.rect(x + 79, 25, 22, 17, INK); m.rect(x + 80, 26, 20, 15, 0xf6e6bd); m.ellipse(x + 88, 34, 5, 3, 0x7cc98a);
    m.stamp(["#.#", ".#.", "#.#"], x + 93, 29, 0xe05a4f);
  }
  // Old television on a wall shelf (its picture is drawn live)
  m.rect(x + 134, 4, 1, 6, INK); m.rect(x + 148, 4, 1, 6, INK); m.rect(x + 130, 3, 5, 1, INK); m.rect(x + 148, 3, 5, 1, INK);
  m.soft(x + 112, 9, 58, 36, INK); m.soft(x + 113, 10, 56, 34, WOOD_DARK); m.rect(x + 114, 10, 54, 2, WOOD);
  m.soft(x + 115, 13, 42, 28, INK);
  m.ellipse(x + 163, 18, 3, 3, 0xe9d9b0); m.ellipse(x + 163, 26, 3, 3, 0xe9d9b0); for (let k = 0; k < 3; k++) m.rect(x + 160, 33 + k * 3, 6, 1, 0x3a2018);
  m.rect(x + 108, 45, 66, 3, WOOD_LIGHT); m.rect(x + 108, 48, 66, 1, INK, 0.5);
}

/** Sloped tiles with a round attic window: drawn after the clouds, so they pass behind. */
function paintRoof(sky: Sky): Pix {
  const m = new Pix(IW, 50), tile = 0xc9503f, light = 0xe8745a, dark = 0x96362f;
  for (let y = 14; y < 47; y++) {
    const inset = 108 - idiv((y - 14) * 90, 32), row = idiv(y - 14, 6);
    m.rect(inset, y, IW - inset * 2, 1, (y - 14) % 6 === 5 ? dark : (y - 14) % 6 === 0 ? light : tile);
    for (let x = inset + 4 + (row % 2) * 6; x < IW - inset - 2; x += 12) m.rect(x, y, 1, 1, dark);
  }
  m.rect(104, 12, IW - 208, 4, dark); m.rect(104, 11, IW - 208, 2, light);
  m.rect(16, 45, IW - 32, 4, 0xfff4e0); m.rect(16, 48, IW - 32, 1, INK);
  // Attic
  for (let y = 0; y < 12; y++) m.rect(312 - 8 - y * 2, 3 + y, 16 + y * 4, 1, y % 4 === 3 ? dark : tile);
  m.rect(288, 15, 48, 28, INK); m.rect(289, 15, 46, 27, 0xfff4e0); m.rect(286, 14, 52, 2, dark);
  m.ellipse(312, 28, 10, 10, INK); m.ellipse(312, 28, 9, 9, WOOD_LIGHT);
  m.ellipse(312, 28, 7, 7, mix(0x9fdcf0, 0xffd873, sky.night)); m.rect(311, 21, 2, 15, WOOD_LIGHT); m.rect(305, 27, 15, 2, WOOD_LIGHT);
  // A weather vane shaped like a fish
  m.rect(160, 2, 1, 10, INK); m.soft(154, 1, 10, 5, 0xe9d9b0); m.rect(164, 0, 3, 2, 0xe9d9b0); m.rect(164, 4, 3, 2, 0xe9d9b0); m.rect(156, 2, 1, 1, INK);
  return m.outlined(INK);
}

// ------------------------------------------------------------------ furniture, at the same spots as the office's

function buildProps(): Prop[] {
  const all: Prop[] = [], add = (pic: Pix, x: number, top: number, y: number) => all.push({ pic, x, top, y });
  const plant = pot(), shelf = shells();
  for (let room = 1; room <= 3; room++) {
    const x = left(room);
    DESKS.forEach((d, i) => {
      add(table(room, room * 4 + i), x + d[0] - 1, d[1] - 5, d[1] + DESK_H);
      for (const s of [17, 51]) add(cushion(room, s === 17), x + d[0] + s - 10, d[1] - 11, d[1] - 4);
    });
    for (const wx of [x, x + 106]) add(porch(room), wx, 243, 262);
    add(plant, x + 3, 206, 244);
    add(room === 1 ? fishTank() : room === 2 ? fan() : boards(), x + 25, 206, 243);
    if (room === 3) add(hammock(), x + 128, 206, 244);
    else { add(shelf, x + 130, 206, 243); add(plant, x + 153, 206, 244); }
  }
  SOFAS.forEach((s, i) => {
    add(parasol(i), s[0] + 5, s[1] - 24, s[1] + 15);
    add(deckChairs(i), s[0] - 3, s[1] - 6, s[1] + 17);
  });
  add(drinks(), 0, 252, 297);
  add(coolBox(), 512, 262, 297);
  add(palm(false), -34, 74, 300);
  add(palm(true), 534, 88, 312);
  return all.sort((a, b) => a.y - b.y);
}

function made(w: number, h: number, draw: (m: Pix) => void): Pix {
  const m = new Pix(w, h);
  draw(m);
  return m.outlined(INK);
}

const table = (room: number, seed: number) => made(70, 38, (m) => {
  // Straw mat, short legs, thick top
  m.rect(2, 26, 66, 10, 0xe3c886); m.rect(2, 26, 66, 2, 0xb99a5c); m.rect(2, 34, 66, 2, ISLAND_THEMES[room - 1].rug);
  for (let x = 6; x < 66; x += 6) m.rect(x, 28, 1, 6, 0xcdb070);
  m.rect(6, 21, 5, 9, 0x5f3722); m.rect(59, 21, 5, 9, 0x5f3722);
  m.soft(1, 6, 68, 17, 0xa5673c); m.rect(3, 6, 64, 2, 0xc98a58); m.rect(1, 19, 68, 4, 0x7d4a2b); m.rect(10, 13, 14, 1, 0x935a34); m.rect(40, 10, 18, 1, 0x935a34);
  [18, 52].forEach((x, i) => {
    m.soft(x - 8, 8, 16, 10, 0x3d4263); m.soft(x - 7, 8, 14, 8, 0x8f98c0); m.rect(x - 6, 8, 12, 1, 0xbcc4e4); m.rect(x - 1, 11, 2, 2, 0xffffff);
    m.rect(x - 9, 17, 18, 1, 0x2d3150);
    const thing = (seed + i * 3) % 5;
    if (thing === 0) { m.soft(x + 10, 9, 6, 7, 0x8a5a34); m.rect(x + 11, 9, 4, 2, 0xfff4e0); m.rect(x + 13, 5, 1, 4, 0xe05a4f); } // coconut drink
    else if (thing === 1) { m.rect(x - 15, 9, 6, 8, 0xfff6e0); m.rect(x - 14, 11, 4, 1, 0xa9a5b8); m.rect(x - 14, 13, 3, 1, 0xa9a5b8); }
    else if (thing === 2) { m.soft(x + 9, 9, 7, 7, 0x58b368); m.rect(x + 10, 11, 5, 3, 0xe8505b); m.rect(x + 11, 12, 1, 1, INK); m.rect(x + 13, 12, 1, 1, INK); } // watermelon
    else if (thing === 3) { m.rect(x - 15, 12, 6, 4, 0xffffff); m.soft(x - 15, 9, 6, 4, 0xffb0c4); m.rect(x - 13, 8, 2, 1, 0xe05a4f); } // shaved ice
    else { m.ellipse(x + 12, 13, 3, 3, 0xffa63d); m.rect(x + 12, 9, 2, 1, 0x4f9d55); }
  });
});

const cushion = (room: number, first: boolean) => made(20, 14, (m) => {
  const c = first ? ISLAND_THEMES[room - 1].rug : 0x5b86c9;
  m.soft(1, 3, 18, 9, mix(c, 0x201030, 0.25)); m.soft(1, 2, 18, 7, c); m.rect(4, 3, 9, 1, mix(c, 0xffffff, 0.4)); m.rect(9, 5, 2, 1, mix(c, 0x201030, 0.4));
});

function porch(room: number): Pix {
  const m = new Pix(74, 19), c = ISLAND_THEMES[room - 1].wall;
  m.rect(0, 0, 74, 19, INK); m.rect(0, 1, 74, 4, 0xfff4e0); m.rect(0, 6, 74, 12, mix(c, 0x5a2a20, 0.14));
  for (let x = 0; x < 74; x += 9) m.rect(x, 6, 1, 12, 0x5a2a20, 0.35);
  m.rect(0, 6, 74, 2, 0x5a2a20, 0.25); m.rect(0, 16, 74, 2, 0x5a2a20, 0.3);
  return m;
}

function fronds(m: Pix, cx: number, cy: number, length: number) {
  [-2.9, -0.25, -2.35, -0.8, 2.85, 0.3, -1.6].forEach((a, n) => {
    for (let i = 0; i < length; i++) {
      const x = cx + int(Math.cos(a) * i), y = cy + int(Math.sin(a) * i * 0.75 + (i * i * 0.55) / length), thick = Math.max(1, 4 - idiv(i * 4, length));
      m.rect(x, y, 2, thick, n % 2 === 0 ? 0x3f9a58 : 0x55b865);
      if (i % 4 === 1) m.rect(x, y + thick, 1, 2, 0x2f7d4a);
      if (i % 3 === 0) m.rect(x, y, 1, 1, 0x9be08a);
    }
  });
}

function palm(right: boolean): Pix {
  const m = made(58, 226, (m) => {
    for (let y = 0; y < 190; y++) {
      const x = 16 + int(9 * Math.sin((y / 190) * 1.7));
      m.rect(x, 34 + y, 7 + idiv(y, 60), 1, y % 9 < 2 ? 0x8a5a34 : 0xb98050); m.rect(x, 34 + y, 2, 1, 0xd3a06a);
    }
    fronds(m, 20, 30, 27);
    m.ellipse(17, 36, 3, 3, 0x7a4a2a); m.ellipse(24, 37, 3, 3, 0x8a5a34);
  });
  if (!right) return m;
  const flipped = new Pix(58, 226);
  flipped.g.setTransform(-1, 0, 0, 1, 58, 0);
  flipped.g.drawImage(m.canvas, 0, 0);
  flipped.origin(0, 0);
  return flipped;
}

const pot = () => made(24, 40, (m) => {
  fronds(m, 12, 16, 11); m.rect(11, 16, 2, 13, 0x8a5a34);
  m.rect(6, 27, 12, 10, 0x4b8fbf); m.rect(6, 27, 12, 2, 0x8cc7e8); m.rect(6, 32, 12, 1, 0xfff4e0);
});

const fishTank = () => made(24, 39, (m) => {
  m.rect(2, 25, 20, 12, 0x8a5a34); m.rect(2, 25, 20, 2, 0xc98f56); m.rect(11, 28, 2, 9, 0x6e4228);
  m.rect(2, 10, 20, 15, 0x7fd4e8); m.rect(2, 10, 20, 2, 0xe2f8ff); m.rect(2, 22, 20, 3, 0xf2d79c);
  m.rect(6, 15, 4, 3, 0xff8a3d); m.rect(5, 15, 1, 3, 0xffb46b); m.rect(14, 18, 4, 2, 0xffd84d); m.rect(17, 13, 1, 9, 0x3f9a58); m.rect(8, 19, 1, 3, 0x3f9a58);
});

/** The blades are drawn live. */
const fan = () => made(24, 39, (m) => {
  m.ellipse(12, 12, 10, 10, 0xdfe8ee); m.ellipse(12, 12, 8, 8, 0x9fb4c4);
  m.rect(11, 22, 3, 12, 0xc4d2dc); m.soft(5, 33, 15, 4, 0x7f97aa);
});

const boards = () => made(24, 39, (m) => {
  for (const [x, c, s] of [[2, 0xe8505b, 0xfff4e0], [9, 0x3fb0c8, 0xffe08a], [16, 0xffc24d, 0xe8505b]]) {
    m.rect(x + 2, 3, 2, 1, c); m.rect(x + 1, 4, 4, 2, c); m.rect(x, 6, 6, 27, c); m.rect(x + 1, 33, 4, 3, c); m.rect(x + 3, 5, 1, 30, s);
  }
});

const shells = () => made(24, 39, (m) => {
  m.rect(2, 8, 20, 29, 0x8a5a34); m.rect(2, 8, 20, 2, 0xc98f56);
  for (const y of [12, 20, 28]) m.rect(4, y, 16, 7, 0x5f3722);
  m.soft(5, 14, 5, 5, 0xffb3a1); m.rect(7, 15, 1, 3, 0xe8745a); m.rect(13, 13, 4, 6, 0xfff4e0); m.rect(14, 12, 2, 1, 0xfff4e0);
  m.rect(5, 23, 3, 4, 0xe8505b); m.rect(9, 22, 3, 5, 0x3fb0c8); m.rect(13, 23, 5, 4, 0xffd873);
  m.soft(6, 30, 6, 5, 0x9ff0d0); m.rect(14, 30, 4, 5, 0xc98f56);
});

const hammock = () => made(52, 40, (m) => {
  m.rect(3, 6, 4, 31, 0x8a5a34); m.rect(45, 6, 4, 31, 0x8a5a34); m.rect(3, 6, 1, 31, 0xc98f56); m.rect(45, 6, 1, 31, 0xc98f56);
  for (let x = 7; x < 45; x++) {
    const d = (x - 26) / 19, y = 28 - int(14 * d * d), rope = Math.abs(d) > 0.75;
    m.rect(x, y - (rope ? 0 : 5), 1, rope ? 1 : 9, idiv(x, 4) % 2 === 0 ? 0x3fb0c8 : 0xfff4e0);
  }
  m.soft(13, 16, 9, 6, 0xffd873);
});

const parasol = (n: number) => made(56, 42, (m) => {
  const a = n === 0 ? 0xe8505b : 0x3fa0c8;
  m.rect(27, 12, 2, 28, 0xe9d9b0);
  for (let y = 0; y < 14; y++) {
    const half = int(26 * Math.sqrt(1 - ((13 - y) / 14) ** 2));
    for (let x = -half; x < half; x++) m.rect(28 + x, 3 + y, 1, 1, idiv(idiv(x * 14, Math.max(1, half)) + 14, 4) % 2 === 0 ? a : 0xfff4e0);
  }
  m.rect(27, 1, 2, 2, a);
});

const deckChairs = (n: number) => made(72, 30, (m) => {
  [5, 27, 49].forEach((x, i) => {
    const c = [0xffb347, 0x4fb8a0, 0xf27a86, 0x5b9fd9][(i + n * 2) % 4];
    m.rect(x, 2, 18, 24, 0xb98050);
    for (let k = 0; k < 8; k++) m.rect(x + 2, 3 + k * 2, 14, 2, k % 2 === 0 ? c : 0xfff4e0);
    m.rect(x + 1, 17, 16, 6, c); m.rect(x + 1, 21, 16, 2, mix(c, 0x201030, 0.25)); m.rect(x, 24, 3, 4, 0x8a5a34); m.rect(x + 15, 24, 3, 4, 0x8a5a34);
  });
});

const drinks = () => made(50, 46, (m) => {
  m.rect(4, 12, 3, 32, 0x8a5a34); m.rect(42, 12, 3, 32, 0x8a5a34);
  m.rect(3, 28, 43, 5, 0xc98f56); m.rect(5, 33, 39, 11, 0x9a6238); for (let x = 8; x < 44; x += 5) m.rect(x, 33, 1, 11, 0x6e4228);
  m.rect(10, 21, 4, 7, 0xff8a3d); m.rect(12, 17, 1, 4, 0xffffff); m.soft(18, 20, 7, 8, 0x58b368); m.rect(29, 19, 3, 9, 0x7fd4e8); m.rect(35, 22, 4, 6, 0xffd873);
  // Thatched roof
  for (let y = 0; y < 13; y++) m.rect(12 - y, 2 + y, 25 + y * 2, 1, y % 4 === 3 ? 0xb58c45 : 0xe0bb6a);
  for (let x = 1; x < 48; x += 3) m.rect(x, 14, 2, 3, 0xd1a955);
});

const coolBox = () => made(44, 36, (m) => {
  m.rect(2, 14, 26, 20, 0x3fa0c8); m.rect(2, 14, 26, 6, 0xfff4e0); m.rect(12, 12, 6, 2, 0xc4d2dc); m.rect(4, 23, 22, 2, 0x7fd0ea); m.rect(13, 20, 4, 3, 0xc4d2dc);
  // Beach ball
  m.ellipse(36, 28, 6, 6, 0xfff4e0); m.rect(34, 22, 3, 12, 0xe8505b); m.rect(30, 26, 4, 4, 0xffd873); m.rect(38, 26, 4, 4, 0x3fa0c8);
});

// ------------------------------------------------------------------ moving things

function clouds(m: Pix, sky: Sky, t: number) {
  if (sky.night > 0.3) for (let i = 0; i < 46; i++) {
    const x = (i * 137 + 11) % IW, y = (i * 53 + 3) % 62;
    if (y > 42 && x > ILEFT - 4 && x < IW - ILEFT + 4) continue; // not indoors
    m.rect(x, y, 1, 1, 0xffffff, sky.night * (0.55 + 0.45 * Math.sin(t * 1.6 + i)));
  }
  const c = mix(mix(0xffffff, sky.bottom, 0.25), 0x5a6aa8, sky.night * 0.6);
  [3, 18, 33].forEach((y, i) => {
    const x = int((t * (3 + i) + i * 260) % (IW + 80)) - 60;
    m.soft(x, y + 4, 44, 6, c); m.soft(x + 8, y, 16, 8, c); m.soft(x + 20, y + 2, 14, 6, c);
  });
}

/** Water drawing up the sand and back, with a jetty and a boat. */
function sea(m: Pix, sky: Sky, t: number) {
  for (let x = 0; x < IW; x += 2) {
    const line = shore(x) - 3 + int(3.5 * Math.sin(t * 0.9 + x * 0.012) + 1.5 * Math.sin(t * 1.7 + x * 0.05));
    m.rect(x, line - 3, 2, 3, 0xc4a068, 0.6);
    m.rect(x, line, 2, IH - line, sky.sea);
    m.rect(x, line, 2, 2, 0xffffff); m.rect(x, line + 6 + int(1.5 * Math.sin(t + x * 0.04)), 2, 1, 0xffffff, 0.4);
    if ((idiv(x, 2) * 7 + int(t * 2)) % 41 < 5) m.rect(x, 420 + idiv(x, 2) % 3, 2, 1, 0xffffff, 0.35);
  }
  for (let i = 0; i < 7; i++) { // glints beside the house
    const y = 92 + i * 17, s = int(3 * Math.sin(t + i));
    m.rect(5 + s + (i % 3) * 4, y, 9, 1, 0xffffff, 0.45); m.rect(604 + s - (i % 3) * 3, y + 6, 9, 1, 0xffffff, 0.45);
  }
  // Jetty
  for (let k = 0; k < 7; k++) { m.rect(452, 398 + k * 5, 26, 5, INK); m.rect(453, 398 + k * 5, 24, 4, k % 2 === 0 ? WOOD_LIGHT : 0xb98050); }
  // Boat, tugging at its rope
  const y = 410 + Math.round(1.6 * Math.sin(t * 1.3)), x = 490 + Math.round(1.5 * Math.sin(t * 0.5));
  m.rect(477, 409, x - 476, 1, 0xe9d9b0);
  m.soft(x, y, 46, 14, INK); m.rect(x + 2, y + 1, 42, 5, 0xfff4e0); m.rect(x + 3, y + 6, 40, 5, 0xe8505b); m.rect(x + 5, y + 2, 36, 3, 0x8a5a34);
  m.rect(x + 14, y + 1, 4, 4, WOOD_LIGHT); m.rect(x + 28, y + 1, 4, 4, WOOD_LIGHT); m.rect(x + 2, y + 12, 42, 1, 0xffffff, 0.6);
}

function fanBlades(m: Pix, t: number) {
  const cx = left(2) + 37, cy = 218;
  for (let k = 0; k < 3; k++) {
    const a = t * 9 + k * 2.094;
    for (let r = 1; r < 7; r++) m.rect(cx + Math.round(Math.cos(a) * r), cy + Math.round(Math.sin(a) * r), 2, 2, 0xf4fbff);
  }
  m.rect(cx, cy, 2, 2, 0xe8505b);
}

const CRAB = [["#.......#", "##.o.o.##", ".#######.", "..#####..", ".#.#.#.#."], ["##.....##", ".#.o.o.#.", ".#######.", "..#####..", "#.#...#.#"]];
const TURTLE = ["....gggg.....", "..ggGgGgg....", ".gGggGggGg.ss", ".ggggggggggso", "..ss....ss..."];
const GULL = [["#.....#", ".#...#.", "..###.."], ["..###..", ".#...#.", "#.....#"]];

/** A crab, a turtle: only decoration, so people walk over their path. */
function beachAnimals(m: Pix, t: number) {
  const stamp = (rows: string[], x: number, y: number, flipped: boolean, colours: Record<string, number>) =>
    rows.forEach((row, r) => [...row].forEach((ch, k) => { if (ch in colours) m.rect(x + (flipped ? row.length - 1 - k : k), y + r, 1, 1, colours[ch]); }));
  // The crab scuttles, stops, and scuttles on: back and forth along the water.
  const lap = t % 60, way = lap < 30 ? lap : 60 - lap, moving = way % 3 < 1.2;
  const cx = 90 + int((Math.floor(way / 3) * 3 + Math.min(1.2, way % 3) * 2.5) * 11);
  m.rect(cx, 345, 9, 1, 0x8a5a3a, 0.3);
  stamp(CRAB[moving ? int(t * 10) % 2 : 0], cx, 340, false, { "#": 0xe8503f, o: 0x2a1a24 });
  // The turtle takes its time.
  const slow = t % 240, tx = 440 + int((slow < 120 ? slow : 240 - slow) * 0.6);
  m.rect(tx, 333, 13, 1, 0x8a5a3a, 0.3);
  stamp(TURTLE, tx, 328, slow >= 120, { g: 0x4f9d55, G: 0x8fd07a, s: 0xb9c97a, o: 0x2a1a24 });
}

function gulls(m: Pix, sky: Sky, t: number) {
  if (sky.night >= 0.7) return;
  for (let i = 0; i < 3; i++) {
    const x = int((t * 26 + i * 46) % 1500) - 20, y = 9 + i * 7 + int(4 * Math.sin(t * 0.8 + i));
    GULL[int(t * 4 + i) % 2].forEach((row, r) => [...row].forEach((ch, k) => { if (ch === "#") m.rect(x + k * 2, y + r * 2, 2, 2, r === 1 ? 0xffffff : 0xf4fbff); }));
  }
}

// ------------------------------------------------------------------ putting it together

let props: Prop[] | undefined;
let still: { key: string; ground: Pix; roof: Pix } | undefined;
export const islandProps = () => (props ??= buildProps());

/** Everything behind the furniture and people. Leaves `m` on the floor plan's own coordinates. */
export function islandBack(m: Pix, sky: Sky, t: number) {
  const key = JSON.stringify(sky);
  // The still parts are repainted only when the light changes.
  if (still?.key !== key) still = { key, ground: paintGround(sky), roof: paintRoof(sky) };
  m.origin(0, 0);
  m.g.drawImage(still.ground.canvas, 0, 0);
  clouds(m, sky, t);
  m.g.drawImage(still.roof.canvas, 0, 0);
  sea(m, sky, t);
  m.origin(ILEFT, ITOP);
  beachAnimals(m, t);
}

/** What goes over the furniture and people. */
export function islandFront(m: Pix, sky: Sky, t: number) {
  fanBlades(m, t);
  m.origin(0, 0);
  gulls(m, sky, t);
  m.origin(ILEFT, ITOP);
}

/** The light outside, over the finished picture: evening and night fall on everything but the rooms. */
export function islandLight(g: CanvasRenderingContext2D, W: number, H: number, scale: number, sky: Sky, light: number[], room: (n: number) => [number, number, number, number]) {
  const rgba = (c: number, a: number) => `rgba(${c >> 16}, ${(c >> 8) & 255}, ${c & 255}, ${a})`;
  g.beginPath();
  g.rect(0, 0, W, H);
  for (let n = 1; n <= 3; n++) g.rect(...room(n));
  g.fillStyle = rgba(sky.tint, sky.tintAmount);
  g.fill("evenodd");
  if (sky.night <= 0) return;
  for (let n = 1; n <= 3; n++) if (light[n] > 0) {
    g.fillStyle = `rgba(255, 149, 0, ${0.13 * sky.night * light[n]})`;
    g.fillRect(...room(n));
    // Lamplight spilling out of the door
    const x = (center(n) + ILEFT) * scale, y = (FLOOR_END + ITOP) * scale, glow = g.createRadialGradient(x, y, 0, x, y, 45 * scale);
    glow.addColorStop(0, `rgba(255, 191, 89, ${0.5 * sky.night * light[n]})`);
    glow.addColorStop(1, "rgba(255, 191, 89, 0)");
    g.fillStyle = glow;
    g.fillRect(x - 46 * scale, y, 92 * scale, 46 * scale);
  }
  // The attic lamp
  g.fillStyle = `rgba(255, 204, 102, ${0.6 * sky.night})`;
  g.beginPath(); g.arc(312 * scale, 28 * scale, 7 * scale, 0, Math.PI * 2); g.fill();
}
