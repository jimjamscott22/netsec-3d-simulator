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

Worst view of all three missions, December 11, 2026:

| Budget item | Limit | Measured | Status |
|---|---|---|---|
| Draw calls in the room | < 300 | 164 (M1, whole-room corner view) | Met |
| Visible triangles | < 200k | 12,650 | Met |
| RAM in use | < 1.5 GB | 491 MB resident at 1080p. This includes Mesa's software renderer, so it is an upper bound. | Met |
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

## Software-renderer baseline

Linux container, 4 cores of an Intel Xeon at 2.30 GHz, no GPU. Mesa llvmpipe
(OpenGL 3.3 in software) under Xvfb. These frame rates come from the CPU
standing in for a GPU and say nothing about HD 4000 performance. Standing in
front of a rack draws only 13 calls and about 1,200 triangles and still takes
about 20 ms, so the software renderer is limited by pixel fill, not by the
scene. They are kept as a baseline to catch regressions on the same machine.

### 1280×720

| Mission | View | Avg ms | Avg fps | p99 ms | Draw calls | Triangles | Objects | Video MB | RAM MB |
|---|---|---|---|---|---|---|---|---|---|
| m1_vlan_ping | spawn, racks | 21.8 | 46 | 25.3 | 92 | 5684 | 309 | 56 | 417 |
| m1_vlan_ping | spawn, desks | 18.2 | 55 | 21.5 | 50 | 3486 | 267 | 56 | 417 |
| m1_vlan_ping | spawn, east | 22.5 | 44 | 27.8 | 56 | 6892 | 273 | 56 | 417 |
| m1_vlan_ping | east wall, whole room | 25.1 | 40 | 29.6 | 164 | 12650 | 381 | 56 | 425 |
| m1_vlan_ping | west wall, whole room | 26.1 | 38 | 29.5 | 164 | 12650 | 381 | 56 | 426 |
| m1_vlan_ping | at rack A | 19.6 | 51 | 25.2 | 13 | 1176 | 230 | 56 | 426 |
| m1_vlan_ping | terminal printing 30x show run | 8.1 | 123 | 9.8 | 11 | 1130 | 483 | 57 | 470 |
| m1_vlan_ping | terminal, long scrollback | 6.9 | 144 | 9.3 | 11 | 1130 | 483 | 57 | 470 |
| m2_log_triage | spawn, racks | 18.3 | 54 | 20.8 | 34 | 4106 | 190 | 56 | 471 |
| m2_log_triage | spawn, desks | 18.1 | 55 | 22.0 | 43 | 3004 | 199 | 56 | 471 |
| m2_log_triage | spawn, east | 19.9 | 50 | 26.7 | 50 | 6698 | 206 | 56 | 471 |
| m2_log_triage | east wall, whole room | 24.4 | 41 | 29.7 | 93 | 10908 | 249 | 56 | 471 |
| m2_log_triage | west wall, whole room | 23.9 | 42 | 29.2 | 93 | 10908 | 249 | 56 | 471 |
| m2_log_triage | at rack A | 20.0 | 50 | 24.1 | 13 | 1054 | 169 | 56 | 471 |
| m2_log_triage | log viewer, largest file | 9.4 | 107 | 12.2 | 22 | 3896 | 1588 | 57 | 472 |
| m2_log_triage | log viewer, filtered | 10.0 | 100 | 12.0 | 53 | 4032 | 1656 | 57 | 472 |
| m3_web_patch | spawn, racks | 18.5 | 54 | 22.0 | 87 | 5690 | 413 | 56 | 472 |
| m3_web_patch | spawn, desks | 18.4 | 54 | 21.4 | 50 | 3704 | 376 | 56 | 472 |
| m3_web_patch | spawn, east | 20.5 | 49 | 24.3 | 50 | 7038 | 376 | 56 | 472 |
| m3_web_patch | east wall, whole room | 23.8 | 42 | 30.1 | 152 | 12564 | 478 | 56 | 472 |
| m3_web_patch | west wall, whole room | 24.6 | 41 | 28.4 | 152 | 12564 | 478 | 56 | 472 |
| m3_web_patch | at rack A | 19.5 | 51 | 25.1 | 13 | 1394 | 339 | 56 | 472 |
| m3_web_patch | code editor, login.php | 11.4 | 88 | 13.7 | 36 | 1786 | 662 | 57 | 472 |

