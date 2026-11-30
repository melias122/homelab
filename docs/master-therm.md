# Mastertherm AQ26I (water/water): well circuit

- Min well flow 0.77 kg/s ≈ 2.8 m³/h (Mastertherm support on mastertherm.cz/aquamaster-inverter-26l;
  no AQ26I datasheet found). No well in/out probes, so ΔT needs clamp thermometers. At min flow
  ΔT ≈ (heating_capacity − power_input) / 3.2 kW/K: ~1.6 K at ~5 kW from the well, ~3 K at ~10 kW.
- Flow proxy: evaporating temp (`A80`) at the lowest compressor step (25–32 rps). Source pump
  speed follows rps with `A56` as the floor. Grafana "Tepelné čerpadlo" → "Vyparovanie pri min.
  otáčkach ponorky" (~8 °C at well ~12 °C in 11/2026; the 7 °C line = −1 K). At the same rps,
  a drop means less flow: clogged filter or a throttled return.
- Hydraulics: 10" filter before the HP, LDPE 32 return to the injection well, outlet submerged.
  The falling return siphons: at min pump speed the filter reads ~0 bar and shows gas bubbles.
  Fix: a throttle valve on the return right after the HP holding 0.3–0.5 bar at the filter at min
  speed. If evaporating then drops, raise `A56` instead of reopening. A check valve doesn't help
  (its cracking pressure is far below the siphon). Applied 2026-11-30 ~12:00: return throttled with a ball valve ~half closed,
  filter ~0.5 bar at min speed; lowest-step evaporating unchanged (8.2–8.5 °C).
- Source pump speed = `A56 + (A58 − A56) · rps / 100` (`D439` = 0, compressor-speed control;
  `A58` = 100). `A56` went 50 → 55 on 2026-11-28 ~17:20 CET: lowest step (30 rps) 64.9 → 68.4 %,
  evaporating unchanged (~8.1 °C), so flow was already above the minimum at 50.

pCO variable labels and the Modbus map: [mastertherm-registers.md](../machines/server/mastertherm-registers.md).
