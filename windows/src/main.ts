// Just Show Up! for Windows: the panel, the team, the rooms and the calls.
// It speaks the same protocol as the Mac app (TeamStore.swift / CallEngine.swift):
// the same Supabase tables and functions, the same presence and call messages,
// the same LiveKit rooms and the same drawing messages, so Mac and Windows teammates
// share one team.
import { createClient, type RealtimeChannel, type SupabaseClient } from "@supabase/supabase-js";
import { invoke } from "@tauri-apps/api/core";
import { emitTo, listen } from "@tauri-apps/api/event";
import {
  LocalTrackPublication,
  RemoteParticipant,
  RemoteTrack,
  Room,
  RoomEvent,
  Track,
  type Participant,
} from "livekit-client";
import { InkBoard, InkView, keepInk, norm, type InkMessage } from "./ink";
import { CLIPS, TONE_CHOICES, playClip, previewRingtone, stopClip, ringtone, startRingtone, stopPreview, stopRingtone, type Ringtone } from "./ringtone";
import { type Person, SHIRTS } from "./officePlan";
import { type OfficeSignal, pointIn, readSignal, refNow, Shared } from "./officeShared";
import { redrawSoundboard, soundboardCard, toggleFavourite } from "./soundboard";
import { playSound, sounds } from "./sounds";
import { getVersion } from "@tauri-apps/api/app";
import { saveAfterUpdate, takeAfterUpdate } from "./afterUpdate";
import { placeBanner } from "./officeBanner";
import { autoUpdate, checkForUpdate, installIfIdle, update, updateBusy, updateNow, updateWorking } from "./updater";

// ---------------------------------------------------------------- model

const ROOMS = [1, 2, 3];
const roomName = (n: number) => `Room ${n}`;
const PALETTE = ["#ff2d55", "#ff9500", "#34c759", "#30b0c7", "#007aff", "#af52de", "#ffcc00", "#ff3b30"];

interface Teammate {
  id: string;
  name: string;
  colorIndex: number;
  /** Where their photo is in the "avatars" storage bucket, if they set one. */
  avatarPath?: string;
}

interface ProfileRow {
  id: string;
  name: string;
  color_index: number;
  team_id: string | null;
  avatar_path?: string | null;
}

interface CallState {
  room: string;
  number: number;
  connecting: boolean;
  connected: Set<string>;
}

/** Same JSON as the Mac app's CallSignal. */
interface CallSignal {
  kind: "ring" | "cancel" | "decline" | "busy" | "ringing";
  from: string;
  to: string;
  room: string;
  name: string;
  roomNumber?: number | null;
  /** One id per call, so the caller's repeats don't ring twice (absent from older builds). */
  callID?: string | null;
}

type Phase = "config" | "loading" | "welcome" | "team";

const S = {
  phase: "loading" as Phase,
  me: undefined as Teammate | undefined,
  teammates: [] as Teammate[],
  teamID: undefined as string | undefined,
  teamCode: undefined as string | undefined,
  error: undefined as string | undefined,
  notice: undefined as string | undefined,
  editingName: false,
  doNotDisturb: localStorage.getItem("dnd") === "1",
  muted: false,
  call: undefined as CallState | undefined,
  online: new Set<string>(),
  roomMembers: new Map<string, number>(),
  ringing: new Map<string, number>(),
  incoming: undefined as { from: string; fromName: string; roomNumber: number; callID?: string } | undefined,
  sharing: false,
  drawing: false,
  sharingUsers: new Map<string, RemoteTrack>(),
  viewing: undefined as string | undefined,
  speaking: new Set<string>(),
  /** Raised hands in my room (mine included): when each went up, in seconds since 1970. */
  hands: new Map<string, number>(),
  search: "",
};

const env = import.meta.env;
const sb: SupabaseClient | undefined =
  env.VITE_SUPABASE_URL && env.VITE_SUPABASE_KEY
    ? createClient(env.VITE_SUPABASE_URL, env.VITE_SUPABASE_KEY, {
        auth: { persistSession: true, autoRefreshToken: true },
      })
    : undefined;

let channel: RealtimeChannel | undefined;
let room: Room | undefined;
let shareInfoTimer: number | undefined;
let shareAspect = 0;
let overlayOpen = false;
const boards = new Map<string, InkBoard>();

const colorOf = (id: string) => {
  const person = norm(id) === S.me?.id ? S.me : S.teammates.find((t) => t.id === norm(id));
  return PALETTE[(person?.colorIndex ?? 0) % PALETTE.length];
};
const nameOf = (id: string) => {
  if (norm(id) === S.me?.id) return S.me?.name ?? "Me";
  return S.teammates.find((t) => t.id === norm(id))?.name ?? "Teammate";
};
const firstName = (name: string) => name.split(" ")[0] || name;
// Online means on the team channel, or (whatever the channel says) right here in my
// room: someone talking to me is plainly online.
const isOnline = (t: Teammate) => S.online.has(t.id) || !!S.call?.connected.has(t.id);
const teamRoomID = (n: number) => `${S.teamID}:room${n}`;

function roomOf(t: Teammate): number | undefined {
  if (S.call && !S.call.connecting && S.call.connected.has(t.id)) return S.call.number;
  return S.roomMembers.get(t.id);
}
const isInMyRoom = (t: Teammate) => !!S.call && roomOf(t) === S.call.number;
const teammatesIn = (n: number) => S.teammates.filter((t) => roomOf(t) === n);

function errorText(error: unknown): string {
  if (error && typeof error === "object" && "message" in error) return String((error as Error).message);
  return String(error);
}

// ---------------------------------------------------------------- team

async function start() {
  if (!sb) {
    S.phase = "config";
    render();
    return;
  }
  const { data } = await sb.auth.getSession();
  if (data.session) await enterTeamIfMember();
  else S.phase = "welcome";
  render();
  if (S.phase === "welcome") void invoke("show_panel");
}

async function enterTeamIfMember() {
  await reloadTeam();
  if (S.phase === "team") {
    await joinPresence();
    returnAfterUpdate();
  }
}

// ---------------------------------------------------------------- updating in a call

/** Set when this start follows an update I asked for. */
let afterUpdate = takeAfterUpdate();
const justUpdated = !!afterUpdate;

/** Notes the room I'm in and leaves the call, just before restarting for an update. */
async function prepareForUpdate() {
  saveAfterUpdate({ room: S.call?.number, muted: !!S.call && S.muted });
  if (!S.call) return;
  joinAttempt++;
  S.call = undefined;
  clearHands();
  cancelAllCalls();
  render();
  // Not worth holding the update up for.
  await Promise.race([disconnectRoom(), new Promise((r) => setTimeout(r, 2_000))]);
}

/** Back into the room I was in when I clicked Update, still muted if I was. */
function returnAfterUpdate() {
  const back = afterUpdate;
  afterUpdate = undefined;
  if (!back?.room || S.call) return;
  S.muted = back.muted;
  const said = S.notice;
  joinRoom(back.room);
  S.notice = said;
  render();
}

/** Loads my profile, teammates and the team code (row-level security limits rows to my team). */
async function reloadTeam() {
  if (!sb) return;
  const { data: auth } = await sb.auth.getSession();
  const userID = auth.session?.user.id;
  if (!userID) {
    S.phase = "welcome";
    return render();
  }
  const profiles = await sb.from("profiles").select("*");
  if (profiles.error) {
    S.error = profiles.error.message;
    if (S.phase === "loading") S.phase = "welcome";
    return render();
  }
  const rows = profiles.data as ProfileRow[];
  const mine = rows.find((p) => p.id === userID);
  if (!mine?.team_id) {
    if (S.phase === "team") await resetToWelcome();
    else S.phase = "welcome";
    return render();
  }
  const teams = await sb.from("teams").select("code");
  S.teamID = mine.team_id;
  S.teamCode = (teams.data?.[0] as { code?: string } | undefined)?.code;
  S.me = { id: mine.id, name: mine.name || "Me", colorIndex: mine.color_index, avatarPath: mine.avatar_path ?? undefined };
  S.teammates = rows
    .filter((p) => p.id !== userID)
    .map((p) => ({
      id: p.id,
      name: p.name || "Teammate",
      colorIndex: p.color_index,
      avatarPath: p.avatar_path ?? undefined,
    }));
  S.phase = "team";
  sendPeopleToOverlay();
  render();
}

async function onboard(action: (client: SupabaseClient) => PromiseLike<{ error: unknown }>) {
  if (!sb) return;
  S.error = undefined;
  render();
  const { data } = await sb.auth.getSession();
  if (!data.session) {
    // Each computer gets a silent anonymous account; there is nothing to sign in to.
    const signIn = await sb.auth.signInAnonymously();
    if (signIn.error) {
      S.error = signIn.error.message;
      return render();
    }
  }
  const result = await action(sb);
  if (result.error) {
    S.error = errorText(result.error);
    return render();
  }
  await enterTeamIfMember();
}

/** Runs a team action, then reloads the team. Returns false if the server refused. */
async function run(action: (client: SupabaseClient) => PromiseLike<{ error: unknown }>) {
  if (!sb) return false;
  S.error = undefined;
  const result = await action(sb);
  if (result.error) {
    S.error = errorText(result.error);
    render();
    return false;
  }
  await reloadTeam();
  return true;
}

async function resetToWelcome() {
  leaveRoom();
  stopIncomingRing();
  await leavePresence();
  S.me = undefined;
  S.teammates = [];
  S.teamID = undefined;
  S.teamCode = undefined;
  S.phase = "welcome";
}

// ---------------------------------------------------------------- presence and signals

