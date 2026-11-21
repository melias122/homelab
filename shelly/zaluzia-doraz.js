// Inputs stay in switch mode, so the blind moves only while a button is held
// (fine slat steps). A double tap, or a hold of HOLD_MS or longer, sends the
// blind all the way in that direction. If this script isn't running the
// buttons still work, just without either.

let HOLD_MS = 2000;
let TAP_MS = 500; // longest press that still counts as a tap
let GAP_MS = 500; // longest pause between the two taps
// The command goes out once the native stop on release is reported, or it
// cancels ours: Gen4 stops within 100 ms, Gen2 (pracovna) only after ~250 ms.
// Fallback in case that stop is never reported.
let STOP_WAIT_MS = 2000;

let pressedAt = [null, null];
let tapEnd = [null, null]; // release time of a first tap
// Same mapping the firmware uses in dual mode: input 0 opens unless swapped.
let swap = Shelly.getComponentConfig("cover:0").swap_inputs;
let pending = null; // method to send after the release stop
let fallback = null;

function send() {
  if (fallback !== null) Timer.clear(fallback);
  fallback = null;
  let method = pending;
  pending = null;
  if (method !== null) Shelly.call(method, { id: 0 });
}

function runToEnd(id) {
  let st = Shelly.getComponentStatus("cover:0");
  // Not the last move: Gen2 taps are released before the motor starts.
  let open = (id === 0) !== swap;
  // Already at that end: nothing to do.
  if (st.state === (open ? "open" : "closed")) return;
  pending = open ? "Cover.Open" : "Cover.Close";
  // The release stop may already have been reported (Gen4) or still be coming.
  if (st.state === "stopped") send();
  else fallback = Timer.set(STOP_WAIT_MS, false, send);
}

Shelly.addStatusHandler(function (e) {
  if (e.component === "cover:0") {
    if (pending !== null && e.delta.state === "stopped") send();
    return;
  }
  if (e.component !== "input:0" && e.component !== "input:1") return;
  if (typeof e.delta.state !== "boolean") return;
  let id = e.component === "input:1" ? 1 : 0;
  let now = Shelly.getUptimeMs();
  if (e.delta.state) {
    pressedAt[id] = now;
    return;
  }
  if (pressedAt[id] === null) return;
  let held = now - pressedAt[id];
  let second = tapEnd[id] !== null && pressedAt[id] - tapEnd[id] <= GAP_MS;
  pressedAt[id] = null;
  tapEnd[id] = null;
  if (held >= HOLD_MS || (held <= TAP_MS && second)) runToEnd(id);
  else if (held <= TAP_MS) tapEnd[id] = now;
});
