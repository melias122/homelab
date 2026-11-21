// Detached inputs, so a tap doesn't move the blind before we know what it is:
//   hold          moves after TAP_MS while held (fine slat steps)
//   hold HOLD_MS+ keeps going to the end after release
//   double tap    to the end in that direction
//   any press while moving stops it
// Detached is only on while this script runs: it switches the inputs over at
// start, and on any error (or an event it doesn't understand) it switches them
// back to native dual mode and stops. zaluzia-strazca.js does the same if this
// script isn't running at all.

// Shorter press = tap, longer = hold. Measured taps are 120-200 ms; every
// hold waits this long, so keep it tight.
let TAP_MS = 200;
// The second press of a double tap may be longer: nothing moves meanwhile.
let SECOND_TAP_MS = 400;
let GAP_MS = 500; // longest pause between the two taps
let HOLD_MS = 2000;

// Same mapping the firmware uses in dual mode: input 0 opens unless swapped.
let swap = Shelly.getComponentConfig("cover:0").swap_inputs;
let pressedAt = [null, null];
let holdTimer = [null, null];
let moving = [false, false]; // started by this input's hold
let ignore = [false, false]; // press that stopped a run: its release does nothing
let tapEnd = [null, null];

function method(id) {
  return (id === 0) !== swap ? "Cover.Open" : "Cover.Close";
}

function fallback(why) {
  print("fallback to dual: " + why);
  Shelly.call("Cover.SetConfig", { id: 0, config: { in_mode: "dual" } }, function () {
    Shelly.call("Script.Stop", { id: Shelly.getCurrentScriptId() });
  });
}

function press(id, now) {
  let st = Shelly.getComponentStatus("cover:0").state;
  if (st === "opening" || st === "closing") {
    Shelly.call("Cover.Stop", { id: 0 });
    ignore[id] = true;
    tapEnd[id] = null;
    return;
  }
  pressedAt[id] = now;
  let second = tapEnd[id] !== null && now - tapEnd[id] <= GAP_MS;
  holdTimer[id] = Timer.set(second ? SECOND_TAP_MS : TAP_MS, false, function () {
    holdTimer[id] = null;
    moving[id] = true;
    Shelly.call(method(id), { id: 0 });
  });
}

function release(id, now) {
  if (ignore[id]) {
    ignore[id] = false;
    return;
  }
  if (pressedAt[id] === null) return;
  let held = now - pressedAt[id];
  pressedAt[id] = null;
  if (holdTimer[id] !== null) {
    Timer.clear(holdTimer[id]);
    holdTimer[id] = null;
  }
  if (moving[id]) {
    moving[id] = false;
    tapEnd[id] = null;
    // Cover.Open/Close runs to the end by itself; a short hold stops here.
    if (held < HOLD_MS) Shelly.call("Cover.Stop", { id: 0 });
    return;
  }
  if (tapEnd[id] !== null && now - tapEnd[id] - held <= GAP_MS) {
    tapEnd[id] = null;
    Shelly.call(method(id), { id: 0 });
  } else {
    tapEnd[id] = now;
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
