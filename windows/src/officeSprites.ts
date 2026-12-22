// The little people of the virtual office, drawn in code: original characters whose looks
// come from each person's id, so they're the same on every screen.

import { type Facing, hashID, idiv } from "./officePlan";
import { mix, Pix } from "./pix";

const HAIRS = [0x3b2a26, 0x6b3f26, 0xa8602f, 0xd9a441, 0x2a2d45, 0x8a3b4c], SKINS = [0xf6d0b1, 0xe8b48c, 0xc98d63, 0x9c6644, 0x74492f];
/** How someone looks, worked out from their id. */
export function lookOf(id: string, shirt: number) {
  const h = hashID(id);
  return { hair: h % 6, hairColour: HAIRS[idiv(h, 7) % 6], skin: SKINS[idiv(h, 53) % 5], shirt };
}
/** `armUp`: one arm in the air; 2 is the other end of a wave. */
export interface Pose { facing: Facing; step: number; blink: boolean; mouthOpen: boolean; sitting: boolean; armUp: number }
export const STANDING: Pose = { facing: "down", step: 0, blink: false, mouthOpen: false, sitting: false, armUp: 0 };
const people = new Map<string, Pix>();
/** A person, 22 × 31 pixels. Feet at the bottom, middle at x = 11. */
export function personSprite(id: string, shirt: number, p: Pose): Pix {
  const key = [id, shirt, p.facing, p.step, p.blink, p.mouthOpen, p.sitting, p.armUp].join();
  let hit = people.get(key);
  if (!hit) people.set(key, (hit = drawPerson(lookOf(id, shirt), p)));
  return hit;
}
function drawPerson(l: ReturnType<typeof lookOf>, p: Pose): Pix {
  const g = new Pix(22, 31);
  const side = p.facing === "left" || p.facing === "right", back = p.facing === "up";
  const dark = 0x1d1a2f;
  const shirtDark = mix(l.shirt, 0x201a40, 0.32), shirtLight = mix(l.shirt, 0xffffff, 0.25);
  const hair = l.hairColour, hairLight = mix(hair, 0xffffff, 0.22), hairDark = mix(hair, 0x140f24, 0.35);
  const skinDark = mix(l.skin, 0x7a3040, 0.25);
  const trousers = 0x3c4468, shoes = 0x26283d;

  // Long hair falls behind the body.
  if (l.hair === 4 && !back) { g.soft(4, 10, 14, 11, hairDark); }

  // Legs
  if (p.sitting) {
    g.rect(6, 25, 4, 3, trousers); g.rect(12, 25, 4, 3, trousers);
    g.rect(6, 28, 4, 2, shoes); g.rect(12, 28, 4, 2, shoes);
  } else if (side) {
    const spread = p.step === 1 ? 3 : p.step === 2 ? -1 : 1;
    g.rect(9 - spread, 24, 4, 4, mix(trousers, 0, 0.25)); g.rect(9 - spread, 28, 5, 2, shoes);
    g.rect(9 + spread, 24, 4, 4, trousers); g.rect(9 + spread, 28, 5, 2, shoes);
  } else {
    const l1 = p.step === 1 ? 2 : 0, l2 = p.step === 2 ? 2 : 0;
    g.rect(7, 24, 3, 4 - l1, trousers); g.rect(7, 28 - l1, 3, 2, shoes);
    g.rect(12, 24, 3, 4 - l2, trousers); g.rect(12, 28 - l2, 3, 2, shoes);
  }

  // Body and arms
  g.soft(6, 16, 10, 9, l.shirt);
  g.rect(6, 22, 10, 2, shirtDark);
  g.rect(7, 16, 8, 1, shirtLight);
  if (side) {
    const swing = p.step === 1 ? -2 : p.step === 2 ? 2 : 0;
    if (!p.armUp) { g.rect(9 + swing, 18, 4, 5, shirtDark); g.rect(9 + swing, 23, 4, 2, l.skin); }
  } else {
    const a1 = p.step === 1 ? 1 : 0, a2 = p.step === 2 ? 1 : 0;
    g.rect(4, 17, 2, 5 - a1, shirtDark); g.rect(4, 22 - a1, 2, 2, l.skin);
    if (!p.armUp) { g.rect(16, 17, 2, 5 - a2, shirtDark); g.rect(16, 22 - a2, 2, 2, l.skin); }
    if (!back) { g.rect(9, 16, 4, 1, skinDark); g.rect(10, 17, 2, 1, skinDark); }
  }

  // Head (drawn facing right when sideways, then mirrored for left)
  g.soft(4, 5, 14, 12, l.skin);
  g.rect(5, 16, 12, 1, skinDark);
  if (side) {
    g.rect(4, 4, 7, 8, hair);
    g.rect(14, 10, 2, p.blink ? 1 : 3, dark);
    if (!p.blink) { g.rect(14, 10, 1, 1, 0xffffff); }
    g.rect(11, 13, 2, 1, 0xf08c8c, 0.6);
    g.rect(15, 14, 2, p.mouthOpen ? 2 : 1, 0x8a3b3b);
  } else if (!back) {
    for (const x of [7, 13]) {
      g.rect(x, p.blink ? 12 : 10, 2, p.blink ? 1 : 3, dark);
      if (!p.blink) { g.rect(x, 10, 1, 1, 0xffffff); }
    }
    g.rect(5, 13, 2, 1, 0xf08c8c, 0.6); g.rect(15, 13, 2, 1, 0xf08c8c, 0.6);
    g.rect(10, 14, 2, p.mouthOpen ? 2 : 1, 0x8a3b3b);
  }

  // Hair
  const cap = l.hair === 5;
  const top = cap ? l.shirt : hair, topLight = cap ? shirtLight : hairLight;
  g.soft(4, 3, 14, 5, top);
  g.rect(6, 2, 10, 1, top);
  g.rect(7, 3, 6, 1, topLight);
  if (back) {
    g.soft(4, 4, 14, l.hair === 1 || l.hair === 4 ? 13 : 10, cap ? shirtDark : hair);
    g.rect(6, 5, 8, 1, topLight);
    if (cap) { g.rect(5, 12, 12, 3, hair); }
  } else if (!cap) {
    // A fringe
    g.rect(4, 7, 3, 3, hair);
    if (!side) { g.rect(15, 7, 3, 3, hair); g.rect(8, 8, 3, 1, hair); }
  }
  switch (l.hair) {
  case 1: // bob
    g.rect(3, 6, 2, 10, hair);
    if (!side) { g.rect(17, 6, 2, 10, hair); }
   break;
  case 2: // spikes
    for (const x of [5, 9, 13]) { g.rect(x, 1, 3, 2, hair); g.rect(x + 1, 0 + 1, 1, 1, hairLight); }
   break;
  case 3: // two buns
    for (const x of side ? [3] : [2, 15]) { g.soft(x, 1, 5, 5, hair); g.rect(x + 1, 2, 2, 1, hairLight); }
   break;
  case 4: // long
    g.rect(3, 6, 2, 13, hair);
    if (!side) { g.rect(17, 6, 2, 13, hair); }
    if (back) { g.soft(4, 6, 14, 15, hair); g.rect(8, 8, 1, 11, hairDark); g.rect(13, 8, 1, 11, hairDark); }
   break;
  case 5: // beanie
    g.rect(4, 7, 14, 2, shirtDark); g.soft(9, 1, 4, 2, shirtLight);
   break;
  }

  if (p.armUp > 0) {
    g.rect(16, 14, 3, 5, shirtDark); g.rect(17, 9, 2, 5, shirtDark); g.rect(p.armUp === 2 ? 18 : 17, 6, 3, 3, l.skin);
  }

  g.outlined(dark);
  if (p.facing !== "left") return g;
  const mirrored = new Pix(22, 31);
  mirrored.g.setTransform(-1, 0, 0, 1, 22, 0);
  mirrored.g.drawImage(g.canvas, 0, 0);
  return mirrored;
}

