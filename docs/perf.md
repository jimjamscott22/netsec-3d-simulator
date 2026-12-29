# Performance (task R.2)

Budget from SPEC §2, for HD 4000-class hardware: 60 fps at 1280×720, 30 fps
minimum at 1920×1080, under 300 draw calls and 200k visible triangles in the
server room, under 1.5 GB RAM, and no real-time shadows by default.

`tools/perf/perf_run.gd` measures each mission in the real game scene. It
stands the player at six fixed viewpoints (including the two corners that see
the whole room), then opens each mission's heaviest screen. Per view it records
frame time (average and 99th percentile, v-sync off), draw calls, visible
triangles, objects, video memory and process memory. Draw calls, triangles,
objects and memory don't depend on the GPU, so they are measured here. Frame
rate does depend on the GPU, so it still has to be measured on the target machine.

```sh
godot --path . --resolution 1280x720  -s tools/perf/perf_run.gd
godot --path . --resolution 1920x1080 -s tools/perf/perf_run.gd
```

The table is printed and written to `user://perf.md`, or to `$PERF_OUT` if set.
Set `PERF_SHOTS=<folder>` to also save a screenshot of every view.

## Against the budget

Worst view of all three missions, December 12, 2026:

| Budget item | Limit | Measured | Status |
|---|---|---|---|
| Draw calls in the room | < 300 | 164 (M1, whole-room corner view) | Met |
| Visible triangles | < 200k | 12,650 | Met |
| RAM in use | < 1.5 GB | 505 MB resident at 1080p. This includes Mesa's software renderer, so it is an upper bound. | Met |
| Real-time shadows | off by default | One `DirectionalLight3D` with `shadow_enabled = false`, no other lights | Met |
| 60 fps at 1280×720 | target GPU | **Not measured.** No target hardware here; see the software-renderer figures below. | Open |
| 30 fps at 1920×1080 | target GPU | **Not measured.** | Open |

## Per mission on target hardware

To be filled in on an HD 4000-class machine with the two commands above. Use the
worst average fps of the room views, and the worst p99 frame time.

| Mission | 1280×720 fps (worst view) | 1920×1080 fps (worst view) | Worst p99 ms | Machine |
|---|---|---|---|---|
| m1_vlan_ping | | | | |
| m2_log_triage | | | | |
| m3_web_patch | | | | |
| m4_remote_access | | | | |
| m5_nat_acl | | | | |
| m6_rogue_dhcp | | | | |
| m7_arp_spoof | | | | |

## Change made in this pass

The terminal, code editor, log viewer and report form cover the whole screen
with a 97–98% opaque panel, but the room kept rendering behind them. The game
scene now sets `disable_3d` on the viewport while any of them is open
(`game/main.gd`, tested in `tests/game/test_main_world_rendering.gd`). There is
no visible difference. With software rendering at 1280×720:

| Screen | Before | After |
|---|---|---|
| Terminal, long scrollback (M1) | 21.4 ms, 98 draw calls | 6.9 ms, 11 draw calls |
| Log viewer, filtered (M2) | 25.3 ms, 82 draw calls | 10.0 ms, 53 draw calls |
| Code editor (M3) | 24.8 ms, 118 draw calls | 11.4 ms, 36 draw calls |

Most of a session is spent in these screens, so on a weak GPU this saves the
most power and heat.

## M4 (December 16, 2026)

`m4_remote_access` (task 4.5) adds a second router in rack B and a second PC,
so its whole-room views are the heaviest yet: 174 draw calls and 13,300
triangles, still far inside the budget. Its heaviest screen is the terminal,
already measured under M1, so it has room views only. Same machine as below,
1280×720:

| Mission | View | Avg ms | Avg fps | p99 ms | Draw calls | Triangles | Objects | Video MB | RAM MB |
|---|---|---|---|---|---|---|---|---|---|
| m4_remote_access | spawn, racks | 24.5 | 41 | 28.2 | 98 | 5742 | 232 | 56 | 514 |
| m4_remote_access | spawn, desks | 22.8 | 44 | 27.5 | 50 | 3320 | 184 | 56 | 514 |
| m4_remote_access | spawn, east | 26.3 | 38 | 30.9 | 69 | 7586 | 203 | 56 | 514 |
| m4_remote_access | east wall, whole room | 29.9 | 34 | 37.1 | 174 | 13300 | 308 | 56 | 514 |
| m4_remote_access | west wall, whole room | 28.0 | 36 | 32.6 | 174 | 13300 | 308 | 56 | 514 |
| m4_remote_access | at rack A | 22.7 | 44 | 26.1 | 13 | 1010 | 147 | 56 | 514 |

