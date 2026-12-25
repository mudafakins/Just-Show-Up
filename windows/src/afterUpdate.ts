// Where I was when I clicked Update, so the new version can put me back there.

export interface AfterUpdate { room?: number; muted: boolean }

const KEY = "afterUpdate";

export function saveAfterUpdate(note: AfterUpdate, now = Date.now()) {
  localStorage.setItem(KEY, JSON.stringify({ ...note, at: now }));
}

/** Read once. Nothing if the update was a while ago: opening the app later must not put me in
 *  a call. (Longer than on the Mac: the installer runs in between.) */
export function takeAfterUpdate(now = Date.now()): AfterUpdate | undefined {
  const text = localStorage.getItem(KEY);
  localStorage.removeItem(KEY);
  try {
    const note = JSON.parse(text ?? "null") as (AfterUpdate & { at: number }) | null;
    if (!note || !(now >= note.at && now - note.at < 180_000)) return undefined;
    return { room: typeof note.room === "number" ? note.room : undefined, muted: !!note.muted };
  } catch {
    return undefined;
  }
}
