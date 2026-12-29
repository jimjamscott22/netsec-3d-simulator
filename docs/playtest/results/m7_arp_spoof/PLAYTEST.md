# M7 ARP spoofing playtest

December 29, 2026. Tested `claude/laughing-pascal-slrfj6` with the mission. The
checklist is `docs/playtest/m7_arp_spoof.md`.

Linux container, Godot 4.7.2, Compatibility renderer at 1280×720, Xvfb and Mesa
llvmpipe (software OpenGL, no GPU). `tools/playtest/drive_mission.gd` replayed
`tools/playtest/m7_arp_spoof.txt` through the terminal in the real game scene,
with a scratch data folder. It did not walk the player or use the crosshair.
The mission's rules are covered by `tests/scenario/test_m7_arp_spoof.gd`.

| Checklist section | Result | Evidence |
|---|---|---|
| Flow | Passed after a fix | Both cards and the HUD with 12 objectives fit 1280×720 (finding 1). |
| Finding the fault | Passed | Both pings worked while `arp -a` on PC-A showed one MAC for 192.168.10.1, .21 and .23. |
| The fix | Passed | Untrusted, all ARP was dropped. With Gi0/1 trusted only PRINT stayed blocked and was in the inspection log; the access list finished all 12 objectives. |
| Fairness and shortcuts | Passed | Every row of the design's shortcut table is a test, plus finding 2. |
| Performance | Smoke measurement only | 249 draw calls in the whole-room views; the budget is 300. See `docs/perf.md`. |
| New-player run | Open | The run used the known solution. |

## Findings

| # | Area | What happened | Severity |
|---|---|---|---|
| 1 | Debrief card | The first text made the card 834 px tall. **Resolution: fixed** by shortening it. | Medium |
| 2 | Shortcut | Moving every port to VLAN 20 and listing the PCs in an access list finished the mission, leaving DHCP snooping on an empty VLAN. **Resolution: fixed** with the objective "Reception stays in VLAN 10". | High |
| 3 | Shortcut (review) | Making every port a trunk left `access_vlan` at 10 and finished the mission in VLAN 1. **Resolution: fixed**; the objective checks the port's mode too. | High |
| 4 | Shortcut (review) | Moving DHCP snooping's trust to Fa0/5 still finished the mission. **Resolution: fixed** with a trusted-ports objective. | High |

## Still open for a human

The crosshair, typing feel, frame rate on the lowest-spec machine, and the
new-player run. Task 7.4 stays unticked until they are done.