async function joinPresence() {
  if (!sb || !S.teamID || !S.me || channel) return;
  const me = S.me.id;
  officeForTeam(S.teamID);
  const ch = sb.channel(`team:${S.teamID.toLowerCase()}`, { config: { presence: { key: me } } });
  channel = ch;

  ch.on("presence", { event: "sync" }, () => {
    const state = ch.presenceState<{ user_id: string; room?: number | null }>();
    const online = new Set<string>();
    const rooms = new Map<string, number>();
    for (const entries of Object.values(state)) {
      for (const entry of entries) {
        const id = norm(entry.user_id);
        online.add(id);
        if (entry.room && ROOMS.includes(entry.room)) rooms.set(id, entry.room);
      }
    }
    rooms.delete(me);
    const unknown = [...online].some((id) => id !== me && !S.teammates.some((t) => t.id === id));
    S.online = online;
    for (const id of [...officeInfo.keys()]) if (!online.has(id)) officeInfo.delete(id);
    S.roomMembers = rooms;
    // Someone I'm calling arrived in the room I called them to.
    for (const [id, n] of S.ringing) if (rooms.get(id) === n) S.ringing.delete(id);
    // Only once they've been gone a few seconds: calling me moves them into a room,
    // which briefly swaps their connection and must not silence my ring.
    const ring = S.incoming;
    if (ring && !online.has(ring.from) && callerGoneTimer === undefined) {
      callerGoneTimer = window.setTimeout(() => {
        callerGoneTimer = undefined;
        if (S.incoming === ring && !S.online.has(ring.from)) {
          stopIncomingRing();
          render();
        }
      }, 5_000);
    }
    if (unknown) void reloadTeam(); // a new teammate just joined
    render();
  });

  ch.on("broadcast", { event: "call" }, ({ payload }) => void receive(payload as CallSignal));

  ch.on("broadcast", { event: "office" }, ({ payload }) => receiveOffice(payload));

  ch.subscribe((status) => {
    if (status === "SUBSCRIBED") void updatePresence();
    if (status === "CHANNEL_ERROR") {
      S.error = "Couldn't connect for live presence.";
      render();
    }
  });
}

async function leavePresence() {
  if (channel && sb) {
    await channel.untrack();
    await sb.removeChannel(channel);
  }
  channel = undefined;
  officeInfo.clear();
  officeWatchedUntil = 0;
  S.online = new Set();
  S.roomMembers = new Map();
}

/** Tells the team which room I'm in, so they see it without being in it. */
async function updatePresence() {
  if (!channel || !S.me) return;
  const roomNumber = S.call && !S.call.connecting ? S.call.number : null;
  await channel.track({ user_id: S.me.id, room: roomNumber });
}

async function send(kind: CallSignal["kind"], to: string, roomNumber: number | null, callID?: string | null) {
  if (!channel || !S.me) return;
  const signal: CallSignal = { kind, from: S.me.id, to, room: "", name: S.me.name, roomNumber, callID: callID ?? null };
  await channel.send({ type: "broadcast", event: "call", payload: signal });
}

/** The call id of each call I'm making, by teammate. */
const outgoingCalls = new Map<string, string>();
/** My calls whose ring reached the other side. */
const acknowledgedCalls = new Set<string>();
/** Calls to me that are over: a late repeat of their ring must not ring again. */
const endedCalls = new Set<string>();
/** Waits to see whether the person calling me is really gone, not just reconnecting. */
let callerGoneTimer: number | undefined;

const RING_REPEAT_MS = 3_000;
const UNREACHED_MS = 8_000;
const UNANSWERED_MS = 30_000;

async function receive(signal: CallSignal) {
  if (!S.me || norm(signal.to) !== S.me.id) return;
  const from = norm(signal.from);
  const name = S.teammates.find((t) => t.id === from)?.name ?? signal.name;
  const callID = signal.callID ?? undefined;

  switch (signal.kind) {
    case "ring": {
      const n = signal.roomNumber;
      if (!n || !ROOMS.includes(n)) return;
      if (S.call?.number === n) return; // already in the room they're calling me to
      if (callID && endedCalls.has(callID)) return; // a late repeat of a call that's over
      if (S.doNotDisturb) return void send("busy", from, n, callID);
      // A repeat of the call that's ringing now: just say it's ringing.
      const now = S.incoming;
      if (now && now.from === from && now.roomNumber === n && now.callID === callID) {
        return void send("ringing", from, n, callID);
      }
      if (now?.callID) endedCalls.add(now.callID);
      clearCallerGone();
      const ring = { from, fromName: name, roomNumber: n, callID };
      S.incoming = ring;
      startRingtone();
      void invoke("alert_ring");
      render();
      void send("ringing", from, n, callID);
      // Stop by itself if the caller's cancel never arrives.
      setTimeout(() => {
        if (S.incoming !== ring) return;
        stopIncomingRing();
        S.notice = `Missed call from ${name}.`;
        render();
      }, 40_000);
      break;
    }
    case "cancel": {
      if (callID) endedCalls.add(callID);
      const ring = S.incoming;
      if (!ring || ring.from !== from) return;
      if (callID && ring.callID && ring.callID !== callID) return;
      stopIncomingRing();
      S.notice = `Missed call from ${name}.`;
      render();
      break;
    }
    case "ringing":
      if (callID && outgoingCalls.get(from) === callID) acknowledgedCalls.add(callID);
      break;
    case "decline":
    case "busy":
      if (!S.ringing.has(from)) return;
      if (callID && outgoingCalls.has(from) && outgoingCalls.get(from) !== callID) return;
      S.ringing.delete(from);
      outgoingCalls.delete(from);
      S.notice = signal.kind === "busy" ? `${name} is on Do Not Disturb.` : `${name} declined.`;
      render();
      break;
  }
}

// ---------------------------------------------------------------- calling

/**
 * Calls a teammate to a room. The ring repeats every few seconds until their app
 * says it's ringing: one message can be lost on a connection that went stale (after
 * sleep or a network change). With no reply in 8 seconds, says they couldn't be reached.
 */
function ring(t: Teammate, n: number) {
  if (!isOnline(t) || roomOf(t) === n) return;
  if (S.call?.number !== n) joinRoom(n);
  const callID = crypto.randomUUID();
  S.ringing.set(t.id, n);
  outgoingCalls.set(t.id, callID);
  S.notice = undefined;
  render();
  const started = Date.now();
  let lastSent = 0;
  const tick = () => {
    if (S.ringing.get(t.id) !== n || outgoingCalls.get(t.id) !== callID) return endOutgoingCall(t.id, callID);
    const elapsed = Date.now() - started;
    const reached = acknowledgedCalls.has(callID);
    if (elapsed >= UNANSWERED_MS || (!reached && elapsed >= UNREACHED_MS)) {
      S.ringing.delete(t.id);
      endOutgoingCall(t.id, callID);
      void send("cancel", t.id, n, callID);
      S.notice = reached ? `${t.name} didn't answer.` : `Couldn't reach ${t.name}. They may be offline or asleep.`;
      render();
      return;
    }
    if (!reached && Date.now() - lastSent >= RING_REPEAT_MS) {
      lastSent = Date.now();
      void send("ring", t.id, n, callID);
    }
    setTimeout(tick, 250);
  };
  tick();
}

function endOutgoingCall(id: string, callID: string) {
  if (outgoingCalls.get(id) === callID) outgoingCalls.delete(id);
  acknowledgedCalls.delete(callID);
}

function stopCalling(t: Teammate) {
  const n = S.ringing.get(t.id);
  if (n === undefined) return;
  S.ringing.delete(t.id);
  const callID = outgoingCalls.get(t.id);
  outgoingCalls.delete(t.id);
  void send("cancel", t.id, n, callID);
  render();
}

function cancelAllCalls() {
  for (const [id, n] of S.ringing) void send("cancel", id, n, outgoingCalls.get(id));
  S.ringing.clear();
  outgoingCalls.clear();
}

function acceptRing() {
  const ring = S.incoming;
  if (!ring) return;
  stopIncomingRing();
  joinRoom(ring.roomNumber);
}

function declineRing() {
  const ring = S.incoming;
  if (!ring) return;
  stopIncomingRing();
  void send("decline", ring.from, ring.roomNumber, ring.callID);
  render();
}

function stopIncomingRing() {
  if (S.incoming?.callID) endedCalls.add(S.incoming.callID);
  S.incoming = undefined;
  clearCallerGone();
  stopRingtone();
}

function clearCallerGone() {
  if (callerGoneTimer !== undefined) window.clearTimeout(callerGoneTimer);
  callerGoneTimer = undefined;
}

// ---------------------------------------------------------------- rooms (LiveKit)

/** Goes up each time I join or leave, so a slow join knows it's no longer wanted. */
let joinAttempt = 0;

function joinRoom(n: number) {
  if (!S.teamID || !ROOMS.includes(n) || S.call?.number === n) return;
  const switching = !!S.call;
  if (S.incoming) stopIncomingRing();
  S.notice = undefined;
  S.error = undefined;
  cancelAllCalls();
  void stopSharing();
  const name = teamRoomID(n);
  S.call = { room: name, number: n, connecting: true, connected: new Set() };
  clearHands();
  render();
  const attempt = ++joinAttempt;
  void (async () => {
    if (switching) await disconnectRoom();
    if (await connectRoom(name, attempt)) await updatePresence();
  })();
}

