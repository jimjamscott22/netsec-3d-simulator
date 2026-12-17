# M4 remote access playtest

December 16, 2026. Tested `524b3e9` (task 4.4) plus the mission and fixes in the
commit that adds this file. The checklist is `docs/playtest/m4_remote_access.md`.

Linux container, Godot 4.7.2, Compatibility renderer at 1280×720, Xvfb and Mesa
llvmpipe (software OpenGL, no GPU). A temporary driver script, kept outside the
repository, loaded the mission into the real game scene, read the cable
sockets' positions, and typed every command through the terminal's
`submit_line` (the same path as Enter). It did not walk the player or use the
crosshair: those paths are unchanged since the M3 run. The run used a scratch
data folder. The mission's rules are covered by
`tests/scenario/test_m4_remote_access.gd` (9 tests).

| Checklist section | Result | Evidence |
|---|---|---|
| Flow | Passed after fixes | The menu listed four missions, Remote Hands last and Locked on a fresh save; the rows and buttons fit at 1280×720. The briefing showed. The HUD showed three objectives and "H hint · Tab objectives". The debrief overran the screen (finding 2). |
| Room | Passed | R2's ports sit in rack B and PC-B's on desk 2, both cabled; a view from the room's middle shows the R1–R2 cable between the racks and PC-B's cable to R2. |
| Routing | Passed | PC-A's ping timed out at the start. After `ip route 172.16.20.0 255.255.255.0 10.0.0.2` on R1, `show ip route` listed `S 172.16.20.0 [1/0] via 10.0.0.2` beside the connected and local routes. After R2's setup the ping got four replies with TTL 126. Only-R1's-route failing at R2, and default routes passing, are tests. |
| SSH from PC-A | Passed | Before setup, `ssh -l netadmin 172.16.20.1` said "Connection timed out". After R2's setup, the password prompt hid the secret, PC-A got `BRANCH>`, and `exit` printed "Connection to 172.16.20.1 closed." and returned to `C:\>`. All three objectives ticked. The order of SSH hints is a test. |
| Fairness and shortcuts | Passed | Tests: SSH set up on R1 does not count, PC-B's gateway moved onto R1 breaks the ping, R1 named BRANCH does not count, and a /32 for 172.16.20.1 on R1 with SSH set up there does not count either (the objective's `to_device` is R2; found by code review after the run). Hosts and cables are locked and there are no spare cables. |
| Performance | Smoke measurement only | `tools/perf/perf_run.gd`: the whole-room views draw 174 calls and 13,300 triangles (the most of any mission, well inside the budget) at 34–44 FPS in software. See `docs/perf.md`. |
| New-player run | Open | The run used the known solution. |

## Findings

| # | Area | What happened | Severity |
|---|---|---|---|
| 1 | HUD | The SSH objective's text already named the address, so its detail repeated it: "… to BRANCH (172.16.20.1) (172.16.20.1 does not answer)". **Resolution: fixed.** The description is now "netadmin can SSH from PC-A to BRANCH". | Low |
| 2 | Debrief card | The card has no scroll bar of its own, and at 1280×720 two debriefs pushed Continue off the bottom of the screen: M4's long text, and M3's (799 px tall: its diffs and two rows of OWASP links), which the M3 run missed because its driver closed the card with Enter. **Resolution: fixed.** M4's debrief is shorter; the card shrinks its scrolling report block (down to 100 px) until the card fits 720 px; test `test_every_briefing_and_debrief_fits_a_720p_screen` checks every mission's briefing and debrief and failed on M3 before the fix. | High |
| 3 | CLI | Over SSH, `show ip interface brief` at `BRANCH>` is refused: `show` is a privileged-mode command here, but IOS allows many `show` commands in user EXEC. Without an enable secret on BRANCH the player can't run any `show` over SSH. **Resolution: parked** in the plan; the debrief and hints don't ask for it. | Low |
| 4 | Performance | Only software rendering was available. **Resolution: recorded** as a smoke measurement; the real check is R.2 on the target spec. | Low |

## Still open for a human

This run was scripted under Xvfb with software rendering and did not move the
player, so these are unverified: walking to rack B and desk 2, the crosshair on
R2's console and PC-B's screen, typing feel, frame rate on the lowest-spec
machine, whether the hints are enough to find the route back and each SSH piece
without the answer, and the new-player run. Task 4.5 stays unticked until they
are done.
