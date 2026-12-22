// Pretend teammates for looking at the virtual office in a browser (office.html?demo).

import type { OfficeStore } from "./office";
import { ACT_SPOTS } from "./officeRelax";
import { type Person, SHIRTS } from "./officePlan";

export function startDemo(office: OfficeStore, inCall: (room?: number) => void) {
  const fake = (n: number, name: string, room: number, more: Partial<Person> = {}): Person => ({ id: `${n}${n}${n}${n}0000-1111-4111-8111-00000000000${n}`, name, room, shirt: SHIRTS[n - 1], ...more });
  const [me, akshat, shazz, aakriti, yamla, ajeeb] = office.roster = [
    fake(1, "Me", 1), fake(2, "Akshat", 1, { talking: true }), fake(3, "Shazz", 1, { hand: true }), fake(4, "Aakriti", 2, { muted: true, drink: "water" }), fake(5, "Yamla", 2, { sharing: true }),
    fake(6, "Ajeeb", 0, { target: ACT_SPOTS.fire[1], act: "fire", item: "toast", itemN: 1 }),
  ];
  office.me = me.id;
  inCall(1);
  office.go = (room) => setTimeout(() => { me.room = room; inCall(room || undefined); if (!room) me.muted = me.hand = me.sharing = false; }, 120);
  // The call's buttons, without a call.
  document.getElementById("call")!.addEventListener("click", (e) => {
    const act = (e.target as HTMLElement).closest<HTMLElement>("[data-act]")?.dataset.act;
    if (act === "mute") me.muted = !me.muted;
    if (act === "hand") me.hand = !me.hand;
    if (act === "share") me.sharing = !me.sharing;
  });
  setInterval(() => { akshat.room = (akshat.room + 1) % 4; }, 9000);
  setInterval(() => { shazz.react = ["wave", "heart", "dance", "five"][Math.trunc(Math.random() * 4)]; shazz.reactN = (shazz.reactN ?? 0) + 1; }, 7000);
  setInterval(() => { ajeeb.item = ajeeb.item === "toast" ? "eat1" : "toast"; ajeeb.itemN = (ajeeb.itemN ?? 0) + 1; }, 6500);
  setInterval(() => { aakriti.talking = !aakriti.talking; yamla.hand = !yamla.hand; }, 5000);
  // For poking at it from the console.
  Object.assign(window, { office });
}
