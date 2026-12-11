-- Prevent WirePlumber from suspending the ES8316/acp3x-es83xx playback node
-- after idle timeout, which powers down the charge pump / amplifier GPIOs
-- and causes a loud pop ~3-5 seconds after playback stops.
table.insert(alsa_monitor.rules, {
  matches = {
    {
      { "node.name", "matches", "alsa_output.*acp3x-es83xx*" },
    },
  },
  apply_properties = {
    ["session.suspend-timeout-seconds"] = 0,
  },
})