async function connectRoom(name: string, attempt: number): Promise<boolean> {
  if (!sb) return false;
  // Not the room's name: I may have left and come back to the same one.
  const isCurrent = () => attempt === joinAttempt && !!S.call;
  const { data, error } = await sb.functions.invoke("livekit-token", { body: { room: name } });
  if (error) {
    let message = error.message;
    try {
      const body = await (error as { context?: Response }).context?.json();
      if (body?.error) message = body.error;
    } catch {
      /* keep the generic message */
    }
    if (!isCurrent()) return false;
    S.call = undefined;
    S.error = `Couldn't join the room: ${message}`;
    render();
    return false;
  }
  if (!isCurrent()) return false;

  const lk = new Room({
    adaptiveStream: false,
    dynacast: false,
    // Echo cancellation, noise suppression and automatic gain, like the Mac app.
    audioCaptureDefaults: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
    publishDefaults: {
      audioPreset: { maxBitrate: 48_000 },
      dtx: true,
      red: true,
      screenShareEncoding: { maxBitrate: 6_000_000, maxFramerate: 15 },
      videoCodec: "h264",
      degradationPreference: "maintain-resolution",
    },
  });
  wireRoom(lk);
  room = lk;
  try {
    await lk.connect(data.url, data.token);
  } catch (e) {
    await closeRoom(lk);
    if (attempt !== joinAttempt) return false;
    S.call = undefined;
    S.error = `Couldn't join the room: ${errorText(e)}`;
    render();
    return false;
  }
  if (!isCurrent() || room !== lk) {
    await closeRoom(lk);
    return false;
  }
  S.call!.connecting = false;
  joinedAt = performance.now();
  playSound("join");
  // A missing or blocked microphone shouldn't keep you out of the room:
  // stay in it muted (you can still listen, share and draw) and say why.
  await lk.startAudio().catch(() => {});
  if (!S.muted) {
    try {
      await lk.localParticipant.setMicrophoneEnabled(true);
    } catch (e) {
      if (room !== lk) return false;
      S.muted = true;
      S.notice = micProblem(e);
    }
  }
  reportParticipants();
  return true;
}

function micProblem(e: unknown): string {
  const name = e && typeof e === "object" && "name" in e ? String((e as Error).name) : "";
  if (name === "NotFoundError" || name === "OverconstrainedError")
    return "No microphone found, so you're muted. Plug one in, then click the mic button.";
  if (name === "NotAllowedError" || name === "SecurityError")
    return "Windows blocked the microphone, so you're muted. Turn on Settings > Privacy & security > Microphone > \"Let desktop apps access your microphone\", then click the mic button.";
  if (name === "NotReadableError" || name === "AbortError")
    return "Another app is using the microphone, so you're muted. Close it, then click the mic button.";
  return `Microphone problem (${errorText(e)}), so you're muted.`;
}

function participantID(p?: Participant) {
  return p ? norm(p.identity) : undefined;
}

let joinedAt = 0;

function reportParticipants() {
  if (!room || !S.call) return;
  const before = S.call.connected;
  const now = new Set([...room.remoteParticipants.values()].map((p) => norm(p.identity)));
  // Chime when someone joins or leaves my room (not for the people already there).
  if (!S.call.connecting && performance.now() - joinedAt > 1500) {
    if ([...now].some((id) => !before.has(id))) playSound("teammateJoined");
    else if ([...before].some((id) => !now.has(id))) playSound("teammateLeft");
  }
  // Someone new arrived: tell them my hand is up. Someone left: their hand goes.
  const mine = S.me && S.hands.get(S.me.id);
  if (mine !== undefined && [...now].some((id) => !before.has(id))) sendHand(true, mine);
  for (const id of [...S.hands.keys()]) if (id !== S.me?.id && !now.has(id)) S.hands.delete(id);
  S.call.connected = now;
  for (const id of S.call.connected) S.ringing.delete(id);
  render();
}

function wireRoom(lk: Room) {
  lk.on(RoomEvent.ParticipantConnected, reportParticipants);
  lk.on(RoomEvent.ParticipantDisconnected, (p: RemoteParticipant) => {
    const id = norm(p.identity);
    for (const board of boards.values()) board.removeUser(id);
    remoteShareStopped(id);
    reportParticipants();
  });
  lk.on(RoomEvent.TrackSubscribed, (track: RemoteTrack, _pub, p: RemoteParticipant) => {
    if (track.kind === Track.Kind.Audio) {
      const element = track.attach();
      document.getElementById("audio")!.appendChild(element);
    } else if (track.source === Track.Source.ScreenShare) {
      remoteShareStarted(norm(p.identity), track);
    }
  });
  lk.on(RoomEvent.TrackUnsubscribed, (track: RemoteTrack, _pub, p: RemoteParticipant) => {
    track.detach().forEach((el) => el.remove());
    if (track.source === Track.Source.ScreenShare) remoteShareStopped(norm(p.identity));
  });
  lk.on(RoomEvent.ActiveSpeakersChanged, (speakers: Participant[]) => {
    S.speaking = new Set(speakers.map((s) => norm(s.identity)).filter((id) => id !== S.me?.id));
    selfSpeakingChanged(speakers.some((s) => norm(s.identity) === S.me?.id));
    render();
  });
  lk.on(RoomEvent.DataReceived, (payload, p, _kind, topic) => {
    const from = participantID(p);
    if (topic === "soundboard" && from) {
      const id = new TextDecoder().decode(payload.slice(0, 200));
      if (id === "stop") return stopClip();
      // Each person can silence these with Settings → Sounds.
      if (sounds.enabled()) playClip(id);
      return;
    }
    if (topic === "games" && from) return receiveGame(new TextDecoder().decode(payload), from);
    if (topic === "hands" && from) return receiveHand(new TextDecoder().decode(payload), from);
    if (topic !== "ink" || !from) return;
    try {
      const message = JSON.parse(new TextDecoder().decode(payload)) as InkMessage;
      boardFor(message.b).apply(message, from);
      if (overlayOpen && norm(message.b) === S.me?.id) {
        void emitTo("overlay", "ink-message", { message, from });
      }
    } catch {
      /* not a drawing message */
    }
  });
  lk.on(RoomEvent.LocalTrackUnpublished, (pub: LocalTrackPublication) => {
    // Sharing stopped from Windows' own "Stop sharing" bar.
    if (pub.source === Track.Source.ScreenShare && S.sharing) void stopSharing();
  });
  lk.on(RoomEvent.Disconnected, () => {
    if (room !== lk) return; // our own disconnect
    room = undefined;
    cleanUpSharing();
    if (S.call) {
      S.call = undefined;
      clearHands();
      playSound("leave");
      S.notice = "You were disconnected from the room.";
      void updatePresence();
      render();
    }
  });
}

/** Closes one connection: a newer one may already be up, and stays. */
async function closeRoom(lk: Room) {
  if (room === lk) await disconnectRoom();
  else await lk.disconnect();
}

async function disconnectRoom() {
  const old = room;
  room = undefined;
  cleanUpSharing();
  await old?.disconnect();
  document.getElementById("audio")!.replaceChildren();
}

function leaveRoom() {
  if (!S.call) return;
  joinAttempt++;
  S.call = undefined;
  clearHands();
  playSound("leave");
  cancelAllCalls();
  S.muted = false;
  render();
  void (async () => {
    await disconnectRoom();
    await updatePresence();
  })();
}

// ---------------------------------------------------------------- raise hand
//
// A queue for who wants to talk next, the same as the Mac app: each hand carries the
// time it went up, so everyone in the room sees the same order.

const isHandRaised = () => !!S.me && S.hands.has(S.me.id);

/** Place in the queue (1 = next), or undefined if their hand is down. */
function handPosition(id: string): number | undefined {
  if (!S.hands.has(id)) return undefined;
  const order = [...S.hands.entries()].sort((a, b) =>
    a[1] !== b[1] ? a[1] - b[1] : a[0].toUpperCase() < b[0].toUpperCase() ? -1 : 1,
  );
  return order.findIndex(([key]) => key === id) + 1;
}

const ordinal = (n: number) =>
  n + ([11, 12, 13].includes(n % 100) ? "th" : ({ 1: "st", 2: "nd", 3: "rd" } as Record<number, string>)[n % 10] ?? "th");

let handTalkTime = 0;
let handTalkStarted: number | undefined;
let handTalkCheck: number | undefined;
let selfSpeaking = false;

function toggleHand() {
  if (!S.me || !S.call || S.call.connecting) return;
  if (isHandRaised()) return lowerMyHand();
  const at = Date.now() / 1000;
  S.hands.set(S.me.id, at);
  handTalkTime = 0;
  handTalkStarted = undefined;
  sendHand(true, at);
  // Already mid-sentence: that counts toward lowering it.
  if (selfSpeaking) selfSpeakingChanged(true);
  render();
}

function lowerMyHand() {
  if (!S.me || !S.hands.has(S.me.id)) return;
  S.hands.delete(S.me.id);
  clearTimeout(handTalkCheck);
  handTalkStarted = undefined;
  sendHand(false);
  render();
}

function clearHands() {
  S.hands.clear();
  selfSpeaking = false;
  clearTimeout(handTalkCheck);
  handTalkStarted = undefined;
}

function sendHand(raised: boolean, at?: number) {
  const message = raised ? { t: "raise", at } : { t: "lower" };
  void room?.localParticipant.publishData(new TextEncoder().encode(JSON.stringify(message)), {
    reliable: true,
    topic: "hands",
  });
}

function receiveHand(text: string, from: string) {
  if (!S.call) return;
  try {
    const message = JSON.parse(text) as { t: string; at?: number };
    if (message.t === "raise") {
      const isNew = !S.hands.has(from);
      S.hands.set(from, typeof message.at === "number" ? message.at : Date.now() / 1000);
      // A repeat for someone who just joined isn't news to me.
      if (isNew && performance.now() - joinedAt > 1500) playSound("handRaised");
    } else if (message.t === "lower") {
      S.hands.delete(from);
    }
    render();
  } catch {
    /* not a hand message */
  }
}