## M5 (December 18, 2026)

`m5_nat_acl` (task 5.5) puts a provider router and a web server in rack B and
two PCs on the desks, so its whole-room views are now the heaviest: 183 draw
calls and 13,724 triangles, still far inside the budget. Its heaviest screen is
the terminal, already measured under M1, so it has room views only. Same
machine as below, 1280×720:

| Mission | View | Avg ms | Avg fps | p99 ms | Draw calls | Triangles | Objects | Video MB | RAM MB |
|---|---|---|---|---|---|---|---|---|---|
| m5_nat_acl | spawn, racks | 20.7 | 48 | 23.5 | 100 | 6082 | 254 | 56 | 432 |
| m5_nat_acl | spawn, desks | 19.2 | 52 | 21.8 | 51 | 3648 | 205 | 56 | 432 |
| m5_nat_acl | spawn, east | 22.2 | 45 | 24.7 | 78 | 8010 | 232 | 56 | 432 |
| m5_nat_acl | east wall, whole room | 24.1 | 42 | 27.4 | 183 | 13724 | 337 | 56 | 442 |
| m5_nat_acl | west wall, whole room | 23.1 | 43 | 26.6 | 183 | 13724 | 337 | 56 | 442 |
| m5_nat_acl | at rack A | 18.0 | 56 | 20.6 | 13 | 1050 | 167 | 56 | 433 |

## M6 (December 28, 2026)

`m6_rogue_dhcp` (task 6.5) has three devices in each rack, two PCs and seven
cables, so its whole-room views are the heaviest so far: 252 draw calls against
the budget of 300, and 15,328 triangles. A mission with more devices or cables
than this should be measured before it is designed around. Room views only, as
its heaviest screen is the terminal. Software renderer, 1280×720. It was not
the same session as the M5 run, so compare the draw calls, not the frame rates:

| Mission | View | Avg ms | Avg fps | p99 ms | Draw calls | Triangles | Objects | Video MB | RAM MB |
|---|---|---|---|---|---|---|---|---|---|
| m6_rogue_dhcp | spawn, racks | 26.3 | 38 | 34.8 | 116 | 7050 | 354 | 58 | 423 |
| m6_rogue_dhcp | spawn, desks | 23.4 | 43 | 29.8 | 51 | 3816 | 289 | 58 | 428 |
| m6_rogue_dhcp | spawn, east | 27.4 | 36 | 31.9 | 138 | 9230 | 376 | 58 | 434 |
| m6_rogue_dhcp | east wall, whole room | 30.0 | 33 | 36.4 | 252 | 15328 | 490 | 58 | 442 |
| m6_rogue_dhcp | west wall, whole room | 29.6 | 34 | 35.8 | 252 | 15328 | 490 | 58 | 442 |
| m6_rogue_dhcp | at rack A | 20.7 | 48 | 25.6 | 13 | 1218 | 251 | 58 | 428 |

## M7 (December 29, 2026)

`m7_arp_spoof` (task 7.4) reuses M6's layout with a server model in the home
router's place: 249 draw calls and 15,546 triangles in the whole-room views.
Room views only. Software renderer, 1280×720, on a different machine session
from the M6 run, so compare the draw calls, not the frame rates:

| Mission | View | Avg ms | Avg fps | p99 ms | Draw calls | Triangles | Objects | Video MB | RAM MB |
|---|---|---|---|---|---|---|---|---|---|
| m7_arp_spoof | spawn, racks | 43.8 | 23 | 50.6 | 111 | 7244 | 552 | 58 | 433 |
| m7_arp_spoof | spawn, desks | 46.5 | 22 | 53.5 | 51 | 4222 | 492 | 58 | 433 |
| m7_arp_spoof | spawn, east | 52.1 | 19 | 61.2 | 135 | 9448 | 576 | 58 | 438 |
| m7_arp_spoof | east wall, whole room | 54.9 | 18 | 68.9 | 249 | 15546 | 690 | 58 | 445 |
| m7_arp_spoof | west wall, whole room | 53.7 | 19 | 65.3 | 249 | 15546 | 690 | 58 | 447 |
| m7_arp_spoof | at rack A | 41.8 | 24 | 47.4 | 13 | 1624 | 454 | 58 | 447 |

