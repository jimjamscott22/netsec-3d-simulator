# M6 rogue DHCP playtest

December 28, 2026. Tested `main` after task 6.4 plus the mission and fixes in
the commit that adds this file. The checklist is `docs/playtest/m6_rogue_dhcp.md`.

Linux container, Godot 4.7.2, Compatibility renderer at 1280×720, Xvfb and Mesa
llvmpipe (software OpenGL, no GPU). `tools/playtest/drive_mission.gd` replayed
`tools/playtest/m6_rogue_dhcp.txt` through the terminal in the real game scene,
with a scratch data folder. It did not walk the player or use the crosshair.
The mission's rules are covered by `tests/scenario/test_m6_rogue_dhcp.gd`.

| Checklist section | Result | Evidence |
|---|---|---|
| Flow | Passed after fixes | Both cards fit 1280×720 (finding 1). The HUD gave the answer away (finding 2). The menu needed a change for a sixth row (finding 3). |
| Room | Passed | Seen in the whole-room views: three devices per rack, both PCs, one cable between the racks. |
| Finding the fault | Passed | PC-A showed 192.168.1.100 from 192.168.1.1 and could not reach INTRA; release and renew brought the same address back; R1 listed no bindings; HOME asked for a password. |
| The fix | Passed | Untrusted, the renew timed out ("a switch drops R1's offers"). With Gi0/1 trusted and a renew, PC-A got 192.168.10.21, reached INTRA and PRINT, and appeared in the snooping binding table. After PC-B renewed, all six objectives passed. |
| Fairness and shortcuts | Passed | Every row of the design's shortcut table is a test. |
| Performance | Smoke measurement only | 252 draw calls and 15,328 triangles in the whole-room views, the most of any mission; the budget is 300. See `docs/perf.md`. |
| New-player run | Open | The run used the known solution. |

## Findings

| # | Area | What happened | Severity |
|---|---|---|---|
| 1 | Debrief card | The first text was 759 px tall. **Resolution: fixed** by shortening it. | Medium |
| 2 | HUD | At the start each lease line read "192.168.1.1 answers first, not R1", which is the diagnosis the ticket asks for. **Resolution: fixed.** It reads "a renew now would not get it from R1"; the H hint still points to `ipconfig /all`. | Medium |
| 3 | Menu | Six rows no longer fit at 1280×720, so the list scrolls. The menu always focused mission 1, which left mission 6 below the fold for the player about to start it. **Resolution: fixed.** It opens on the next mission to play. | Medium |

## Still open for a human

Walking to rack B and following the cable, the crosshair, typing feel, frame
rate on the lowest-spec machine, and the new-player run. Task 6.5 stays unticked
until they are done.