Worst view: 164 draw calls, 12650 triangles, 1656 objects, p99 30.1 ms, 472 MB RAM.

### 1920×1080

| Mission | View | Avg ms | Avg fps | p99 ms | Draw calls | Triangles | Objects | Video MB | RAM MB |
|---|---|---|---|---|---|---|---|---|---|
| m1_vlan_ping | spawn, racks | 42.1 | 24 | 49.0 | 92 | 5732 | 309 | 65 | 436 |
| m1_vlan_ping | spawn, desks | 38.3 | 26 | 44.8 | 50 | 3486 | 267 | 65 | 436 |
| m1_vlan_ping | spawn, east | 47.6 | 21 | 54.6 | 56 | 6892 | 273 | 65 | 436 |
| m1_vlan_ping | east wall, whole room | 46.6 | 21 | 53.5 | 164 | 12650 | 381 | 65 | 444 |
| m1_vlan_ping | west wall, whole room | 44.8 | 22 | 51.4 | 164 | 12650 | 381 | 65 | 444 |
| m1_vlan_ping | at rack A | 37.1 | 27 | 45.2 | 13 | 1176 | 230 | 65 | 444 |
| m1_vlan_ping | terminal printing 30x show run | 16.5 | 61 | 23.5 | 11 | 1586 | 711 | 65 | 488 |
| m1_vlan_ping | terminal, long scrollback | 16.0 | 62 | 19.5 | 11 | 1586 | 711 | 65 | 488 |
| m2_log_triage | spawn, racks | 41.5 | 24 | 47.7 | 34 | 4106 | 190 | 65 | 489 |
| m2_log_triage | spawn, desks | 39.9 | 25 | 50.2 | 43 | 3004 | 199 | 65 | 490 |
| m2_log_triage | spawn, east | 44.7 | 22 | 52.0 | 50 | 6698 | 206 | 65 | 490 |
| m2_log_triage | east wall, whole room | 40.9 | 24 | 47.4 | 93 | 10908 | 249 | 65 | 490 |
| m2_log_triage | west wall, whole room | 46.5 | 21 | 54.7 | 93 | 10908 | 249 | 65 | 490 |
| m2_log_triage | at rack A | 38.9 | 26 | 44.9 | 13 | 1054 | 169 | 65 | 490 |
| m2_log_triage | log viewer, largest file | 22.2 | 45 | 26.7 | 22 | 9982 | 4631 | 65 | 490 |
| m2_log_triage | log viewer, filtered | 25.3 | 40 | 29.2 | 119 | 9800 | 4620 | 65 | 490 |
| m3_web_patch | spawn, racks | 42.7 | 23 | 49.9 | 87 | 5738 | 413 | 65 | 490 |
| m3_web_patch | spawn, desks | 35.6 | 28 | 40.1 | 50 | 3704 | 376 | 65 | 490 |
| m3_web_patch | spawn, east | 41.6 | 24 | 45.7 | 50 | 7038 | 376 | 65 | 490 |
| m3_web_patch | east wall, whole room | 44.1 | 23 | 53.7 | 152 | 12564 | 478 | 65 | 490 |
| m3_web_patch | west wall, whole room | 44.9 | 22 | 52.3 | 152 | 12564 | 478 | 65 | 490 |
| m3_web_patch | at rack A | 39.9 | 25 | 47.3 | 13 | 1394 | 339 | 65 | 490 |
| m3_web_patch | code editor, login.php | 23.1 | 43 | 27.4 | 36 | 1786 | 662 | 65 | 491 |

Worst view: 164 draw calls, 12650 triangles, 4631 objects, p99 54.7 ms, 491 MB RAM.