## Software-renderer baseline

Linux container, 4 cores of an Intel Xeon at 2.30 GHz, no GPU. Mesa llvmpipe
(OpenGL 3.3 in software) under Xvfb. These frame rates come from the CPU
standing in for a GPU and say nothing about HD 4000 performance. Standing in
front of a rack draws only 13 calls and about 1,200 triangles and still takes
about 20 ms, so the software renderer is limited by pixel fill, not by the
scene. They are kept as a baseline to catch regressions on the same machine.

The M1 terminal has three rows. "show run every frame" runs and prints a
`show running-config` on every sampled frame, so its frame time includes the
command and the transcript update; that output has no reveal delay. "Long
scrollback" is the same terminal left idle afterwards. "Ping reveal" is PC-A's
failing ping printing its timed-out lines one by one, restarted whenever it ends.
The before/after table above was measured on December 11, before the terminal
rows changed, so its "after" terminal figure is from the older run.

### 1280×720

| Mission | View | Avg ms | Avg fps | p99 ms | Draw calls | Triangles | Objects | Video MB | RAM MB |
|---|---|---|---|---|---|---|---|---|---|
| m1_vlan_ping | spawn, racks | 18.9 | 53 | 23.5 | 92 | 5684 | 309 | 56 | 430 |
| m1_vlan_ping | spawn, desks | 19.7 | 51 | 23.8 | 50 | 3486 | 267 | 56 | 430 |
| m1_vlan_ping | spawn, east | 20.2 | 50 | 24.1 | 56 | 6892 | 273 | 56 | 430 |
| m1_vlan_ping | east wall, whole room | 21.4 | 47 | 24.7 | 164 | 12650 | 381 | 56 | 438 |
| m1_vlan_ping | west wall, whole room | 20.6 | 49 | 25.1 | 164 | 12650 | 381 | 56 | 438 |
| m1_vlan_ping | at rack A | 17.6 | 57 | 19.3 | 13 | 1176 | 230 | 56 | 438 |
| m1_vlan_ping | terminal, show run every frame | 11.0 | 91 | 15.1 | 11 | 1130 | 483 | 57 | 501 |
| m1_vlan_ping | terminal, long scrollback | 7.8 | 128 | 10.5 | 11 | 1130 | 483 | 57 | 501 |
| m1_vlan_ping | terminal, ping reveal | 6.6 | 150 | 10.4 | 8 | 296 | 146 | 57 | 501 |
| m2_log_triage | spawn, racks | 19.8 | 50 | 22.8 | 34 | 4106 | 190 | 56 | 501 |
| m2_log_triage | spawn, desks | 18.5 | 54 | 20.9 | 43 | 3004 | 199 | 56 | 501 |
| m2_log_triage | spawn, east | 22.3 | 45 | 25.5 | 50 | 6698 | 206 | 56 | 501 |
| m2_log_triage | east wall, whole room | 22.2 | 45 | 25.8 | 93 | 10908 | 249 | 56 | 501 |
| m2_log_triage | west wall, whole room | 22.1 | 45 | 26.3 | 93 | 10908 | 249 | 56 | 501 |
| m2_log_triage | at rack A | 17.2 | 58 | 18.7 | 13 | 1054 | 169 | 56 | 501 |
| m2_log_triage | log viewer, largest file | 11.0 | 91 | 13.4 | 22 | 3896 | 1588 | 57 | 502 |
| m2_log_triage | log viewer, filtered | 10.7 | 93 | 13.3 | 53 | 4032 | 1656 | 57 | 502 |
| m3_web_patch | spawn, racks | 20.9 | 48 | 24.7 | 87 | 5690 | 413 | 56 | 502 |
| m3_web_patch | spawn, desks | 18.7 | 54 | 20.7 | 50 | 3704 | 376 | 56 | 502 |
| m3_web_patch | spawn, east | 18.8 | 53 | 23.0 | 50 | 7038 | 376 | 56 | 502 |
| m3_web_patch | east wall, whole room | 20.7 | 48 | 24.1 | 152 | 12564 | 478 | 56 | 502 |
| m3_web_patch | west wall, whole room | 22.7 | 44 | 26.6 | 152 | 12564 | 478 | 56 | 502 |
| m3_web_patch | at rack A | 18.7 | 53 | 20.7 | 13 | 1394 | 339 | 56 | 502 |
| m3_web_patch | code editor, login.php | 11.6 | 86 | 14.9 | 36 | 1786 | 662 | 57 | 502 |

