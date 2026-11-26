// Detached inputs, the script decides what a press does.
// Blind at the bottom:
//   hold          turns the slats while held (up stops once fully open)
//   hold HOLD_MS+ raise/lower to the end
// Anywhere else:
//   hold          moves after TAP_MS while held
//   hold HOLD_MS+ keeps going to the end after release
// Both:
//   double tap    to the end in that direction
//   press while travelling stops it
// Detached is only on while this script runs: it switches the inputs over at
// start, and on any error (or an event it doesn't understand) it switches them
// back to native dual mode and stops. zaluzia-strazca.js does the same if this
// script isn't running at all.

// Shorter press = tap, longer = hold. Measured taps are 120-200 ms; away from
// the bottom every hold waits this long, so keep it tight.
let TAP_MS = 200;
let GAP_MS = 500; // longest pause between the two taps
let HOLD_MS = 2500;
// Turning the slats moves current_pos too (full turn ~4-5 %), so "at the
// bottom" is anything up to here.
let BOTTOM_POS = 5;
// Full slat turn plus the ~200 ms the Gen2 motor needs to start.
let SLAT_MS = Shelly.getComponentConfig("cover:0").slat.open_time * 1000 + 200;

// Same mapping the firmware uses in dual mode: input 0 opens unless swapped.
let swap = Shelly.getComponentConfig("cover:0").swap_inputs;
let pressedAt = [null, null];
let timer = [null, null];
let slatTimer = [null, null];
// What the current press is doing: "slat", "travel" (to the end, keeps going),
// "wait" (not a hold yet), "move" (moving while held), "ignore".
let mode = [null, null];
let tapEnd = [null, null]; // release time of a first tap

function isOpen(id) {
  return (id === 0) !== swap;
}

function travel(id) {
  Shelly.call(isOpen(id) ? "Cover.Open" : "Cover.Close", { id: 0 });
}

function fallback(why) {
  print("fallback to dual: " + why);
  Shelly.call("Cover.SetConfig", { id: 0, config: { in_mode: "dual" } }, function () {
    Shelly.call("Script.Stop", { id: Shelly.getCurrentScriptId() });
  });
}

function press(id, now) {
  let st = Shelly.getComponentStatus("cover:0");
  let second = tapEnd[id] !== null && now - tapEnd[id] <= GAP_MS;
  tapEnd[id] = null;
  if (second) {
    // The first tap may still be turning the slats: this overrides it.
    mode[id] = "ignore";
    travel(id);
    return;
  }
  // Closing at 0 is a slat release still running to the end stop (see
  // release()): a press there turns the slats, it doesn't just stop.
  let settling = st.state === "closing" && st.current_pos === 0;
  if ((st.state === "opening" || st.state === "closing") && !settling) {
    Shelly.call("Cover.Stop", { id: 0 });
    mode[id] = "ignore";
    return;
  }
  pressedAt[id] = now;
  if (st.current_pos <= BOTTOM_POS) {
    mode[id] = "slat";
    travel(id);
    // Down needs no stop: the bottom is closer than a full slat turn.
    if (isOpen(id)) {
      slatTimer[id] = Timer.set(SLAT_MS, false, function () {
        slatTimer[id] = null;
        Shelly.call("Cover.Stop", { id: 0 });
      });
    }
    timer[id] = Timer.set(HOLD_MS, false, function () {
      timer[id] = null;
      mode[id] = "travel";
      travel(id);
    });
  } else {
    mode[id] = "wait";
    timer[id] = Timer.set(TAP_MS, false, function () {
      timer[id] = null;
      mode[id] = "move";
      travel(id);
    });
  }
}

function release(id, now) {
  let m = mode[id];
  mode[id] = null;
  if (timer[id] !== null) {
    Timer.clear(timer[id]);
    timer[id] = null;
  }
  if (slatTimer[id] !== null) {
    Timer.clear(slatTimer[id]);
    slatTimer[id] = null;
  }
  if (m === null || m === "ignore" || m === "travel") return;
  let held = now - pressedAt[id];
  pressedAt[id] = null;
  if (m === "slat") {
    // Already at 0 going down: let it reach the end stop, or it stays
    // "stopped" instead of "closed" (HA shows it open).
    if (isOpen(id) || Shelly.getComponentStatus("cover:0").current_pos > 0) {
      Shelly.call("Cover.Stop", { id: 0 });
    }
    if (held <= TAP_MS) tapEnd[id] = now;
  } else if (m === "move") {
    // Cover.Open/Close runs to the end by itself; a short hold stops here.
    if (held < HOLD_MS) Shelly.call("Cover.Stop", { id: 0 });
  } else {
    tapEnd[id] = now; // "wait": released before anything moved
  }
}

Shelly.addStatusHandler(function (e) {
  try {
    if (e.component !== "input:0" && e.component !== "input:1") return;
    if (typeof e.delta.state !== "boolean") {
      // Input state changes are all we listen for: anything else on an input
      // means the event format changed under us.
      if (e.delta.state !== undefined) fallback("unexpected input event");
      return;
    }
    let id = e.component === "input:1" ? 1 : 0;
    let now = Shelly.getUptimeMs();
    if (e.delta.state) press(id, now);
    else release(id, now);
  } catch (err) {
    fallback(JSON.stringify(err));
  }
});

if (Shelly.getComponentConfig("cover:0").in_mode !== "detached") {
  Shelly.call("Cover.SetConfig", { id: 0, config: { in_mode: "detached" } });
}