/** Talking for about 2½ seconds in total (not a cough or an "mm-hm") lowers my hand. */
function selfSpeakingChanged(on: boolean) {
  if (on || selfSpeaking) lastSelfSpoke = performance.now();
  selfSpeaking = on;
  if (!isHandRaised()) return;
  if (on) {
    if (handTalkStarted !== undefined) return;
    handTalkStarted = performance.now();
    clearTimeout(handTalkCheck);
    handTalkCheck = window.setTimeout(lowerMyHand, Math.max(0, 2500 - handTalkTime));
  } else if (handTalkStarted !== undefined) {
    handTalkTime += performance.now() - handTalkStarted;
    handTalkStarted = undefined;
    clearTimeout(handTalkCheck);
  }
}

const HAND_ICON = `<svg viewBox="0 0 24 24" width="14" height="14"><path d="M8 13V5.5a1.5 1.5 0 0 1 3 0V11V3.5a1.5 1.5 0 0 1 3 0V11V5a1.5 1.5 0 0 1 3 0v6.5V8.5a1.5 1.5 0 0 1 3 0V15a7 7 0 0 1-7 7h-.6a7 7 0 0 1-5.4-2.6L3.6 15.6a1.6 1.6 0 0 1 2.4-2.1L8 15.5z" fill="currentColor"/></svg>`;

function handBadge(id: string) {
  const place = handPosition(id);
  if (place === undefined) return "";
  return `<span class="hand-badge" title="Hand raised: ${place === 1 ? "next to talk" : `${ordinal(place)} in line`}">${HAND_ICON}${place}</span>`;
}

async function toggleMute() {
  S.muted = !S.muted;
  playSound(S.muted ? "muted" : "unmuted");
  S.notice = undefined;
  render();
  try {
    await room?.localParticipant.setMicrophoneEnabled(!S.muted);
  } catch (e) {
    S.muted = true;
    S.notice = micProblem(e);
    render();
  }
}

// ---------------------------------------------------------------- drawing

function boardFor(id: string) {
  const key = norm(id);
  let board = boards.get(key);
  if (!board) {
    board = new InkBoard();
    boards.set(key, board);
  }
  return board;
}

/** Applies my own drawing immediately, then sends it to everyone in the room. */
function sendInk(message: InkMessage, fromOverlay = false) {
  if (!room || !S.me) return;
  boardFor(message.b).apply(message, S.me.id);
  if (!fromOverlay && overlayOpen && norm(message.b) === S.me.id) {
    void emitTo("overlay", "ink-message", { message, from: S.me.id });
  }
  // Strokes must all arrive; pointer positions can be dropped if the network is busy.
  const reliable = !["cursor", "leave", "info"].includes(message.k);
  void room.localParticipant.publishData(new TextEncoder().encode(JSON.stringify(message)), {
    reliable,
    topic: "ink",
  });
}

function sendPeopleToOverlay() {
  if (!overlayOpen || !S.me) return;
  const everyone = [S.me, ...S.teammates];
  void emitTo("overlay", "ink-people", {
    me: S.me.id,
    colors: Object.fromEntries(everyone.map((t) => [t.id, colorOf(t.id)])),
    names: Object.fromEntries(everyone.map((t) => [t.id, t.name])),
  });
}

// ---------------------------------------------------------------- games

// The office window runs the coin and table tennis; this window owns the call, so it passes
// "games" messages back and forth and says who's who.
let gamesReady = false;
const gamesQueue: { text: string; from: string }[] = [];
let lastGamesContext = "";

function receiveGame(text: string, from: string) {
  const flip = text.includes('"t":"coin"');
  if (gamesReady) void emitTo("office", "games-message", { text, from });
  else if (flip) gamesQueue.push({ text, from });
  // Someone flipped the coin: everyone in the room gets to see it.
  if (flip) void invoke("open_office", { focus: false });
}

function sendGamesContext() {
  if (!gamesReady || !S.me) return;
  const everyone = [S.me, ...S.teammates];
  const context = {
    me: S.me.id,
    inRoom: !!S.call && !S.call.connecting,
    peers: S.call ? [...S.call.connected] : [],
    names: Object.fromEntries(everyone.map((t) => [t.id, firstName(t.name)])),
    colors: Object.fromEntries(everyone.map((t) => [t.id, colorOf(t.id)])),
  };
  const json = JSON.stringify(context);
  if (json === lastGamesContext) return;
  lastGamesContext = json;
  void emitTo("office", "games-context", context);
}

// ---------------------------------------------------------------- virtual office
//
// The same as the Mac app: presence says who's online and in which room; the rest
// (talking, muted, where someone wandered to) goes over the team channel, and only
// while somebody has their office open and says "hi" every so often.
//
// The office has its own window (office.html). This one passes messages between it and the
// team, and remembers the balls, scores and drawings while that window is closed.

/** What the office window says about me; the panel ends the drink and the reaction by itself. */
interface OfficeMe extends Pick<Person, "target" | "lie" | "drink" | "react" | "reactN" | "act" | "item" | "itemN" | "wear"> { drinkUntil?: number; reactUntil?: number }
const officeInfo = new Map<string, OfficeSignal>();
let officeShared = new Shared();
let officeSharedTeam: string | undefined;
let officeMe: OfficeMe = {};
/** A teammate has their office open until then; otherwise I keep quiet. */
let officeWatchedUntil = 0;
/** My own office is open until then: its window needs the roster. */
let officeOpenUntil = 0;
let officeTimer: number | undefined;
let officeSent = "";
let officeRosterSent = "";
let lastSelfSpoke = -Infinity;

function myOfficeSignal(me: string): OfficeSignal {
  const { target, lie, drink, drinkUntil = 0, react, reactUntil = 0, reactN, act, item, itemN, wear } = officeMe, now = refNow();
  return {
    kind: "me",
    from: me,
    ...target,
    // Held a moment, so gaps between words don't flicker.
    talking: !!S.call && !S.muted && (selfSpeaking || performance.now() - lastSelfSpoke < 600),
    muted: !!S.call && S.muted,
    dnd: S.doNotDisturb,
    hand: isHandRaised(),
    sharing: S.sharing,
    lie, act, item, itemN, wear,
    ...(now < drinkUntil ? { drink } : {}),
    ...(now < reactUntil ? { react, reactN } : {}),
  };
}

function officeRoster(me: Teammate): Person[] {
  const { talking, muted, dnd, hand, sharing } = myOfficeSignal(me.id);
  const people: Person[] = [{ id: me.id, name: me.name, shirt: SHIRTS[me.colorIndex % SHIRTS.length], room: S.call?.number ?? 0, talking, muted, dnd, hand, sharing }];
  for (const t of S.teammates.filter(isOnline)) {
    const info = officeInfo.get(t.id), room = roomOf(t) ?? 0, withMe = isInMyRoom(t), { drink, lie, react, reactN, act, item, itemN, wear } = info ?? {};
    people.push({
      id: t.id, name: firstName(t.name), shirt: SHIRTS[t.colorIndex % SHIRTS.length], room,
      // In my own room the call itself knows best.
      talking: room > 0 && (withMe ? S.speaking.has(t.id) : !!info?.talking),
      muted: room > 0 && !!info?.muted,
      dnd: !!info?.dnd,
      hand: room > 0 && (withMe ? S.hands.has(t.id) : !!info?.hand),
      sharing: room > 0 && (withMe ? S.sharingUsers.has(t.id) : !!info?.sharing),
      target: pointIn(info?.x, info?.y),
      drink, lie, react, reactN, act, itemN, wear, item: item && item.length < 12 ? item : undefined,
    });
  }
  return people;
}

function sendOffice(signal: OfficeSignal) {
  void channel?.send({ type: "broadcast", event: "office", payload: signal });
}

function receiveOffice(payload: unknown) {
  const signal = readSignal(payload), me = S.me?.id;
  if (!me || !signal || signal.from === me) return;
  if (signal.kind === "me") officeInfo.set(signal.from, signal);
  else if (signal.kind === "hi") {
    officeShared.missed(signal, me, (id) => S.teammates.some((t) => t.id === id && isOnline(t))).forEach(sendOffice);
    officeWatchedUntil = Date.now() + 45_000;
    officeSent = "";
    officeRun();
  } else {
    officeShared.receive(signal);
    if (Date.now() < officeOpenUntil) void emitTo("office", "office-signals", [signal]);
  }
}

/** Another team has its own balls, scores and drawings. */
function officeForTeam(team: string) {
  if (officeSharedTeam && officeSharedTeam !== team) {
    officeShared = new Shared();
    void emitTo("office", "office-forget", {});
  }
  officeSharedTeam = team;
}