Worst view: 164 draw calls, 12650 triangles, 1656 objects, p99 26.6 ms, 502 MB RAM.

### 1920×1080

| Mission | View | Avg ms | Avg fps | p99 ms | Draw calls | Triangles | Objects | Video MB | RAM MB |
|---|---|---|---|---|---|---|---|---|---|
| m1_vlan_ping | spawn, racks | 37.8 | 26 | 40.8 | 92 | 5732 | 309 | 65 | 432 |
| m1_vlan_ping | spawn, desks | 33.9 | 30 | 38.0 | 50 | 3486 | 267 | 65 | 432 |
| m1_vlan_ping | spawn, east | 42.8 | 23 | 48.2 | 56 | 6892 | 273 | 65 | 432 |
| m1_vlan_ping | east wall, whole room | 43.0 | 23 | 48.4 | 164 | 12650 | 381 | 65 | 440 |
| m1_vlan_ping | west wall, whole room | 44.4 | 23 | 48.8 | 164 | 12650 | 381 | 65 | 439 |
| m1_vlan_ping | at rack A | 37.3 | 27 | 40.9 | 13 | 1176 | 230 | 65 | 439 |
| m1_vlan_ping | terminal, show run every frame | 19.3 | 52 | 23.6 | 11 | 1586 | 711 | 65 | 503 |
| m1_vlan_ping | terminal, long scrollback | 14.4 | 69 | 18.3 | 11 | 1586 | 711 | 65 | 503 |
| m1_vlan_ping | terminal, ping reveal | 12.2 | 82 | 15.9 | 8 | 328 | 162 | 65 | 503 |
| m2_log_triage | spawn, racks | 38.8 | 26 | 41.9 | 34 | 4106 | 190 | 65 | 504 |
| m2_log_triage | spawn, desks | 35.2 | 28 | 39.0 | 43 | 3004 | 199 | 65 | 504 |
| m2_log_triage | spawn, east | 42.5 | 24 | 47.5 | 50 | 6698 | 206 | 65 | 505 |
| m2_log_triage | east wall, whole room | 42.9 | 23 | 49.6 | 93 | 10908 | 249 | 65 | 505 |
| m2_log_triage | west wall, whole room | 39.8 | 25 | 44.7 | 93 | 10908 | 249 | 65 | 505 |
| m2_log_triage | at rack A | 34.4 | 29 | 37.2 | 13 | 1054 | 169 | 65 | 505 |
| m2_log_triage | log viewer, largest file | 20.0 | 50 | 23.6 | 22 | 9982 | 4631 | 65 | 505 |
| m2_log_triage | log viewer, filtered | 21.5 | 47 | 26.5 | 119 | 9800 | 4620 | 65 | 505 |
| m3_web_patch | spawn, racks | 39.4 | 25 | 44.3 | 87 | 5738 | 413 | 65 | 505 |
| m3_web_patch | spawn, desks | 35.7 | 28 | 39.7 | 50 | 3704 | 376 | 65 | 505 |
| m3_web_patch | spawn, east | 39.5 | 25 | 44.8 | 50 | 7038 | 376 | 65 | 505 |
| m3_web_patch | east wall, whole room | 45.6 | 22 | 49.4 | 152 | 12564 | 478 | 65 | 505 |
| m3_web_patch | west wall, whole room | 44.6 | 22 | 49.4 | 152 | 12564 | 478 | 65 | 505 |
| m3_web_patch | at rack A | 36.6 | 27 | 40.0 | 13 | 1394 | 339 | 65 | 505 |
| m3_web_patch | code editor, login.php | 22.3 | 45 | 26.5 | 36 | 1786 | 662 | 65 | 505 |

Worst view: 164 draw calls, 12650 triangles, 4631 objects, p99 49.6 ms, 505 MB RAM.
