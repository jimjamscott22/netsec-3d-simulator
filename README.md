# netsec-3d-simulator

A first-person 3D game made in Godot 4 that teaches CCNA-level networking and
entry-level security by having you do the work. You walk around a server room,
plug in cables, and fix broken networks and insecure servers from an
IOS-style terminal.

Under the game is a deterministic network engine with unit tests, an IOS-style
command parser, and missions written as JSON files.

![Mission 1: cabling PC-B into the switch, configuring router-on-a-stick on R1 from its console, and pinging across VLANs](docs/media/m1_cabling_ping.gif)

*Mission 1: plug a spare cable from PC-B into the switch, set up
router-on-a-stick on R1 (abbreviated IOS commands and all), ping across VLANs,
and get the debrief. The switch's VLAN setup was done before the clip to keep it
short. Recorded in the game by
[`tools/capture/make_readme_gif.sh`](tools/capture/make_readme_gif.sh).*

**Play it:** [in your browser](https://jimjamscott22.github.io/netsec-3d-simulator/)
or download the Windows and Linux builds from
[Releases](https://github.com/jimjamscott22/netsec-3d-simulator/releases).

> **Status: v1 release candidate.** Six missions are playable, and the newest
> [release candidate](https://github.com/jimjamscott22/netsec-3d-simulator/releases)
> has Windows, Linux and Web builds. The rest of the v1 work (the web demo,
> playtests by new players, frame rates on low-end hardware) is tracked in
> [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md).

---

## Contents

- [What you do in the game](#what-you-do-in-the-game)
- [Missions](#missions)
- [Requirements](#requirements)
- [Setup](#setup)
- [Running the game](#running-the-game)
- [Controls](#controls)
- [Using the terminal](#using-the-terminal)
- [Running the tests](#running-the-tests)
- [Exporting builds](#exporting-builds)
- [Performance](#performance)
- [Architecture](#architecture)
- [Project layout](#project-layout)
- [Writing a mission](#writing-a-mission)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [Credits](#credits)
- [License](#license)

---

## What you do in the game

- **Cable the network.** Pick up a cable end, look at a port and plug it in.
  Port LEDs show the link state: off means no cable, amber means cabled but
  down, and green means up.
- **Configure devices.** Open a console on a router or switch and type real
  IOS-style commands: `conf t`, `int g0/0.10`, `encapsulation dot1Q 10`,
  `sh ip int br`. Abbreviations, `?` help, Tab completion and `no` work the
  way they do on Cisco gear.
- **Test your fixes.** Ping from routers, switches and PCs. If the ping fails,
  the game knows exactly why (no link, an interface shut down, a VLAN
  mismatch, no route, a wrong gateway, and so on). If you press the hint key,
  it gives you a hint matched to that reason.
- **Investigate and patch.** Read server logs to find an attacker, file an
  incident report, then exploit and patch vulnerable web code from inside the
  game.

Every mission starts broken. Nothing you do reaches a real network: all
packets, HTTP and logs are simulated.

## Missions

| # | Mission | You learn |
| --- | --- | --- |
| 1 | **Day One: Get Them Talking** | VLANs, access and trunk ports, router-on-a-stick |
| 2 | **Who Knocked?** | Reading auth and web logs, spotting a brute-force attack, writing an incident report |
| 3 | **Patch Tuesday** | Exploiting and fixing SQL injection and reflected XSS |
| 4 | **Remote Hands** | Static routes between two routers, setting up SSH |
| 5 | **Front Door** | Static NAT, standard access lists |
| 6 | **Wrong Turn** | How DHCP works, finding a rogue DHCP server, DHCP snooping |
| 7 | **Middleman** | How ARP works, spotting ARP spoofing, Dynamic ARP Inspection |

Missions unlock in order. Each one has a briefing at the start, objectives
that tick off live as you work, optional hints, and a debrief at the end that
shows what was fixed and the commands a real admin would use.

## Requirements

**To play:**

- Windows, Linux, or a modern browser (Chrome or Firefox) for the web build
- Built for low-end hardware: Intel HD Graphics 4000-class GPU, 2 GB RAM
- Target: 60 fps at 1280×720

**To develop:**

- [Godot 4.7, Standard edition](https://godotengine.org/download) (not the
  .NET edition; the project uses GDScript only)
- Git
- [GdUnit4](https://github.com/MikeSchulze/gdUnit4) for tests (included under
  `addons/gdUnit4`, nothing to install)
- Optional: Godot export templates for 4.7, if you want to build exports

## Setup

1. **Install Godot 4.7.**
   - Download the Standard build for your OS from
     [godotengine.org](https://godotengine.org/download).
   - On Linux, put the binary on your `PATH`, for example:

     ```sh
     mv Godot_v4.7-stable_linux.x86_64 ~/.local/bin/godot
     chmod +x ~/.local/bin/godot
     ```

2. **Clone the repo.**

   ```sh
   git clone https://github.com/jimjamscott22/netsec-3d-simulator.git
   cd netsec-3d-simulator
   ```

3. **Import the project.** Either open Godot's Project Manager, click
   **Import** and select `project.godot` at the repo root, or run:

   ```sh
   godot --editor --path .
   ```

   The first import builds the `.godot/` cache. That folder is gitignored, so
   don't commit it.

4. **Check that the GdUnit4 plugin is enabled.** In the editor, go to
   **Project → Project Settings → Plugins**.

The project uses the **Compatibility** renderer so that it runs on older GPUs
and in the browser. Don't switch it to Forward+.

## Running the game

**From the editor:** open the project and press **F5** (Run Project). The
game starts at the main menu. Pick a mission to start.

**From the command line:**

```sh
godot --path .
```

**Progress** (which missions you've finished, plus your settings) is saved to
`user://progress.json`. Where that file lives depends on your OS:

| OS | Path |
| --- | --- |
| Linux | `~/.local/share/godot/app_userdata/NetSec 3D Simulator/` |
| Windows | `%APPDATA%\Godot\app_userdata\NetSec 3D Simulator\` |
| Web | the browser's IndexedDB for the page |

Delete it to reset your progress. In v1, a mission's in-progress state isn't
saved: if you leave a mission, it restarts the next time you open it.

## Controls

| Action | Default key |
| --- | --- |
| Move | W A S D |
| Look | Mouse |
| Interact (pick up/plug cable, open console) | E or left click |
| Cancel / close terminal | Esc |
| Show hint | H |
| Toggle objectives | Tab (outside the terminal) |
| Crouch | Ctrl |

Change these under **Settings → Controls**, on the main menu or the pause
menu. Esc and the mouse button stay as they are. Settings also has volume,
mouse sensitivity, inverted mouse look and the console text size.

**Cabling:**

1. Look at a free port and press **E** to pick up a cable end.
2. Look at a second free port and press **E** again to plug it in.

To unplug a cable, press **E** on it. Some cables are locked in place by the
mission and can't be unplugged. Ports with a dust cap are reserved and can't
take a cable. The HUD shows how many spare cables you have left.

## Using the terminal

Interact with a device's console port, or with a PC screen, to open a
full-screen terminal.

**Routers and switches** use an IOS-style CLI:

```text
Router> en
Router# conf t
Router(config)# int g0/0
Router(config-if)# no shut
Router(config-if)# int g0/0.10
Router(config-subif)# encapsulation dot1Q 10
Router(config-subif)# ip address 192.168.10.1 255.255.255.0
Router(config-subif)# end
Router# sh ip int br
Router# ping 192.168.20.10
```

- Unique abbreviations work (`sh ip int br`). Type `?` for help, press Tab to
  complete a word, and press Up/Down to move through your command history.
- `do` runs an exec-mode command from config mode, and Ctrl+Z works like `end`.
- The commands supported in each mission are listed in
  [`.claude/skills/netsec-sim/references/ios-cli.md`](.claude/skills/netsec-sim/references/ios-cli.md).

**PCs** have a small Windows-style shell: `ipconfig` (with `/all`,
`/release` and `/renew`), `ping <ip>`,
`curl <url>` (mission 3) and `help`.

**Servers** have a small Linux-style shell: `ls`, `cat`, `grep [-i]`,
`tail [-n N]`, `service <name> status`, `edit <file>` (mission 3) and `help`.

## Running the tests

The network engine (`sim/`) has unit tests written with GdUnit4. The tests run
headless, with no window or GPU needed.

```sh
# All tests (Linux/macOS)
addons/gdUnit4/runtest.sh -a res://tests

# All tests (Windows)
addons\gdUnit4\runtest.cmd -a res://tests

# A single suite or folder (example; test folders mirror the sim/ folders)
addons/gdUnit4/runtest.sh -a res://tests/net/test_resolver.gd
```

The runner needs to find Godot: set `GODOT_BIN` to the path of your Godot
binary. GdUnit4 refuses to run headless (on a server or in CI, with no display)
unless you also pass `--ignoreHeadlessMode`, with `GODOT_BIN` pointing at a
wrapper that runs Godot with `--headless`, as CI does:

```sh
GODOT_BIN=~/godot/godot-headless addons/gdUnit4/runtest.sh --ignoreHeadlessMode -a res://tests
```

If the runner's location or flags differ in your GdUnit4 version, check the
GdUnit4 docs.

**Purity check.** The engine under `sim/` must stay pure logic: no scene
nodes, input, clock, timers or randomness. This script fails if any of those
show up:

```sh
tools/check_sim_purity.sh
```

**CI.** GitHub Actions runs on every push and pull request. It imports the
project headless on Ubuntu, then runs the purity check, then runs the full
test suite (about 1,400 test cases).

What the tests cover:

- Address and interface-name helpers
- Every CLI command: parsing (including abbreviations), state changes, and
  `show` output against exact expected strings
- Connectivity: same-subnet pings with no router, router-on-a-stick, and
  every ping failure reason
- Every objective type, with passing and failing cases
- Log queries, the incident report, the patch matcher and simulated HTTP
  (missions 2 and 3)
- The UI screens (terminal, HUD, log viewer, report form, code editor, cards)
  and the release tooling
- A smoke test for every mission: it loads the mission, checks that it starts
  broken, applies the known solution, and checks that every objective passes

## Exporting builds

`export_presets.cfg` has three presets: **Windows**, **Linux** and **Web**.
Install the Godot 4.7.2 export templates first (**Editor → Manage Export
Templates**). Then either export from **Project → Export**, or run:

```sh
tools/export_all.sh          # all three, into build/
tools/export_all.sh Web      # one preset
```

Set `GODOT` if the Godot binary isn't on your `PATH` as `godot`. The builds go
to `build/` (ignored by git):

| Preset | Output | Notes |
|---|---|---|
| Windows | `build/windows/NetSecSim.exe` | x86_64, one file (the game data is embedded) |
| Linux | `build/linux/NetSecSim.x86_64` | x86_64, one file |
| Web | `build/web/index.html` | plus `index.js`, `.wasm`, `.pck` and icons; single-threaded |

Every preset ships the mission files (`scenarios/*.json`, also named in the
include filter) and leaves out tests, GdUnit4, docs and tools.
`tests/game/test_export_presets.gd` checks both.

To test the web build locally, serve the folder over HTTP. Opening the file
directly with `file://` won't work:

```sh
python3 -m http.server --directory build/web 8000
```

Then open <http://localhost:8000> in your browser. The Web preset has thread
support off, so any static server works, GitHub Pages included; with threads on,
the server would have to send cross-origin isolation headers. Progress and
settings are saved in the browser's IndexedDB. `tools/web_smoke.js` drives the
web build in Playwright's Chromium. It checks that the menu lists missions, that
the briefing opens and that the room is drawn, and it fails on any console error:

```sh
node tools/web_smoke.js http://localhost:8000/
```

### Making a release

First give the version its section in [`CHANGELOG.md`](CHANGELOG.md): rename
"Unreleased" to the version and date, start a new empty Unreleased section and
add the version's link at the bottom. Then push a version tag and CI does the
rest (`.github/workflows/release.yml`):

```sh
git tag v1.0.0
git push origin v1.0.0
```

It runs the full test suite, exports all three builds with the pinned Godot and
its export templates (both checked against Godot's published SHA-512 sums),
smoke-tests the web build in Chromium, and creates a GitHub release for the tag
with the tag's changelog section as its notes, followed by the list of merged
pull requests. A tag with no changelog section fails before anything is built.
The build stamps the version into the game (`tools/set_version.sh`), and the
main menu shows it in the corner; a build from a checkout says "Development
build". Attached are
`NetSecSim-<tag>-windows.zip`, `NetSecSim-<tag>-linux.tar.gz`,
`NetSecSim-<tag>-web.zip` and `SHA256SUMS.txt`. A tag with a suffix, such as
`v1.0.0-rc.1`, makes a pre-release. If any step fails, no release is made.

A stable tag (no suffix) also deploys the smoke-tested web build to GitHub
Pages as the [web demo](https://jimjamscott22.github.io/netsec-3d-simulator/).
To deploy it without a tag, run the workflow by hand with "Deploy the web demo"
ticked. The one-time repository setup is in
[`docs/release/r4_web_demo.md`](docs/release/r4_web_demo.md).

To build the same archives without releasing, run the workflow by hand
(Actions, Release, Run workflow) and download them from the run's artifacts.
A pull request that changes the release files does the same. Locally:

```sh
tools/export_all.sh
tools/package_release.sh v1.0.0   # creates dist/
```

If the output directory already exists, set `DIST_DIR` to a new path, for
example `DIST_DIR=dist-rc1 tools/package_release.sh v1.0.0-rc.1`.

## Performance

`docs/perf.md` has the SPEC §2 budget, the latest measurements, and the
commands to measure a machine with `tools/perf/perf_run.gd`.

## Architecture

The game is split into two layers, and dependencies only point inward:

```mermaid
flowchart LR
  subgraph Presentation["Presentation (Godot nodes)"]
    W[world/ — 3D room, racks, cables, player]
    U[ui/ — terminal, HUD, log viewer, report form, code editor]
  end
  G[game/ — Sim autoload, progress, settings]
  subgraph Core["sim/ — pure logic, no Nodes"]
    C[core/ NetworkSim + SimEvents]
    D[devices/]
    L[cli/]
    N[net/]
    S[scenario/]
    LG[logs/]
    WB[web/]
  end
  J[(scenarios/*.json)]
  W --> G
  U --> G
  G --> C
  C --> D & L & N & S & LG & WB
  S --> J
```

- **The sim core (`sim/`) is pure and deterministic.** The same state and the
  same input always give the same output. It doesn't use scene nodes, the
  clock or randomness, which means it can run headless in tests and could
  later be swapped for a real backend.
- **No real packets.** `ping` is a deterministic path search over the current
  network state. It checks each layer in order: physical links, the next-hop
  decision, Layer 2 paths within a VLAN, and the router pipeline. The reply
  path must also work. A failed ping reports the first problem it found, and
  mission hints are chosen from that.
- **The `Sim` autoload is the only bridge** between the core and the rest of
  the game. It owns the one `NetworkSim` instance, reads the mission files,
  and passes the core's signals on.
- **Read-only views.** The 3D world and the UI read state only through
  read-only snapshots, and those snapshots never include mission answers.
  Every change goes through `NetworkSim` or a terminal session.
- **Timing is cosmetic.** Things like ping characters appearing one at a time
  are UI animation. The result is already decided before the animation starts.

The full design is in [`docs/SPEC.md`](docs/SPEC.md).

## Project layout

```text
sim/          Pure-logic network engine (core, devices, cli, net, scenario, logs, web)
game/         Autoloads: Sim, progress, settings
world/        3D room, racks, device models, cables, player controller
ui/           Terminal, mission HUD, log viewer, report form, code editor, menus
scenarios/    Mission files (*.json)
tests/        GdUnit4 suites, mirroring sim/
assets/       CC0 models and textures (see assets/CREDITS.md)
tools/        Purity check, exports, release packaging, perf run, README GIF, Blender models
docs/         Spec, implementation plan, playtest checklists, release and perf notes
```

## Writing a mission

A mission is a single JSON file in `scenarios/`. It describes:

- the devices and where they sit (rack and slot, or desk)
- the starting config, which is deliberately broken
- the starting cables: which ones are locked, plus any reserved ports
- the number of spare cables
- the objectives, and the hint to show for each failure reason
- the briefing and debrief text
- a known `solution`, used by the smoke test

The game checks the whole file before it builds anything. If something is
wrong, it reports every error, each with the JSON path where it was found.

The schema and a full example are in
[`.claude/skills/netsec-sim/references/scenario-schema.md`](.claude/skills/netsec-sim/references/scenario-schema.md).

Objectives check the setup the mission teaches, not just the end result. For
example, mission 1 checks the trunk and both subinterfaces as well as the
ping, so re-addressing hosts or cabling around the switch can't pass it.

## Roadmap

| Milestone | Scope |
| --- | --- |
| M0 | Godot project, GdUnit4, purity check, CI |
| M1 | Vertical slice: sim core, IOS CLI, scenarios, 3D room, cabling, terminal, mission 1 |
| M2 | Logs, log viewer, incident report, mission 2 (the threat map was cut) |
| M3 | Server files, code editor, simulated HTTP, mission 3 |
| R1 | v1 release: Windows, Linux and Web builds, plus a hosted web demo |
| M4–M7 | Post-v1: SSH and static routing, NAT and ACLs, rogue DHCP, ARP spoofing |

Out of scope for v1: STP, dynamic routing protocols, IPv6, DHCP, multiplayer,
and any real network access.

## Contributing

Work follows [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md), one
task at a time:

- Changes to the engine ship with tests in the same commit.
- Run the purity check and the full test suite before opening a PR.
- If you add a CLI command or an objective type, update the matching reference
  file under `.claude/skills/netsec-sim/references/`.

## Credits

Every third-party art asset is **CC0 1.0** (public domain). No attribution is
required, but here is where they came from. The full list, with the folders each
asset lives in, is [`assets/CREDITS.md`](assets/CREDITS.md). The game shows the
same list under **Credits** on the main menu, along with the Godot license.

| Asset | Source | License |
| --- | --- | --- |
| Desks, chairs, monitors, keyboards, lamps | [Kenney, Furniture Kit](https://kenney.nl/assets/furniture-kit) | CC0 1.0 |
| Walls, floor and roof tiles, props | [Quaternius, Ultimate Modular Sci-Fi](https://opengameart.org/content/lowpoly-modular-sci-fi-environments) | CC0 1.0 |
| Concrete floor and wall, metal plate textures | [Poly Haven](https://polyhaven.com/) | CC0 1.0 |
| Rack, 24-port switch and router models | Made for this project with [`tools/blender/build_models.py`](tools/blender/build_models.py) | MIT, with the code |

Built with [Godot Engine](https://godotengine.org/) (MIT) and tested with
[GdUnit4](https://github.com/MikeSchulze/gdUnit4) (MIT). The device names and
command syntax are styled after Cisco IOS for teaching. This project isn't
affiliated with or endorsed by Cisco.

## License

[MIT](LICENSE) © 2026 Jamie Scott. Third-party assets keep their own licenses,
listed under [Credits](#credits).