/** Runs only while an office is open somewhere: mine or a teammate's. */
function officeRun() {
  officeTimer ??= window.setInterval(officeTick, 125);
}
function officeTick() {
  const now = Date.now(), watched = now < officeWatchedUntil, opened = now < officeOpenUntil;
  if (!S.me || (!watched && !opened)) {
    clearInterval(officeTimer);
    officeTimer = undefined;
    return;
  }
  if (watched) {
    const signal = myOfficeSignal(S.me.id), text = JSON.stringify(signal);
    if (text !== officeSent) { officeSent = text; sendOffice(signal); }
  }
  if (opened) {
    const roster = { me: S.me.id, people: officeRoster(S.me), call: S.call?.number }, text = JSON.stringify(roster);
    if (text !== officeRosterSent) { officeRosterSent = text; void emitTo("office", "office-roster", roster); }
  }
}
// The office window came on screen: everything it missed, then everyone who's here.
void listen("office-open", () => {
  if (!S.me) return;
  void emitTo("office", "office-signals", officeShared.everything(S.me.id));
  officeOpenUntil = Date.now() + 40_000;
  officeRosterSent = "";
  officeRun();
  officeTick();
});
void listen("office-hi", () => {
  if (!S.me) return;
  officeOpenUntil = Date.now() + 40_000;
  sendOffice({ kind: "hi", from: S.me.id, ...officeShared.known() });
  officeRun();
});
void listen("office-closed", () => { officeOpenUntil = 0; });
void listen<OfficeMe>("office-me", (e) => { officeMe = e.payload; });
void listen<OfficeSignal>("office-send", (e) => {
  const signal = readSignal(e.payload);
  if (!signal || signal.from !== S.me?.id) return;
  officeShared.receive(signal);
  sendOffice(e.payload);
});
void listen<{ room: number }>("office-go", (e) => {
  if (e.payload.room === 0) leaveRoom();
  else joinRoom(e.payload.room);
  officeTick();
});
// The call's buttons inside the office.
void listen<{ act: string; id?: string }>("office-act", (e) => {
  const { act, id } = e.payload;
  if (act === "sb") return id && playToRoom(id);
  if (act === "sb-stop") return playToRoom();
  if (!S.call) return;
  if (act === "mute") void toggleMute();
  else if (act === "hand") toggleHand();
  else if (act === "share") void (S.sharing ? stopSharing() : shareFromOffice());
  officeTick();
});
/** The screen picker belongs to this window, so it has to be showing. */
async function shareFromOffice() {
  if (!room) return;
  await invoke("set_picking", { on: true });
  await invoke("show_panel");
  await startSharing();
  if (S.sharing || !S.error) return;
  S.error = undefined;
  S.notice = "Click the 🖥 button here to choose what to share.";
  render();
}

void listen("games-ready", () => {
  gamesReady = true;
  lastGamesContext = "";
  sendGamesContext();
  for (const m of gamesQueue.splice(0)) void emitTo("office", "games-message", m);
});
void listen<{ text: string; reliable: boolean }>("games-send", (e) => {
  void room?.localParticipant.publishData(new TextEncoder().encode(e.payload.text), {
    reliable: e.payload.reliable,
    topic: "games",
  });
});

// ---------------------------------------------------------------- sharing my screen

async function startSharing() {
  if (!room || !S.me) return;
  S.error = undefined;
  // The screen picker takes focus from the panel. Without this the panel hides as it
  // loses focus, which cancels the picker, so sharing "sometimes" did nothing.
  await invoke("set_picking", { on: true });
  try {
    await room.localParticipant.setScreenShareEnabled(
      true,
      {
        audio: false,
        resolution: { width: 2560, height: 1440, frameRate: 15 },
        contentHint: "text",
        video: { displaySurface: "monitor" },
        selfBrowserSurface: "exclude",
        surfaceSwitching: "exclude",
      },
      {
        screenShareEncoding: { maxBitrate: 6_000_000, maxFramerate: 15 },
        videoCodec: "h264",
        degradationPreference: "maintain-resolution",
      },
    );
  } catch (e) {
    // Cancelling the picker isn't an error worth showing.
    if (!/denied|cancel|abort/i.test(errorText(e))) S.error = `Couldn't share the screen: ${errorText(e)}`;
    return render();
  } finally {
    void invoke("set_picking", { on: false });
  }
  const track = room.localParticipant.getTrackPublication(Track.Source.ScreenShare)?.track;
  if (!track) return;
  S.sharing = true;
  playSound("shareStarted");
  const settings = track.mediaStreamTrack.getSettings();
  shareAspect = settings.width && settings.height ? settings.width / settings.height : 16 / 9;
  boardFor(S.me.id).reset();

  // The see-through layer where teammates' drawings appear. It can cover a whole screen;
  // a single shared window can't be followed, so then only viewers see the drawings.
  if ((settings as { displaySurface?: string }).displaySurface !== "window") {
    // Mark it open first: the overlay may say "ready" before invoke() returns.
    overlayOpen = true;
    try {
      await invoke("open_overlay", { aspect: shareAspect });
      sendPeopleToOverlay();
    } catch (e) {
      overlayOpen = false;
      S.notice = `Drawings won't show on your screen: ${errorText(e)}`;
    }
  } else {
    S.notice = "Teammates can draw on this window, but only they see it. Share your entire screen to see drawings too.";
  }
  const sendInfo = () => S.me && sendInk({ k: "info", b: S.me.id, a: shareAspect });
  sendInfo();
  shareInfoTimer = window.setInterval(sendInfo, 1000);
  render();
}

async function stopSharing() {
  if (!S.sharing) return;
  cleanUpSharing();
  render();
  await room?.localParticipant.setScreenShareEnabled(false);
}

function cleanUpSharing() {
  if (S.sharing && S.call) playSound("shareStopped");
  S.sharing = false;
  S.drawing = false;
  if (shareInfoTimer !== undefined) window.clearInterval(shareInfoTimer);
  shareInfoTimer = undefined;
  if (overlayOpen) void invoke("close_overlay");
  overlayOpen = false;
  if (S.me) boards.get(S.me.id)?.reset();
}

function toggleDrawMode() {
  if (!S.sharing || !overlayOpen) return;
  S.drawing = !S.drawing;
  void invoke("set_overlay_interactive", { on: S.drawing });
  void emitTo("overlay", "ink-interactive", S.drawing);
  render();
}

void listen("overlay-ready", () => {
  sendPeopleToOverlay();
  void emitTo("overlay", "ink-interactive", S.drawing);
});
void listen<InkMessage>("overlay-ink", (event) => sendInk(event.payload, true));
void listen("overlay-exit", () => {
  if (S.drawing) toggleDrawMode();
});

// ---------------------------------------------------------------- watching a teammate's screen

const viewerEl = document.getElementById("viewer")!;
const panelEl = document.getElementById("panel")!;
const video = document.getElementById("viewer-video") as HTMLVideoElement;
let viewerInk: InkView | undefined;

function remoteShareStarted(user: string, track: RemoteTrack) {
  // Chime for a share that starts while I'm in the room (not one already on when I join).
  if (!S.sharingUsers.has(user) && performance.now() - joinedAt > 1500) playSound("teammateShareStarted");
  S.sharingUsers.set(user, track);
  if (!S.viewing) openViewer(user);
  render();
}

function remoteShareStopped(user: string) {
  if (!S.sharingUsers.has(user)) return;
  if (S.call) playSound("teammateShareStopped");
  S.sharingUsers.delete(user);
  boards.delete(user);
  if (S.viewing === user) {
    const next = S.sharingUsers.keys().next().value;
    if (next) openViewer(next);
    else closeViewer();
  }
  render();
}

function openViewer(user: string) {
  const track = S.sharingUsers.get(user);
  if (!track || !S.me) return;
  S.viewing = user;
  track.attach(video);
  const board = boardFor(user);
  board.reset();
  const canvas = document.getElementById("viewer-ink") as HTMLCanvasElement;
  const people = { me: S.me.id, color: colorOf, name: nameOf };
  if (!viewerInk) {
    viewerInk = new InkView(canvas, board, user, people, (m) => sendInk(m), true);
  } else {
    viewerInk.people = people;
    viewerInk.attach(board, user);
  }
  viewerInk.interactive = true;
  const dims = track.mediaStreamTrack.getSettings();
  viewerInk.fallbackAspect = dims.width && dims.height ? dims.width / dims.height : undefined;
  panelEl.hidden = true;
  viewerEl.hidden = false;
  renderViewerControls();
  void invoke("enter_viewer", { title: `${nameOf(user)}’s Screen — drag to draw` });
}

function closeViewer() {
  if (S.viewing) S.sharingUsers.get(S.viewing)?.detach(video);
  viewerInk?.finish();
  S.viewing = undefined;
  viewerEl.hidden = true;
  panelEl.hidden = false;
  void invoke("enter_panel", { show: false });
  render();
}

function renderViewerControls() {
  const pin = document.getElementById("viewer-pin")!;
  pin.textContent = keepInk.get() ? "📌 Keep" : "Fade";
  pin.title = keepInk.get()
    ? "Drawings stay until cleared. Click to make them fade."
    : "Drawings fade. Click to keep them until cleared.";
}

document.getElementById("viewer-pin")!.addEventListener("click", () => {
  keepInk.set(!keepInk.get());
  renderViewerControls();
});
document.getElementById("viewer-clear")!.addEventListener("click", () => {
  if (S.viewing) sendInk({ k: "clear", b: S.viewing });
});
void listen("viewer-closed", () => closeViewer());

// ---------------------------------------------------------------- panel UI

const esc = (text: string) =>
  text.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);
const initials = (name: string) =>
  name.split(" ").slice(0, 2).map((w) => w[0] ?? "").join("").toUpperCase();

let built: Phase | undefined;
let lastHeight = 0;

function render() {
  sendGamesContext();
  if (S.phase !== built) buildSkeleton();
  if (S.phase === "team") renderTeam();
  if (S.phase === "welcome") renderWelcome();
  const updateEl = panelEl.querySelector<HTMLButtonElement>(".update");
  if (updateEl) {
    updateEl.classList.toggle("has-update", !!update.available && !updateWorking());
    updateEl.classList.toggle("working", updateWorking());
    updateEl.disabled = updateWorking();
    updateEl.title = updateWorking()
      ? "Updating…"
      : update.available
        ? `Update to ${update.available.version}${S.call ? ". You'll be back in the room right after" : ""}`
        : `Check for updates (you have ${update.current})`;
    updateEl.setAttribute("aria-label", updateEl.title);
  }
  panelEl.querySelector(".sboard")?.classList.toggle("on", !!menuEl?.classList.contains("soundboard"));
  const dnd = panelEl.querySelector<HTMLElement>(".dnd");
  if (dnd) {
    dnd.classList.toggle("on", S.doNotDisturb);
    dnd.title = S.doNotDisturb ? "Do Not Disturb is on. Click to turn it off." : "Do Not Disturb";
  }
  reportHeight();
}

