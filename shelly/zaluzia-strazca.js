// Watchdog for zaluzia-detached.js: with detached inputs and that script not
// running the wall buttons are dead, so put the inputs back to native dual
// mode. Kept trivial on purpose.

let MAIN = "zaluzia-detached";
let EVERY_MS = 5000;

Timer.set(EVERY_MS, true, function () {
  Shelly.call("Script.List", {}, function (res) {
    let running = false;
    if (res && res.scripts) {
      for (let i = 0; i < res.scripts.length; i++) {
        if (res.scripts[i].name === MAIN && res.scripts[i].running) running = true;
      }
    }
    if (running) return;
    if (Shelly.getComponentConfig("cover:0").in_mode !== "detached") return;
    print(MAIN + " not running, inputs back to dual");
    Shelly.call("Cover.SetConfig", { id: 0, config: { in_mode: "dual" } });
  });
});
