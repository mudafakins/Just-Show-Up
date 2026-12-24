// Pretend teammates for looking at the virtual office in a browser (office.html?demo).

import type { OfficeStore } from "./office";
import { type CallMessage, pretendCall } from "./officeCall";
import { ACT_SPOTS } from "./officeRelax";
import { type Person, SHIRTS } from "./officePlan";
import { pongPeersChanged } from "./officeTable";

export function startDemo(office: OfficeStore, inCall: (room?: number) => void, heard: (m: CallMessage, from: string) => void) {
  const fake = (n: number, name: string, room: number, more: Partial<Person> = {}): Person => ({ id: `${n}${n}${n}${n}0000-1111-4111-8111-00000000000${n}`, name, room, shirt: SHIRTS[(n - 1) % SHIRTS.length], ...more });
  const [me, akshat, shazz, aakriti, yamla, ajeeb] = office.roster = [
    fake(1, "Me", 1), fake(2, "Akshat", 1, { talking: true }), fake(3, "Shazz", 1, { hand: true }), fake(4, "Aakriti", 2, { muted: true, drink: "water" }), fake(5, "Yamla", 2, { sharing: true }),
    fake(6, "Ajeeb", 3, { target: ACT_SPOTS.fire[1], act: "fire", item: "toast", itemN: 1, wear: "scarf" }), fake(7, "Riya", 0, { act: "fish" }),
  ];
  office.me = me.id;
  // Whoever is in my room is on the pretend call with me.
  const call = () => {
    const names = Object.fromEntries(office.roster.map((p) => [p.id, p.name])), colors = Object.fromEntries(office.roster.map((p, i) => [p.id, ["#ff375f", "#30d158", "#0a84ff", "#ffd60a", "#bf5af2", "#ff9f0a", "#64d2ff"][i]]));
    pretendCall({ me: me.id, inRoom: me.room > 0, peers: office.roster.filter((p) => p !== me && p.room === me.room && me.room > 0).map((p) => p.id), names, colors }, pongPeersChanged);
  };
  inCall(1); call(); setInterval(call, 500);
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
  Object.assign(window, { office, heard });
}