function reportHeight() {
  if (S.viewing) return;
  requestAnimationFrame(() => {
    const height = Math.ceil(panelEl.getBoundingClientRect().height);
    if (height && height !== lastHeight) {
      lastHeight = height;
      void invoke("set_panel_height", { height });
    }
  });
}

function buildSkeleton() {
  built = S.phase;
  closeMenu();
  if (S.phase === "config") {
    panelEl.innerHTML = `<div class="welcome"><h1>Setup needed</h1>
      <div class="hint">This build has no Supabase settings. Rebuild it with the team's settings.</div>
      <div class="buttons"><button class="btn" data-action="quit">Quit</button></div></div>`;
  } else if (S.phase === "loading") {
    panelEl.innerHTML = `<div class="welcome"><div class="hint">Loading…</div></div>`;
  } else if (S.phase === "welcome") {
    panelEl.innerHTML = `<div class="welcome">
      <h1>Just Show Up!</h1>
      <input id="w-name" placeholder="Your name" autocomplete="name" />
      <input id="w-code" placeholder="Team code, e.g. MANGO-482913" hidden />
      <div class="buttons" id="w-buttons"></div>
      <div class="hint" id="w-hint">Joining? Ask a teammate for the team code.</div>
      <div class="error" id="w-error" hidden></div>
    </div>`;
    const name = document.getElementById("w-name") as HTMLInputElement;
    name.value = localStorage.getItem("displayName") ?? "";
    name.addEventListener("input", () => {
      localStorage.setItem("displayName", name.value);
      renderWelcome();
    });
    document.getElementById("w-code")!.addEventListener("input", renderWelcome);
    document.getElementById("w-code")!.addEventListener("keydown", (e) => {
      if ((e as KeyboardEvent).key === "Enter") void joinFromWelcome();
    });
  } else {
    panelEl.innerHTML = `
      <div class="header">Just Show Up!<button class="gear" data-action="gear" title="Settings">⚙︎</button><button class="update" data-action="update"><svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9.5"/><path d="M12 7v9.5M8.2 12.9l3.8 3.8 3.8-3.8"/></svg></button><button class="sboard" data-action="soundboard" title="Soundboard"><svg viewBox="0 0 24 24" width="15" height="15"><path d="M9 18V6l10-2v12" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round"/><circle cx="6.5" cy="18" r="2.5" fill="currentColor"/><circle cx="16.5" cy="16" r="2.5" fill="currentColor"/></svg></button><button class="dnd" data-action="dnd" title="Do Not Disturb"><svg viewBox="0 0 24 24" width="15" height="15"><path d="M20 14.5A8.5 8.5 0 0 1 9.5 4a8.5 8.5 0 1 0 10.5 10.5z" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round"/></svg></button></div>
      <div class="pad inline" id="name-wrap" hidden>
        <input id="name-input" placeholder="Your name" />
        <button class="btn primary" data-action="save-name">Save</button>
        <button class="link" data-action="cancel-name">Cancel</button>
      </div>
      <div id="dyn"></div>`;
    const nameInput = document.getElementById("name-input") as HTMLInputElement;
    nameInput.addEventListener("keydown", (e) => {
      if (e.key === "Enter") void saveName();
      if (e.key === "Escape") setEditingName(false);
    });
  }
}

function renderWelcome() {
  const name = (document.getElementById("w-name") as HTMLInputElement).value.trim();
  const codeEl = document.getElementById("w-code") as HTMLInputElement;
  const joining = !codeEl.hidden;
  const buttons = document.getElementById("w-buttons")!;
  buttons.innerHTML = joining
    ? `<button class="btn primary" data-action="w-join" ${name && codeEl.value.trim() ? "" : "disabled"}>Join Team</button>
       <button class="link" data-action="w-back">Back</button>`
    : `<button class="btn primary" data-action="w-show-join" ${name ? "" : "disabled"}>Join a Team</button>
       <button class="btn" data-action="w-start" ${name ? "" : "disabled"}>Start a Team</button>`;
  document.getElementById("w-hint")!.hidden = joining;
  const error = document.getElementById("w-error")!;
  error.hidden = !S.error;
  error.textContent = S.error ?? "";
}

async function joinFromWelcome() {
  const name = (document.getElementById("w-name") as HTMLInputElement).value.trim();
  const code = (document.getElementById("w-code") as HTMLInputElement).value.trim();
  if (!name || !code) return;
  await onboard((c) => c.rpc("join_team", { my_name: name, team_code: code }));
}

function setEditingName(on: boolean) {
  S.editingName = on;
  document.getElementById("name-wrap")!.hidden = !on;
  if (on) {
    const input = document.getElementById("name-input") as HTMLInputElement;
    input.value = S.me?.name ?? "";
    input.focus();
    input.select();
  }
  reportHeight();
}

async function saveName() {
  const value = (document.getElementById("name-input") as HTMLInputElement).value.trim();
  if (!value) return;
  if (value === S.me?.name || (await run((c) => c.rpc("set_my_name", { new_name: value })))) {
    localStorage.setItem("displayName", value);
    setEditingName(false);
  }
}

/** A small face for the room tiles. */
function miniAvatar(t: Teammate) {
  const photo = t.avatarPath ? `<img src="${esc(avatarURL(t.avatarPath))}" alt="" onerror="this.remove()" />` : "";
  return `<span class="mini" style="background:${colorOf(t.id)}" title="${esc(t.name)}">${esc(initials(t.name))}${photo}</span>`;
}

function avatarURL(path: string) {
  return `${env.VITE_SUPABASE_URL}/storage/v1/object/public/avatars/${path.split("/").map(encodeURIComponent).join("/")}`;
}

function avatar(t: Teammate, speaking = false) {
  // Their photo covers the initials once it loads (and is removed if it can't).
  const photo = t.avatarPath ? `<img src="${esc(avatarURL(t.avatarPath))}" alt="" onerror="this.remove()" />` : "";
  return `<div class="avatar${speaking ? " speaking" : ""}" style="background:${colorOf(t.id)}">${esc(initials(t.name))}${photo}${
    isOnline(t) ? '<span class="dot"></span>' : ""
  }</div>`;
}

// ---------------------------------------------------------------- profile photo

/** Lets me pick a photo, shrinks it to a 256-pixel square and uploads it. */
function choosePhoto() {
  const input = document.createElement("input");
  input.type = "file";
  input.accept = "image/png,image/jpeg,image/webp,image/gif,image/bmp";
  // Losing focus to the file picker must not hide the panel.
  void invoke("set_picking", { on: true });
  const done = () => void invoke("set_picking", { on: false });
  input.addEventListener("cancel", done);
  window.addEventListener("focus", done, { once: true });
  input.addEventListener("change", () => {
    done();
    const file = input.files?.[0];
    if (file) void uploadPhoto(file);
  });
  input.click();
}

async function uploadPhoto(file: File) {
  if (!sb || !S.me) return;
  let jpeg: Blob;
  try {
    jpeg = await squareJPEG(file, 256);
  } catch {
    S.error = "That file isn't a photo the app can read.";
    return render();
  }
  const old = S.me.avatarPath;
  const path = `${S.me.id}/${Math.floor(Date.now() / 1000)}.jpg`;
  const { error } = await sb.storage
    .from("avatars")
    .upload(path, jpeg, { contentType: "image/jpeg", cacheControl: "31536000", upsert: true });
  if (error) {
    S.error = `Couldn't upload the photo: ${errorText(error)}`;
    return render();
  }
  if ((await run((c) => c.rpc("set_my_avatar", { path }))) && old) {
    await sb.storage.from("avatars").remove([old]);
  }
}

async function removePhoto() {
  const old = S.me?.avatarPath;
  if (!sb || !old) return;
  if (await run((c) => c.rpc("set_my_avatar", { path: null }))) await sb.storage.from("avatars").remove([old]);
}

/** The middle square of an image, resized, as a JPEG. */
async function squareJPEG(file: File, size: number): Promise<Blob> {
  const bitmap = await createImageBitmap(file);
  const side = Math.min(bitmap.width, bitmap.height);
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext("2d")!;
  ctx.imageSmoothingQuality = "high";
  ctx.drawImage(bitmap, (bitmap.width - side) / 2, (bitmap.height - side) / 2, side, side, 0, 0, size, size);
  bitmap.close();
  return new Promise((resolve, reject) =>
    canvas.toBlob((blob) => (blob ? resolve(blob) : reject(new Error("encode failed"))), "image/jpeg", 0.85),
  );
}

function callBar(call: CallState) {
  let status: string;
  if (call.connecting) status = "Connecting…";
  else if (S.drawing) status = "Drawing · Esc to stop";
  else if (S.sharing) status = "Sharing your screen";
  else if (S.me && handPosition(S.me.id) !== undefined) {
    const place = handPosition(S.me.id)!;
    status = place === 1 ? "Hand raised · you're next" : `Hand raised · ${ordinal(place)} in line`;
  } else {
    const names = teammatesIn(call.number).map((t) => firstName(t.name));
    status = names.length ? `With ${names.join(", ")}` : "Just you so far";
    if (S.muted) status += " · muted";
  }
  return `<div class="bar call">
    <div class="text"><div class="title">${roomName(call.number)}</div><div class="sub">${esc(status)}</div></div>
    <button class="round ${S.muted ? "orange" : ""}" data-action="mute" title="${S.muted ? "Unmute" : "Mute"}">${S.muted ? "🔇" : "🎙"}</button>
    <button class="round ${S.sharing ? "green" : ""}" data-action="share" title="${S.sharing ? "Stop sharing" : "Share your screen"}">🖥</button>
    ${
      S.sharing && overlayOpen
        ? `<button class="round ${S.drawing ? "blue" : ""}" data-action="draw" title="${S.drawing ? "Stop drawing (Esc)" : "Draw on your own screen"}">✏️</button>`
        : ""
    }
    ${S.sharing ? `<button class="round" data-action="clear" title="Clear all drawings">🧽</button>` : ""}
    ${
      call.connecting
        ? ""
        : `<button class="round hand ${isHandRaised() ? "yellow" : ""}" data-action="hand" title="${isHandRaised() ? "Lower your hand" : "Raise your hand to talk next"}">${HAND_ICON}</button>`
    }
    <button class="round red" data-action="leave" title="Leave the room">✕</button>
  </div>`;
}

