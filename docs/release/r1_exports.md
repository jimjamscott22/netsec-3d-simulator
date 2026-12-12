# R.1 export check

December 11, 2026. Godot 4.7.2 with its official export templates, on a Linux
container with no GPU. Each preset was exported headless with
`tools/export_all.sh`. No export printed an error.

| Preset | Output | Size | Checked how | Result |
|---|---|---|---|---|
| Linux | `build/linux/NetSecSim.x86_64` | 88 MB | Ran the build under Xvfb (Mesa llvmpipe) with a fresh user folder | Booted to the main menu. All three missions were listed (Mission 1 Not started, 2 and 3 Locked), so the scenario JSON shipped inside the embedded pack. |
| Windows | `build/windows/NetSecSim.exe` | 124 MB | `file`: PE32+ GUI x86-64 | **Not run.** No Windows machine or Wine here. |
| Web | `build/web/` | 40 MB `.wasm`, 15 MB `.pck` | Chromium (Playwright, WebGL 2 through SwiftShader), served by `python3 -m http.server` | Passed; details below. |
| Web | same | | Firefox | **Not run.** Firefox can't be installed in this container: the network policy blocks Mozilla's download host, and Ubuntu's `firefox` package is only a snap stub. |

## Web in Chromium

- **Boot:** the engine started in 1.3–1.7 s on a local server. The console reported "WebGL 2.0, Compatibility, single-threaded, no GDExtension support" and no errors or page errors in any run. The only warnings were SwiftShader's "GPU stall due to ReadPixels" performance notes.
- **Menu:** all three missions are listed with the right lock states. Quit is hidden, as the menu does on web.
- **Mission start:** Enter on the focused Start button opened mission 1's briefing over the textured room. Enter closed it, and W walked the player to rack A ("Rack A" under the crosshair). The HUD showed the objectives, the spare cable and the hint prompt.
- **Saving:** changing the mouse sensitivity to 2.50× wrote `progress.json` to IndexedDB (`/userfs/godot/app_userdata/NetSec 3D Simulator/progress.json`, `"look_sensitivity": 2.5`). After a page reload the Settings panel read 2.50×.
- **Frame rate:** about 5 frames per second under SwiftShader. Software WebGL says nothing about real hardware; R.2 measures that.

`tools/web_smoke.js` repeats the boot, mission start and walk checks. It reads
screenshot pixels to confirm a focused Start button on a listed mission, the
briefing card, and the room behind it, and fails on any console error.

## Preset choices

- **Web is single-threaded** (`variant/thread_support=false`). It needs no
  cross-origin isolation headers, so it runs from GitHub Pages or itch.io
  without a service-worker workaround (R.4). The game does no threading of its
  own.
- **Desktop builds embed the pack**, so each is one file to download.
- **Windows does not modify resources** (`application/modify_resources=false`):
  setting the icon and version info needs rcedit, which needs Wine on Linux CI.
  The executable keeps Godot's default icon.
- **Filters:** Godot 4 loads `.json` files as resources, so the missions ship
  with every preset. `include_filter="scenarios/*.json"` names them anyway, and
  no exclude pattern may drop them. A build made with `scenarios/*` excluded
  boots to "No missions found" and logs `Couldn't open directory at path
  "res://scenarios"`; `tools/web_smoke.js` fails on that build. `exclude_filter`
  leaves out `tests/`, `addons/gdUnit4/`, `docs/`, `tools/`, `reports/` and
  `build/`. `tests/game/test_export_presets.gd` pins all of this.

## Still open for a human

- Run the web build in Firefox: boot, start a mission, open a terminal and type
  a few commands, and reload to check that progress is kept.
- Run the Windows build on Windows.
- On web, typing in the terminal and the editor, and pointer lock, were not
  exercised here. Pressing Esc while the mouse is captured releases the
  browser's pointer lock before the game sees the key.
