// The soundboard's card, shown by the panel and inside the virtual office. Favourites are
// shared by both windows. The panel plays the sounds, since it owns the call.

import { clipEmoji, CLIPS } from "./ringtone";

const esc = (s: string) => s.replace(/[&<>"]/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[ch]!);

// Favourite sounds, in the order they were hearted.
const FAVOURITES_KEY = "soundboardFavourites";
function favourites(): string[] {
  try {
    const list = JSON.parse(localStorage.getItem(FAVOURITES_KEY) ?? "[]") as string[];
    return list.filter((id) => CLIPS.some((c) => c.id === id));
  } catch {
    return [];
  }
}
export function toggleFavourite(id: string) {
  const list = favourites(), at = list.indexOf(id);
  if (at >= 0) list.splice(at, 1);
  else list.push(id);
  localStorage.setItem(FAVOURITES_KEY, JSON.stringify(list));
}

/** Favourites first (in the order they were hearted), then everything else. */
function grid() {
  const starred = favourites();
  const tile = (id: string, favourite: boolean) => {
    const c = CLIPS.find((x) => x.id === id)!;
    return `<button data-action="sb" data-id="${esc(c.id)}" title="${esc(c.title)}"><span>${clipEmoji(c.title)}</span>${esc(c.title)}<i class="fav${
      favourite ? " on" : ""
    }" data-action="sb-fav" data-id="${esc(c.id)}" title="${favourite ? "Remove from favourites" : "Add to favourites"}">${favourite ? "♥" : "♡"}</i></button>`;
  };
  const rest = CLIPS.filter((c) => !starred.includes(c.id)).map((c) => tile(c.id, false)).join("");
  if (!starred.length) return rest;
  return `<div class="sb-section">Favourites</div>${starred.map((id) => tile(id, true)).join("")}<div class="sb-section">All sounds</div>${rest}`;
}
export function redrawSoundboard(el: HTMLElement) {
  const top = el.scrollTop;
  el.innerHTML = grid();
  el.scrollTop = top;
}

/** `room` is the room I'm in, if any. */
export function soundboardCard(room?: number) {
  const who = room ? `Everyone in Room ${room} hears it.` : "Only you hear it. Join a room to play it for others.";
  return `<div class="sb-head"><b>Soundboard</b><button data-action="sb-stop" title="${room ? "Stop the sound for everyone in the room" : "Stop the sound"}">■ Stop</button></div>
     <div class="label">${who}</div>
     <div class="sb-grid">${grid()}</div>`;
}
