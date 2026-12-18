# M5 NAT and ACL playtest

December 18, 2026. Tested `main` after task 5.4 plus the mission and fixes in
the commit that adds this file. The checklist is `docs/playtest/m5_nat_acl.md`.

Linux container, Godot 4.7.2, Compatibility renderer at 1280×720, Xvfb and Mesa
llvmpipe (software OpenGL, no GPU). A temporary driver script, kept outside the
repository, loaded the mission into the real game scene, read the cable
sockets' positions, and typed every command through the terminal's
`submit_line` (the same path as Enter). It did not walk the player or use the
crosshair: those paths are unchanged since the M3 run. The run used a scratch
data folder. The mission's rules are covered by
`tests/scenario/test_m5_nat_acl.gd` (15 tests).

| Checklist section | Result | Evidence |
|---|---|---|
| Flow | Passed after fixes | The menu listed five missions, Front Door last and Locked on a fresh save; the rows and buttons fit at 1280×720 (finding 4). The briefing showed. The HUD showed three objectives and "H hint · Tab objectives"; the guest line's detail at the start read as blame (finding 1). The debrief ran 14 px past the screen (finding 3). |
| Room | Passed | ISP and WEB's ports sit in rack B, PC-A's on desk 1 and PC-B's on desk 2; a view from the room's middle shows the R1–ISP cable between the racks. |
| NAT | Passed | PC-A's ping to 198.51.100.10 timed out at the start. After `ip nat inside` on Gi0/0, `ip nat outside` on Gi0/1 and `ip nat inside source static 192.168.10.10 203.0.113.10`, `show ip nat translations` listed `--- 203.0.113.10 192.168.10.10 --- ---` and both ping objectives ticked. Half a NAT setup failing, and the messages for clashing mappings, are tests. |
| Access list | Passed | After `access-list 10 deny host 192.168.10.50`, `access-list 10 permit any` and `ip access-group 10 in` on Gi0/0 (a fresh console session starts in user mode, so `enable` first), PC-B's ping timed out and all three objectives ticked. The implicit deny cutting PC-A off, and the list outbound on Gi0/1 also working, are tests. |
| Fairness and shortcuts | Passed after a fix | Tests: shutting a port is not a block, denying the whole LAN fails the staff objectives, a route back on ISP does not replace NAT, a /32 for 203.0.113.10 on R1 does not count, mapping the guest too still needs the list, an access list on ISP does not count, and ISP can't be configured without its secret, so NAT there is out of reach (finding 2). Hosts and cables are locked and there are no spare cables. |
| Performance | Smoke measurement only | `tools/perf/perf_run.gd`: the whole-room views draw 183 calls and 13,724 triangles (the most of any mission, well inside the budget) at 42–43 FPS in software. See `docs/perf.md`. |
| New-player run | Open | The run used the known solution. |

## Findings

| # | Area | What happened | Severity |
|---|---|---|---|
| 1 | HUD | At the start the guest is already unreachable (the provider has no route back), so the `no_ping` objective read "(unreachable, but for the wrong reason)" before the player had done anything. **Resolution: fixed.** The detail now reads "unreachable for another reason". | Low |
| 2 | Shortcut | ISP is a router with an open console, so an access list there blocked the guest with `ACL_DENIED` and passed the objective, though the ticket asks for the block on R1. Code review on the PR then found a bigger one: a route back plus the static mapping on ISP passed all three objectives with no NAT on R1. **Resolution: fixed.** ISP starts with an enable secret the player doesn't have (the briefing says so), so nothing on ISP can be configured. As a second guard, `no_ping` has an optional `at`, the device where the drop must happen (from `PingResult.fail_at`); M5 sets it to R1, and a block elsewhere reads "blocked, but not at R1". Tests in `test_m5_nat_acl.gd`, `test_objectives_m5.gd` and `test_validator_m5.gd`. | High |
| 3 | Debrief card | The debrief was 734 px tall, so its title touched the top of a 720p screen; the full suite's `test_every_briefing_and_debrief_fits_a_720p_screen` caught it. **Resolution: fixed.** The debrief text is shorter (the order of NAT operations and the outbound-ACL aside are left to the hints and the plan). | Medium |
| 4 | Menu | Five missions fit at 1280×720 with about 30 px to spare and the list does not scroll; a sixth would push Quit off the screen. **Resolution: parked** in the plan for before M6. | Low |
| 5 | Terminal | A PC ping dropped by an ACL prints "Request timed out." where Windows prints "Destination net unreachable" from the router. Real enough for now and not needed by the hints. **Resolution: parked** in the plan. | Low |

## Still open for a human

This run was scripted under Xvfb with software rendering and did not move the
player, so these are unverified: walking to rack B and desk 2, the crosshair on
R1's console and the PC screens, typing feel, frame rate on the lowest-spec
machine, whether the hints are enough to find the inside/outside roles and the
implicit deny without the answer, and the new-player run. Task 5.5 stays
unticked until they are done.