const SPEAKER_ICON = `<svg viewBox="0 0 24 24" width="11" height="11"><path d="M4 9v6h4l5 4V5L8 9H4z" fill="currentColor"/><path d="M16 9a4 4 0 0 1 0 6M18.5 6.5a7.5 7.5 0 0 1 0 11" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg>`;

/** Opens the virtual office: a picture of the cabin, with the faces of whoever is in a room. */
function officeButton() {
  const inside = [...(S.call && S.me ? [S.me] : []), ...ROOMS.flatMap(teammatesIn)];
  const names = inside.map((t) => (t.id === S.me?.id ? "you" : firstName(t.name))).join(", ");
  const people = inside.length
    ? `<span class="faces">${inside.slice(0, 5).map(miniAvatar).join("")}${inside.length > 5 ? `<span class="more">+${inside.length - 5}</span>` : ""}</span>`
    : `<span class="step">Step inside →</span>`;
  return `<button class="office-button" data-action="office" title="See everyone in the rooms, walk around and hang out" aria-label="${esc(
    names ? `Virtual Office, with ${names} in the rooms` : "Virtual Office",
  )}"><b>Virtual Office</b>${people}</button>`;
}

/** One always-open voice room, as a tile: who's inside, click to drop in. */
function roomTile(n: number) {
  const inside = teammatesIn(n);
  const mine = S.call?.number === n;
  const busy = mine || inside.length > 0;
  const names = inside.map((t) => firstName(t.name)).join(", ");
  const help = mine ? `You're in ${roomName(n)}` : inside.length ? `Join ${names} in ${roomName(n)}` : `Join ${roomName(n)}`;
  const people = inside.length
    ? `<div class="faces">${inside.slice(0, 3).map(miniAvatar).join("")}${
        inside.length > 3 ? `<span class="more">+${inside.length - 3}</span>` : ""
      }</div>`
    : mine
      ? `<div class="empty">Just you</div>`
      : `<div class="empty"><span class="idle">Empty</span><span class="go">Join</span></div>`;
  return `<button class="tile${busy ? " busy" : ""}${mine ? " mine" : ""}" ${
    mine ? "" : `data-action="join" data-room="${n}"`
  } title="${esc(help)}">
    <div class="tile-name">${SPEAKER_ICON}${roomName(n)}</div>${people}</button>`;
}

/** Me, at the top of the team: photo, name and what I'm doing. Click to change the photo. */
function meRow(me: Teammate) {
  let status = S.doNotDisturb ? "Do Not Disturb" : "Online";
  if (S.call) status = S.call.connecting ? `Joining ${roomName(S.call.number)}…` : `In ${roomName(S.call.number)}`;
  return `<div class="row clickable" data-action="choose-photo" title="Click to ${me.avatarPath ? "change" : "add"} your photo">
    ${avatar(me)}
    <div class="text"><div class="title">${esc(me.name)} <span class="you-tag">You</span></div><div class="sub${S.call ? " active" : ""}">${esc(status)}</div></div>
    ${handBadge(me.id)}
  </div>`;
}

function teammateRow(t: Teammate) {
  const online = isOnline(t);
  const theirRoom = roomOf(t);
  const joinable = theirRoom !== undefined && theirRoom !== S.call?.number ? theirRoom : undefined;
  const sharing = S.sharingUsers.has(t.id);
  const callingTo = S.ringing.get(t.id);

  let status = online ? "Online" : "Offline";
  if (theirRoom !== undefined) status = `In ${roomName(theirRoom)}`;
  if (isInMyRoom(t)) {
    const place = handPosition(t.id);
    status = S.speaking.has(t.id)
      ? "Speaking…"
      : place === undefined
        ? "In the room with you"
        : place === 1
          ? "Hand raised · next to talk"
          : `Hand raised · ${ordinal(place)} in line`;
  }
  if (callingTo !== undefined) status = `Calling to ${roomName(callingTo)}…`;
  if (sharing) status = "Sharing their screen · click to view";

  let buttons = "";
  if (joinable !== undefined) buttons += `<button class="join" data-action="join" data-room="${joinable}">Join</button>`;
  if (online && !isInMyRoom(t)) {
    buttons +=
      callingTo !== undefined
        ? `<button class="round red" data-action="stop-calling" data-id="${t.id}" title="Stop calling ${esc(t.name)}">✕</button>`
        : `<button class="round" data-action="bell" data-id="${t.id}" title="Call ${esc(t.name)} to a room">🔔</button>`;
  }
  const clickable = sharing || joinable !== undefined;
  return `<div class="row ${clickable ? "clickable" : ""} ${online ? "" : "offline"}" data-action="${
    sharing ? "view" : joinable !== undefined ? "join" : ""
  }" data-id="${t.id}" ${joinable !== undefined ? `data-room="${joinable}"` : ""}>
    ${avatar(t, isInMyRoom(t) && S.speaking.has(t.id))}
    <div class="text"><div class="title">${esc(t.name)}</div><div class="sub${sharing || theirRoom !== undefined ? " active" : ""}">${esc(status)}</div></div>
    ${isInMyRoom(t) ? handBadge(t.id) : ""}
    ${buttons}
  </div>`;
}

function renderTeam() {
  const dyn = document.getElementById("dyn");
  if (!dyn) return;
  const sorted = [...S.teammates].sort((a, b) =>
    isOnline(a) !== isOnline(b) ? (isOnline(a) ? -1 : 1) : a.name.localeCompare(b.name),
  );
  const online = 1 + S.teammates.filter(isOnline).length;

  let html = "";
  if (S.incoming) {
    html += `<div class="bar ring">
      <div class="text"><div class="title">${esc(S.incoming.fromName)}</div>
        <div class="sub">is calling you to ${roomName(S.incoming.roomNumber)}</div></div>
      <button class="round red" data-action="decline" title="Decline">✕</button>
      <button class="round green" data-action="accept" title="Accept">📞</button>
    </div>`;
  }
  html += `<div class="section">Rooms</div>`;
  if (S.call) html += callBar(S.call);
  html += `<div class="tiles">${ROOMS.map(roomTile).join("")}</div>`;
  html += officeButton();
  html += `<div class="section">Team <span>· ${online} online</span></div>`;
  if (S.notice) html += `<div class="notice">${esc(S.notice)}</div>`;
  if (S.me) html += meRow(S.me);
  html += sorted.map(teammateRow).join("");
  if (S.error) html += `<div class="error">${esc(S.error)}</div>`;
  dyn.innerHTML = html;
  placeBanner(dyn.querySelector(".office-button"));
}

// ---------------------------------------------------------------- menus

let menuEl: HTMLDivElement | undefined;

function closeMenu() {
  if (menuEl?.querySelector(".ringtones")) stopPreview();
  menuEl?.remove();
  menuEl = undefined;
}

function openMenu(anchor: HTMLElement, items: string) {
  closeMenu();
  const menu = document.createElement("div");
  menu.className = "menu";
  menu.innerHTML = items;
  document.body.appendChild(menu);
  const box = anchor.getBoundingClientRect();
  const width = menu.offsetWidth;
  menu.style.left = `${Math.max(6, Math.min(box.left, window.innerWidth - width - 6))}px`;
  menu.style.top = `${box.bottom + 4}px`;
  menuEl = menu;
  // Make sure the window is tall enough to show the whole menu.
  const needed = box.bottom + 4 + menu.offsetHeight + 8;
  if (needed > window.innerHeight) void invoke("set_panel_height", { height: needed });
}

/** Plays a sound for me and everyone in my room; without one, stops it. */
function playToRoom(id?: string) {
  if (id) playClip(id); else stopClip();
  if (room && S.call) void room.localParticipant.publishData(new TextEncoder().encode(id ?? "stop"), { reliable: true, topic: "soundboard" });
}

/** The soundboard grid: click a sound to play it (for the whole room when in one). */
function soundboardMenu(anchor: HTMLElement) {
  openMenu(anchor, soundboardCard(S.call?.number));
  menuEl!.classList.add("soundboard");
}

function toggleFavouriteSound(id: string) {
  toggleFavourite(id);
  // Redraw just the grid, keeping the scroll position.
  const grid = menuEl?.querySelector<HTMLElement>(".sb-grid");
  if (grid) redrawSoundboard(grid);
}

/** Settings → Ringtone: every sound, with a preview when you point at one. */
function ringtoneMenu(scrollTop = 0) {
  const gear = panelEl.querySelector<HTMLElement>(".gear");
  if (!gear) return;
  const current = ringtone.get().id;
  const row = (r: Ringtone) =>
    `<button data-action="ringtone" data-id="${esc(r.id)}">${current === r.id ? "✓ " : " "}${esc(r.title)}</button>`;
  openMenu(
    gear,
    `<div class="label">Point at a sound to hear it. Click to choose it.</div>
     <div class="ringtones">
       ${CLIPS.length ? `<div class="label">Sounds</div>${CLIPS.map(row).join("")}` : ""}
       <div class="label">Tones</div>${TONE_CHOICES.map(row).join("")}
     </div>`,
  );
  const list = menuEl!.querySelector<HTMLElement>(".ringtones")!;
  list.scrollTop = scrollTop;
  for (const button of list.querySelectorAll<HTMLElement>("button[data-id]")) {
    button.addEventListener("mouseenter", () => previewRingtone(button.dataset.id!));
    button.addEventListener("mouseleave", stopPreview);
  }
}

