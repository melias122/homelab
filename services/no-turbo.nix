{
  # Sustained WAN traffic leaves little thermal headroom with Turbo Boost enabled.
  systemd.tmpfiles.rules = [
    "w /sys/devices/system/cpu/intel_pstate/no_turbo - - - - 1"
  ];
}
