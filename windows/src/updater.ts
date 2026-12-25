// In-app updates from the project's GitHub Releases (Tauri's updater plugin).
// A release made with scripts/release.sh carries a signed installer and latest.json;
// the app only installs updates signed with the key in tauri.conf.json.
import { getVersion } from "@tauri-apps/api/app";
import { relaunch } from "@tauri-apps/plugin-process";
import { check, type Update } from "@tauri-apps/plugin-updater";

export const update = {
  current: "",
  available: undefined as Update | undefined,
  /** Called after a check or install step; a message goes in the panel's notice line. */
  onChange: (_message?: string) => {},
  /** Called just before restarting for an update I asked for: notes where I am, to go back
   *  there, and leaves the call properly. */
  beforeRestart: async () => {},
  /** The installer didn't start after all: go back to where I was. */
  onFailed: () => {},
};

let busy = false;
/** Busy because I clicked the button, not checking by itself. */
let working = false;

const AUTO_KEY = "autoUpdate";
/** Install new versions without asking (on by default), when nothing is going on. */
export const autoUpdate = {
  get: () => localStorage.getItem(AUTO_KEY) !== "0",
  set: (on: boolean) => localStorage.setItem(AUTO_KEY, on ? "1" : "0"),
};

/** Installs a waiting update when updating automatically and `isIdle` says nothing is going on. */
export async function installIfIdle(isIdle: () => boolean) {
  if (autoUpdate.get() && update.available && !busy && isIdle()) await installUpdate(false, isIdle);
}
export const updateBusy = () => busy;
export const updateWorking = () => working;

void getVersion().then((v) => {
  update.current = v;
  update.onChange();
});

export async function checkForUpdate(userInitiated: boolean) {
  if (busy) return;
  busy = true;
  try {
    const found = await check();
    update.available = found ?? undefined;
    if (userInitiated) {
      update.onChange(
        found ? `Version ${found.version} is ready. Click the update button at the top.` : `You're on the latest version (${update.current}).`,
      );
    } else {
      update.onChange();
    }
  } catch {
    // No release yet, or offline.
    if (userInitiated) update.onChange("Couldn't check for updates. Check your internet connection.");
  } finally {
    busy = false;
  }
}

/** `asked`: I clicked the button, so it may interrupt a call. */
async function installUpdate(asked: boolean, isIdle: () => boolean) {
  const found = update.available;
  if (!found || busy) return;
  busy = true;
  update.onChange(`Downloading version ${found.version}…`);
  let left = false;
  try {
    await found.download();
    // By itself it never interrupts: I may have joined a room meanwhile.
    if (!asked && !isIdle()) {
      busy = false;
      return update.onChange("");
    }
    if (asked) {
      left = true;
      await update.beforeRestart();
    }
    // On Windows the installer closes the app, installs, and opens it again.
    await found.install();
    await relaunch();
  } catch (e) {
    busy = false;
    if (left) update.onFailed();
    update.onChange(`Update failed: ${e instanceof Error ? e.message : String(e)}`);
  }
}

/** The update button: looks for the newest version and installs it straight away, in a call
 *  too (see `beforeRestart`), or says I'm up to date. */
export async function updateNow() {
  if (working) return;
  working = true;
  update.onChange();
  try {
    // It may just be checking, or fetching the update, by itself.
    while (busy) await new Promise((r) => setTimeout(r, 200));
    await checkForUpdate(!update.available);
    if (update.available) await installUpdate(true, () => true);
  } finally {
    working = false;
    update.onChange();
  }
}