function gearMenu(anchor: HTMLElement) {
  const check = (on: boolean) => (on ? "✓ " : " ");
  openMenu(
    anchor,
    `<div class="label">You: ${esc(S.me?.name ?? "")}</div>
     <button data-action="change-name">Change Name…</button>
     <button data-action="choose-photo">${S.me?.avatarPath ? "Change Photo…" : "Add Photo…"}</button>
     ${S.me?.avatarPath ? '<button data-action="remove-photo">Remove Photo</button>' : ""}<hr />
     <button data-action="keep-ink">${check(keepInk.get())}Keep Drawings Until Cleared</button>
     <button data-action="sounds">${check(sounds.enabled())}Sounds</button>
     <button data-action="ringtone-list">Ringtone: ${esc(ringtone.get().title)}…</button>
     <div class="label">App Style</div>
     <button data-action="style-tray">${check(!windowStyle())}Tray Panel</button>
     <button data-action="style-window">${check(windowStyle())}Window and Taskbar</button><hr />
     <button data-action="copy-code">Invite Teammates: Copy Code (${S.teamCode ? esc(S.teamCode) : "…"})</button>
     <button data-action="new-code">New Team Code</button>
     <button data-action="leave-team">Leave Team</button><hr />
     ${
       update.available
         ? `<button data-action="update" ${updateWorking() ? "disabled" : ""}>Update to ${esc(update.available.version)}</button>`
         : `<button data-action="check-update" ${updateBusy() ? "disabled" : ""}>Check for Updates</button>`
     }
     <button data-action="auto-update">${check(autoUpdate.get())}Update Automatically</button>
     <div class="label">Version ${esc(update.current)}</div><hr />
     <button data-action="quit">Quit Just Show Up!</button>`,
  );
}

function bellMenu(anchor: HTMLElement, t: Teammate) {
  openMenu(
    anchor,
    ROOMS.map(
      (n) =>
        `<button data-action="call" data-id="${t.id}" data-room="${n}" ${roomOf(t) === n ? "disabled" : ""}>Call to ${roomName(n)}</button>`,
    ).join(""),
  );
}

// ---------------------------------------------------------------- clicks

document.addEventListener("click", (event) => {
  const target = (event.target as HTMLElement).closest<HTMLElement>("[data-action]");
  const inMenu = !!(event.target as HTMLElement).closest(".menu");
  if (!inMenu && !["gear", "bell", "soundboard"].includes(target?.dataset.action ?? "")) closeMenu();
  if (!target || !target.dataset.action) return;
  event.stopPropagation();
  const id = target.dataset.id;
  const n = Number(target.dataset.room);
  const teammate = id ? S.teammates.find((t) => t.id === id) : undefined;
  if (inMenu && !["sb", "sb-stop", "sb-fav"].includes(target.dataset.action ?? "")) closeMenu();

  switch (target.dataset.action) {
    case "gear":
      return menuEl ? closeMenu() : gearMenu(target);
    case "bell":
      return teammate && bellMenu(target, teammate);
    case "call":
      return teammate && ring(teammate, n);
    case "stop-calling":
      return teammate && stopCalling(teammate);
    case "join":
      return joinRoom(n);
    case "view":
      return id && openViewer(id);
    case "accept":
      return acceptRing();
    case "decline":
      return declineRing();
    case "mute":
      return void toggleMute();
    case "share":
      return void (S.sharing ? stopSharing() : startSharing());
    case "draw":
      return toggleDrawMode();
    case "clear":
      return S.me && sendInk({ k: "clear", b: S.me.id });
    case "hand":
      return toggleHand();
    case "leave":
      return leaveRoom();
    case "copy-code":
      if (S.teamCode) void navigator.clipboard.writeText(S.teamCode);
      S.notice = "Team code copied. Send it to a teammate.";
      setTimeout(() => {
        if (S.notice === "Team code copied. Send it to a teammate.") { S.notice = undefined; render(); }
      }, 3000);
      return render();
    case "new-code":
      return void run((c) => c.rpc("regenerate_team_code"));
    case "leave-team":
      return S.me && void run((c) => c.rpc("remove_from_team", { member: S.me!.id }));
    case "choose-photo":
      closeMenu();
      return choosePhoto();
    case "remove-photo":
      closeMenu();
      return void removePhoto();
    case "change-name":
      return setEditingName(true);
    case "save-name":
      return void saveName();
    case "cancel-name":
      return setEditingName(false);
    case "dnd":
      S.doNotDisturb = !S.doNotDisturb;
      localStorage.setItem("dnd", S.doNotDisturb ? "1" : "0");
      return render();
    case "soundboard":
      return menuEl?.classList.contains("soundboard") ? closeMenu() : soundboardMenu(target);
    case "sb-fav":
      return id && toggleFavouriteSound(id);
    case "sb":
      return playToRoom(id!);
    case "sb-stop":
      return playToRoom();
    case "office":
      closeMenu();
      return void invoke("open_office", { focus: true });
    case "ringtone-list":
      return ringtoneMenu();
    case "ringtone": {
      const list = menuEl?.querySelector(".ringtones");
      const scroll = list?.scrollTop ?? 0;
      ringtone.set(id!);
      ringtoneMenu(scroll);
      return;
    }
    case "style-tray":
    case "style-window":
      setWindowStyle(target.dataset.action === "style-window");
      closeMenu();
      return;
    case "sounds":
      sounds.setEnabled(!sounds.enabled());
      closeMenu();
      return;
    case "keep-ink":
      keepInk.set(!keepInk.get());
      return renderViewerControls();
    case "auto-update":
      autoUpdate.set(!autoUpdate.get());
      closeMenu();
      return;
    case "check-update":
      closeMenu();
      return void checkForUpdate(true);
    case "update":
      closeMenu();
      return void updateNow();
    case "quit":
      return void invoke("quit");
    case "w-show-join":
      (document.getElementById("w-code") as HTMLInputElement).hidden = false;
      document.getElementById("w-code")!.focus();
      S.error = undefined;
      return render();
    case "w-back":
      (document.getElementById("w-code") as HTMLInputElement).hidden = true;
      S.error = undefined;
      return render();
    case "w-join":
      return void joinFromWelcome();
    case "w-start": {
      const name = (document.getElementById("w-name") as HTMLInputElement).value.trim();
      return void onboard((c) => c.rpc("create_team", { my_name: name }));
    }
  }
});

document.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && menuEl) closeMenu();
});

// Refresh the list each time the panel opens (new or removed teammates).
void listen("panel-shown", () => {
  if (S.phase === "team") void reloadTeam();
});

// The panel is a hidden page most of the time. WebView2 freezes hidden pages after a
// few minutes, which pauses everything that arrives over the room's data channel:
// teammates' drawings (so they never reached my overlay while I shared my screen)
// and soundboard clips. Voice kept working, which hid the problem. A page that holds
// a Web Lock is never frozen, so hold one for as long as the app runs.
void navigator.locks?.request("just-show-up-stay-awake", () => new Promise<never>(() => {}));

// After sleep or a network change the team channel's connection can be dead without
// the app knowing, so calls and presence stop arriving. Reconnect then. Sleep shows
// up as a long gap between ticks of a timer (a hidden page's timers can run up to a
// minute late, so only a much longer gap counts).
let reconnecting = false;
async function reconnectPresence() {
  if (!channel || !sb || reconnecting) return;
  reconnecting = true;
  try {
    await new Promise((r) => setTimeout(r, 2_000)); // let the network come up
    if (!channel) return;
    await leavePresence();
    sb.realtime.disconnect();
    await new Promise((r) => setTimeout(r, 1_000));
    await joinPresence();
    render();
  } finally {
    reconnecting = false;
  }
}
window.addEventListener("online", () => void reconnectPresence());
let lastTick = Date.now();
setInterval(() => {
  const now = Date.now();
  if (now - lastTick > 150_000) void reconnectPresence();
  lastTick = now;
}, 15_000);

// App style (Settings → App Style): the small panel by the tray icon, or a normal
// window on the taskbar.
const STYLE_KEY = "appStyle";
function windowStyle() {
  return localStorage.getItem(STYLE_KEY) === "window";
}
function setWindowStyle(on: boolean) {
  localStorage.setItem(STYLE_KEY, on ? "window" : "tray");
  void invoke("set_app_style", { windowStyle: on, show: on });
}
// Window style opens the window at launch; the tray style stays hidden until clicked.
void invoke("set_app_style", { windowStyle: windowStyle(), show: windowStyle() });

// Just updated because I asked: open the panel and say so. `start` goes back to the room.
if (justUpdated) {
  void invoke("show_panel");
  void getVersion().then((v) => update.onChange(`Updated to version ${v}.`));
}

void start();

// Updates: check now and every few hours; a green dot on the update button when one is ready.
update.onChange = (message) => {
  if (message !== undefined) S.notice = message || undefined;
  render();
  // Messages don't stay for ever, but the download's does until it's done.
  if (message && !message.startsWith("Downloading")) {
    setTimeout(() => {
      if (S.notice === message) { S.notice = undefined; render(); }
    }, 8_000);
  }
};
update.beforeRestart = prepareForUpdate;
update.onFailed = () => {
  afterUpdate = takeAfterUpdate();
  returnAfterUpdate();
};
// With Update Automatically on, a waiting update installs once I'm out of rooms and calls.
const idleForUpdate = () => !S.call && !S.incoming && !S.sharing;
void checkForUpdate(false).then(() => installIfIdle(idleForUpdate));
setInterval(() => void checkForUpdate(false), 4 * 60 * 60 * 1000);
setInterval(() => void installIfIdle(idleForUpdate), 60 * 1000);
