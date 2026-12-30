# NetSec 3D Simulator — Implementation Plan

Work this plan top-down. Tick each box (`- [x]`) in the same commit that
finishes the task. Behavior and scope are defined in [`SPEC.md`](SPEC.md);
architecture rules are in the `netsec-sim` project skill.

## How to use this plan

- **One task at a time, in order.** Within a milestone, tasks are ordered so
  each one builds on the last. Don't start a milestone until the previous one's
  exit criteria are met.
- **Every task has a "Done when".** A task is done only when that is true
  and the test suite is green.
- **Sim tasks ship with tests in the same commit.** No "add tests later".
- **Before closing any task:** run the purity check and the full test suite,
  and update the skill reference files if you added a command or objective type.
- **Scope creep goes to the bottom.** Ideas found mid-task go in
  [Parking lot](#parking-lot), not into the current task.

## Milestone map

```mermaid
flowchart LR
  M0[M0 Project setup] --> M1a[M1a Sim core + connectivity]
  M1a --> M1b[M1b IOS CLI]
  M1b --> M1c[M1c Scenarios + objectives]
  M1c --> M1d[M1d 3D world + cabling]
  M1d --> M1e[M1e Terminal + HUD + flow]
  M1e --> M2[M2 Log triage mission]
  M2 --> M3[M3 Web patch mission]
  M3 --> R1[R1 v1 release]
  R1 -.-> M4[M4 SSH + routing]
  M4 -.-> M5[M5 NAT + ACLs]
  M5 -.-> M6[M6 Rogue DHCP]
```

M0–M3 + R1 are v1. M4 to M6 come after v1.

---

## M0 — Project setup

Goal: an empty Godot project that runs tests headless locally and in CI.

- [x] **0.1 Create the Godot project.** Godot 4.7, Compatibility renderer,
  `project.godot` at the repo root. Add the folder layout from the skill
  (`sim/{core,devices,cli,net,scenario,logs,web}`, `game/`, `world/`, `ui/`,
  `scenarios/`, `tests/`, `tools/`). Update `.gitignore` for `.godot/`.
  *Done when:* the project opens in the editor with no errors and an empty
  main scene runs.
- [x] **0.2 Install GdUnit4** under `addons/gdUnit4` and enable the plugin.
  Add one trivial test in `tests/test_smoke.gd`.
  *Done when:* `addons/gdUnit4/runtest.sh -a res://tests` passes headless.
- [x] **0.3 Purity check script.** `tools/check_sim_purity.sh` scans `sim/`
  for every forbidden pattern group in SPEC §9 (nodes, input/time/random,
  dependency direction, autoloads read from `project.godot`) and exits
  non-zero on a hit.
  *Done when:* it passes on the clean tree and fails for one fixture per
  group (`extends Node`, `extends Control`, a `sim/` class extending a
  custom Node subclass, `Timer.new()`, `preload("res://ui/...")`, a
  reference to the `Sim` autoload). Base classes are checked by resolving
  each `extends` chain (SPEC §9).
- [x] **0.4 CI.** `.github/workflows/ci.yml`: on push and PR, set up Godot
  4.7 headless on Ubuntu, import the project, run the purity check, run
  GdUnit4, upload the test report.
  *Done when:* a PR shows a green CI check.
- [x] **0.5 Input map and project settings.** Add the actions from SPEC §8.4.
  Set the window to 1280×720 default, resizable.
  *Done when:* the actions show up in Project Settings → Input Map.

**Exit criteria:** CI green on `main`; purity check enforced.

---

## M1 — Vertical slice: VLAN ping

Goal: mission `m1_vlan_ping` is playable end to end. Walk in, cable PC-B,
configure VLANs, a trunk and router-on-a-stick, and see PC-A ping PC-B.

### M1a — Sim core and connectivity

- [x] **1.1 Address helpers** (`sim/net/ipv4.gd`). Parse/format dotted quads,
  mask ↔ prefix length, `same_subnet(a, b, mask)`, network address, validate
  contiguous masks.
  *Tests:* valid/invalid parsing, /0 through /32, non-contiguous mask rejected.
- [x] **1.2 Interface name normalizer** (`sim/net/ifname.gd`). `g0/1`,
  `gi0/1`, `gig0/1`, `GigabitEthernet0/1` → canonical; same for `fa`, `eth`;
  subinterfaces (`g0/0.10`). Full ↔ short name.
  *Tests:* table-driven over every alias and case variant; invalid names.
- [x] **1.3 Domain classes** (`sim/devices/`): `Interface`, `Device`,
  `Router`, `Switch`, `Host`, `Server` (empty extras for now), per SPEC §4
  defaults.
  *Tests:* defaults (router ifaces shut, new subinterfaces admin up, switch
  ports VLAN 1 access, VLAN 1 always present); `Router.add_subinterface`;
  `has_address`. (The oper-up rules need the cable graph, which `NetworkSim`
  owns, so they are tested in 1.5; `Interface` only stores `peer_port`.)
- [x] **1.4 Model catalog** (`sim/devices/models.gd`). `router_2port`,
  `switch_24`, `pc`, `server`, each with its ordered interface list.
  *Tests:* each model builds a device with the expected interface names.
- [x] **1.5 `SimEvents` and `NetworkSim` skeleton** (`sim/core/`). Device
  registry, `connect_link` / `disconnect_link` with validation (port exists,
  port free, port not reserved, not the same device, a spare cable left;
  `disconnect_link` rejects a locked link), spare-cable inventory
  (`connect_link` takes one, unplugging an unlocked link returns it), and
  `link_changed` + `interface_state_changed` signals. Also `reserve_port`,
  `add_fixed_link` (uses no spare cable, emits no signals) and `is_oper_up`
  (physical: cable and both ends admin up; subinterface: parent oper-up and
  itself admin up).
  *Tests:* connect/disconnect state; oper-up rules for physical and
  subinterfaces; each rejection reason, including
  unplugging a locked link and connecting with no spare cable left; the
  spare count after connect and disconnect; signals fire
  once per change, and not when nothing changed; `device_view` returns a
  copy (changing it leaves the sim unchanged).
- [x] **1.6 `PingResult` + `FailReason` enum** (`sim/net/`), with every M1
  reason from SPEC §6.1 (`ACL_DENIED` is declared now, used in M5).
- [x] **1.7 L2 resolver** (`sim/net/l2.gd`). BFS from an interface across
  switches within one VLAN: access VLANs, trunk allowed lists, dot1Q
  subinterface tags on router ports.
  *Tests:* same-VLAN reach; different-VLAN blocked; trunk carries tagged VLAN;
  trunk allowed list excludes it; multi-switch chain.
- [x] **1.8 L3 resolver / `NetworkSim.ping`** (`sim/net/resolver.gd`).
  Next-hop decision (direct vs gateway vs connected routes), forward path +
  reply path, first-reason-wins (SPEC §6.3). Router pings from its egress IP.
  `hops` are L3 devices only (switches never appear).
  *Tests:* same-subnet hosts with no router; router-on-a-stick across a trunk;
  one test per M1 fail reason; asymmetric reply failure;
  ordering when two faults exist.

### M1b — IOS CLI (M1 command set)

- [x] **1.9 Tokenizer + typed args** (`sim/cli/`): `<interface>`, `<ipv4>`,
  `<mask>`, `<vlan-id>`, `<word>`, `<line-range>`.
- [x] **1.10 `CommandRegistry`.** Per-mode token patterns, unique-prefix
  matching, `no` negation, `?` help, Tab completion, `do` from config modes,
  and the exact error strings from `ios-cli.md`.
  *Tests:* abbreviations; ambiguous prefix; incomplete; invalid with the `^`
  marker at the right column; `?` lists; Tab unique vs ambiguous.
- [x] **1.11 `CliSession`.** Mode stack, prompts using the live hostname,
  `exit` / `end` / Ctrl+Z, sub-mode → global command context switch,
  history (up/down), `enable` password prompt.
  *Tests:* every mode transition in the `ios-cli.md` table; prompt after
  `hostname`.
- [x] **1.12 M1 config commands:** `hostname`, `interface` (incl.
  subinterface creation), `[no] shutdown`, `ip address` / `no ip address`,
  `vlan` + `name`, `switchport mode access|trunk`, `switchport access vlan`,
  `encapsulation dot1Q`. (`enable`, `disable`, `configure terminal`, `exit`,
  `end` landed in 1.11 as `CliSession.register_core`.) Router-only /
  switch-only / subinterface-only rules enforced.
  *Tests:* parse (with abbreviations), state change, wrong-device rejection.
- [x] **1.13 Formatters + show commands** (`cli/formatters.gd`):
  `show running-config`, `show ip interface brief`, `show vlan brief`.
  *Tests:* golden strings, including after config changes.
- [x] **1.14 `ping` command** for IOS devices (SPEC §5.2 format).
  *Tests:* success and failure goldens.
- [x] **1.15 PC mini shell:** `ipconfig`, `ipconfig /set`, `ping`, `help`,
  with Windows-style ping output. `ipconfig /set` is refused on a host with
  `locked: true`.
  *Tests:* parse, state change, locked-host refusal, output goldens.

### M1c — Scenarios and objectives

- [x] **1.16 Scenario validator** (`sim/scenario/validator.gd`). Every rule
  in `scenario-schema.md`, errors with JSON paths, all errors reported at
  once (not just the first).
  *Tests:* one bad-file fixture per rule; a valid file has zero errors.
- [x] **1.17 Scenario loader.** Builds devices, applies starting config,
  places locked/unlocked links, sets spare cables. Never builds state if
  validation fails. Exposes `scenario_view()` (SPEC §3.3).
  *Tests:* the M1 example loads; a broken file leaves the sim empty;
  `scenario_view` lists every device with its placement and ordered
  interface list, every start link and the reserved ports, and contains no
  answers or solution. `device_view` immediately reports each interface's
  admin/oper state and reciprocal peer port after the links and starting
  config have loaded.
- [x] **1.18 Objective evaluator.** `ping` (with optional `to_device` and `via`) and
  `config` types; `order` locking (SPEC §7.2); re-evaluated on
  `link_changed` and `config_changed`; emits `objective_updated` on change
  and `mission_completed` once.
  *Tests:* every `ObjectiveState` field (SPEC §3.3), including `hint`
  resolved from `fail_reason` and `detail` for a `via` miss; pass and fail
  cases per type; `to_device` fails when another
  device answers `to_ip`; `via` fails when the ping succeeds without the
  named device; an ordered objective whose predicate is true stays locked
  until lower orders pass, and re-locks if one of them stops passing;
  no duplicate signals.
- [x] **1.19 Write `scenarios/m1_vlan_ping.json`** from the schema example:
  a `ping` objective with `"to_device": "PC-B"` and `"via": "R1"`, `config`
  objectives for the S1 Gi0/1 trunk, both R1 subinterfaces (tag, IP and
  mask in one object `equals`), and no IP on Gi0/0, both PCs
  `locked: true`, and `"reserved_ports": ["R1:Gi0/1"]`.
  *Tests:* regression tests that each known shortcut leaves the mission
  incomplete: L2 re-addressing (refused: hosts locked); the decoy IP on an
  R1 subinterface (`to_device` fails); cabling PC-B to `R1:Gi0/1`
  (rejected: reserved); asymmetric masks such as R1 Gi0/0 as /16 with
  S1 Gi0/1 in access mode (hosts locked, and the `config` objectives fail);
  the native-VLAN path (PC-A's port in VLAN 1, 192.168.10.1 on the
  physical Gi0/0, `.10` with only a tag) fails `sub10` and `parent_noip`;
  overlapping masks (Gi0/0.10 as /8) fail `sub10`.
- [x] **1.20 Scenario smoke test harness.** Loads every file in
  `res://scenarios/`, asserts at least one objective fails at start, applies
  `solution`, asserts all pass.
  *Done when:* `m1_vlan_ping` passes the smoke test.
  *Built:* `tests/support/scenario_runner.gd` (`ScenarioRunner`: test-only,
  reads the files, replays `solution` through `connect_link` and CLI
  sessions, returns problems as strings instead of asserting) and
  `tests/scenario/test_scenario_smoke.gd` (scans the folder, so a new
  scenario file is covered with no registration). Beyond the brief it also
  checks that the mission is not already complete at the start and that
  `mission_completed` fires once for the scenario. The harness has its own
  tests in `tests/support/test_scenario_runner.gd`, against deliberately
  broken copies of the M1 fixture.
- [x] **1.21 `Sim` autoload** (`game/sim.gd`). Wraps one `NetworkSim`,
  re-emits signals, loads a scenario by id. It is the only code that reads
  scenario files.
  *Built:* registered in `project.godot` as `Sim`. `load_scenario_id(id)`
  reads `res://scenarios/<id>.json` (the id must be a bare snake_case stem,
  so it can't walk out of the folder) and returns a `LoadResult`; a missing
  file, bad JSON or an invalid scenario returns every problem and leaves the
  current state alone. It re-emits all five `SimEvents` signals and adds
  `scenario_loaded(scenario_id)`, because loading emits no core signals and
  the world needs a cue to build from the views. It forwards the read views
  (`scenario_view`, `device_view`, `objective_states`), `spare_cables`,
  `connect_link`, `disconnect_link`, `ping` and `open_session`; the `set_*`
  config methods are not forwarded, since devices change only through a
  `CliSession`. No `class_name` (it would clash with the autoload name).
  Tests in `tests/game/test_sim.gd` build instances from the script, plus
  one check that the real autoload is registered.
  `Sim.scenario_catalog()` (SPEC §3.2) waits for M2's `summarize_scenario`.

### M1d — 3D world and cabling

- [x] **1.22 Greybox room** (`world/room.tscn`): floor, walls, 2 racks with
  slot markers, 2 desks with desk markers, lighting within the budget in
  SPEC §2.
- [x] **1.23 Player controller:** WASD, mouse look, crouch, interact
  raycast, crosshair target label.
- [x] **1.24 Device model scenes:** greybox `router_2port`, `switch_24`,
  `pc` with ordered socket markers and LEDs.
- [x] **1.25 Room builder** (`world/room_builder.gd`): spawns devices from
  `Sim.scenario_view()` at their markers; assigns socket ids from each
  device's ordered interface list in that view (never from `models.gd`);
  draws the start links; puts a dust cap on each reserved port.
  *Done when:* M1's devices appear in the right racks and desks. Constructing
  the room after scenario load initializes an already-up link's LED green and
  an administratively down link's LED amber.
- [x] **1.26 Cabling interaction** (SPEC §8.2): pick up, plug, reject with
  toast, unplug unlocked, cancel; spare cable count.
- [x] **1.27 Cable rendering + LEDs** initialized from current `device_view`
  snapshots and then updated from `link_changed` and `interface_state_changed`.
  *Done when:* at mission start the R1–S1 link LEDs are amber (R1 Gi0/0 is
  shut down) and turn green after `no shutdown`; plugging PC-B into Fa0/2
  turns its LED green at once (both ends start admin up).

### M1e — Terminal, HUD and game flow

- [x] **1.28 Terminal UI** (`ui/terminal/`): full-screen console bound to a
  `CliSession`; history, Tab, `?`, Ctrl+Z, Esc to close; cosmetic ping
  reveal; acts on `CliResult.action` (`CLOSE_SESSION` now, `OPEN_EDITOR` in
  M3). Opened by interacting with a device's console port or a PC screen.
- [x] **1.29 Mission HUD:** objectives from `Sim.objective_states()` with
  live ticks, locked steps greyed, `detail` text, spare cables; hint on H
  shows the `hint` of the first failing unlocked objective that has one.
- [x] **1.30 Briefing and debrief cards.** Briefing from `scenario_view`;
  debrief from `debrief_view()`.
  *Tests (sim):* `debrief_view` is `null` during play and filled after
  `mission_completed`.
- [x] **1.31 Main menu** with "Start mission" and settings (mouse
  sensitivity, fullscreen, volume). `game/progress.gd` saves completion.
  *Notes from task 1.31:*
  - `ui/main_menu.tscn` (`MainMenu`) is the startup scene. It loads M1 to show
    its title, and Start loads it again from scratch before switching to
    `game/main.tscn`. `game/main.gd` still falls back to loading M1 when no
    scenario is loaded, so the main scene runs on its own from the editor and
    in tests. Task 2.10 replaces the single mission row with mission select.
  - `Progress` is an autoload (`game/progress.gd`, no `class_name`, like
    `Sim`). It starts in memory only and only touches `user://progress.json`
    once `Progress.open()` is called, which the menu does on startup, so tests
    never overwrite a real save. Tests open a temp path and `close()` it after.
  - Settings: `SettingsPanel` (`ui/settings_panel.gd`) writes straight to
    `Progress`, which applies and saves each change. Look sensitivity is a
    multiplier on `Player.BASE_LOOK_SENSITIVITY`, set on the player by
    `game/main.gd`. Volume drives the Master bus.
  - The debrief's Continue goes back to the menu (`main.gd` emits
    `menu_requested`, then switches scenes when it is the running scene).
- [x] **1.32 Art pass (light):** swap greybox for Kenney/Quaternius models,
  Poly Haven textures, simple rack and switch models from Blender.
  *Notes from task 1.32:*
  - Assets are in `assets/` (all CC0 except our own Blender output, sources in
    `assets/CREDITS.md`): Kenney Furniture Kit GLBs, Quaternius Ultimate Modular
    Sci-Fi FBX files, and 1k Poly Haven sets for `concrete_floor_02` and
    `concrete_wall_008` (room) and `metal_plate` (baked into the rack GLB).
  - `room.tscn` floor and walls use the textures with triplanar world-space
    UVs (the shell is `BoxMesh`, so face UVs would stretch).
  - `world/room_dressing.gd` (`RoomDressing`) places the Kenney desks, chairs,
    keyboards, lamps, plants and trash can and the Quaternius columns, shelves
    and crates. It is visual only: no collision, and every anchor and collision
    shape stays in `room.tscn`. Models are placed by bottom-centre, so each
    entry is independent of the pack's origin; Kenney's are about half size.
  - The rack, switch and router are built by `tools/blender/build_models.py`
    (Blender 4.x or newer: `blender --background --factory-startup --python
    tools/blender/build_models.py -- .`) and exported to
    `assets/models/blender/*.glb`. Commit the GLBs when you re-run it. The
    device scenes keep their `Chassis` collision, `Sockets` and `Console`; only
    the box mesh became a `Model` instance, so the models must keep the
    envelope `tests/world/test_blender_models.gd` pins (origin back-bottom-centre
    for devices, floor-centre with the front at z = +0.4 for the rack).
  - Devices mount on the rack's front plane (slot markers at z = 0.4), so they
    stand proud of the rails rather than inside the cabinet.
- [ ] **1.33 Playtest** with `docs/playtest/m1_vlan_ping.md` checklist;
  fix what it finds.

**Exit criteria:** a new player can finish `m1_vlan_ping` from the main
menu without reading the solution; CI green; performance budget met on
the lowest machine available.

---

## M2 — Log triage mission

Goal: `m2_log_triage`. A web server shows signs of attack. The player reads
logs, works out who attacked, how and which account, and files a report.

- [x] **2.1 Log data model** (`sim/logs/`): `LogLine`, `LogFile`,
  `LogFilter` (substring, case-insensitive, regex, `src_ip`).
  `NetworkSim.query_logs`.
  *Tests:* each filter kind; file order kept.
  - `LogLine`/`LogFile` are immutable; lines are numbered from 1, which is what
    report evidence cites. Substring and regex filters test `full_text()` (the
    timestamp, a space, then the text), so `grep` on a timestamp works.
  - A filter that cannot be satisfied (bad regex, empty `src_ip`) is not
    `is_valid()` and matches nothing; callers show the error. An empty
    substring matches every line, as `grep ""` does.
  - `NetworkSim.add_log_file` registers files (refusing an unknown device or a
    repeated `(source, file)` pair); `load_scenario` clears them. Reading `logs`
    from a scenario is task 2.2.
- [x] **2.2 Schema + validator** for `logs` and `report` (SPEC §7.4); update
  `scenario-schema.md`.
  *Tests:* one bad fixture per new rule; reject duplicate `(source, file)` log
  pairs (even when no evidence references them); reject unknown evidence
  source/file pairs, non-integer lines, line 0 and lines beyond the log length;
  accept the first and last valid line, and confirm debrief resolves each
  reference.
  - Also in this task: `ScenarioLoader.log_files` and `load_scenario` install the
    declared logs, so what the validator accepts is not silently dropped.
  - Added rules beyond SPEC §7.4 (documented in `scenario-schema.md`): `file` is
    an absolute path with no spaces; `text`/`t` are one line; `geo` is two
    uppercase letters; `kind` is `ipv4`, `choice` or `text`; `options` needs at
    least two different strings.
  - "Confirm debrief resolves each reference" needs `debrief_view` evidence, so
    that test is written with task 2.8b.
  - The `report` objective type stays "not supported yet" until 2.4, which adds
    its validator rules (field exists, `choice` `equals` is one of `options`)
    with the evaluator, so no half-wired type exists in between.
- [x] **2.3 Report state + `submit_report`** with attempt limits and
  `report_submitted` signal; `scenario_view` gains log descriptors and
  report fields, and `report_view()` gives live attempts left per field.
  *Tests:* correct, wrong, normalization (case, whitespace), out of
  attempts; the views list every log file and field and never contain the
  expected answers.
  - A field's expected answer is the `equals` of its `report` objective, so this
    task also enables that objective type: the validator checks its `field` and
    `equals` (exactly one per field, and every field needs one) and the
    evaluator passes it once the field is solved. `ObjectiveState.Type.REPORT`;
    `detail` reads "N attempts left".
  - Matching trims, ignores case and collapses inner whitespace. A value that
    cannot be an answer (empty text, a bad IPv4, a choice not in the options)
    is refused with `INVALID_VALUE` and costs no attempt, as does any other
    refusal. Only a well-formed wrong answer costs one.
  - `Sim` forwards `query_logs`, `submit_report`, `report_view` and re-emits
    `report_submitted`. The UI tasks (2.7, 2.8) read through those.
- [x] **2.4 Report objectives fail for good.** `ObjectiveState.failed` is true
  once a report field is unsolved with no attempts left; `SimEvents.mission_failed`
  (`scenario_id`, `objective_id`) fires once, the sim then refuses further
  `submit_report` calls, and `debrief_view()` is filled (`completed()` false).
  *Tests:* out of attempts fails for good and emits `mission_failed` once; a
  field solved on its last attempt does not fail; reloading clears the failure.
  - Moved into 2.3: the `report` objective's validator entry and its passing
    evaluation, because a field's expected answer is its objective's `equals`;
    the evaluator would otherwise have mishandled a `report` objective.
  - The mission is over once it has completed or failed, so `submit_report`
    then returns `MISSION_OVER` (a spent field is therefore reported that way
    through `NetworkSim`; `OUT_OF_ATTEMPTS` is `ReportState`'s own refusal).
  - `DebriefView.objectives()` entries gain `failed`. The answers and evidence
    for the failed card come with 2.8b, and the card itself is UI work.
  - `Sim` re-emits `mission_failed`. Nothing in `game/main.gd` listens yet: the
    failed card (2.8b) does.
- [x] **2.5 Server mini shell:** `ls`, `cat`, `grep [-i]`, `tail [-n]`,
  `service <name> status`, `help`, over log files and (later) server files.
  Update `ios-cli.md` with the server shell section.
  *Tests:* parse, output goldens.
  - `ServerSession` and `HostSession` now share the abstract `ShellSession`
    (`submit`); each supplies its prompt and error text. `NetworkSim.open_session`
    returns a `ServerSession` for a server.
  - The shell has no working directory and no `cd` (not in the plan): it stands at
    `/`, `ls` alone lists `/`, and subdirectories end in `/`. `ServerFiles` builds
    one path tree per device from its log paths; M3 adds source files there.
    `NetworkSim.log_paths` lists a device's log files. The validator rejects a
    log path that is also a directory of another.
  - `grep` takes a regular expression (via `LogFilter.regex`, `(?i)` for `-i`) over
    the line as shown. `service <name> status` reads `Server.services`
    (`id`, `port`), which M3 fills, so in M2 it always says "unrecognized service".
  - `edit <file>` is task 3.6.
- [x] **2.6 Server model scene** (`server_1u`) and a SOC desk with a monitor.
  - `world/devices/server_1u.tscn` is a greybox 1U box (one `Socket01` for
    `Ethernet0`, a console port that opens the server shell); the room builder
    maps the catalog model id `server` to it.
  - The room gains a third desk, `Desks/soc_desk`, with `SocMonitor`
    (`world/soc_monitor.tscn`, `Room.soc_monitor()`). The builder calls
    `set_online()` on each scenario load: online only when `scenario_view().logs()`
    is non-empty, when it gets the "SOC monitor" interact label and the
    `soc_monitor` meta. Task 2.7 hooks the viewer onto that meta in `game/main.gd`.
  - The trash can moved to x = -1.0 to clear the new desk.
- [x] **2.7 Log viewer UI:** file list from `scenario_view` log
  descriptors, lines via `query_logs`, scrolling monospace view, filter box
  with match highlight.
  - `ui/log_viewer.gd` (`LogViewer`, `log_viewer.tscn`, a full-screen `CanvasLayer`
    like the terminal) is opened from `game/main.gd` when the player interacts
    with the SOC monitor (`soc_monitor` meta). The mission HUD steps aside while
    it is open, and a debrief that is due waits for it to close.
  - Lines show their file line number (report evidence cites it). The filter keeps
    lines containing the text, ignoring case (`LogFilter.contains_ignore_case`), and
    marks each match; the text stays when you switch files. Lines are drawn
    with `add_text` (BBCode off), so log text can never inject markup. Up/Down pick the
    file, PgUp/PgDn scroll, Esc closes.
  - Regex filtering stays in the server shell's `grep`; the viewer is the simple tool.
- [x] **2.8 Report form UI:** fields from `scenario_view`, attempts left
  and per-field feedback from `report_view`; nothing hard-coded per
  mission.
  - `ui/report_form.gd` (`ReportForm`, `report_form.tscn`, a full-screen `CanvasLayer`).
    It is reached from the log viewer (a "File report" button, or F2, shown only
    when the mission has a report), and `game/main.gd` swaps the two. One row per
    `report_fields()` entry: a box by kind (a choice becomes a list of its
    options), Submit (or Enter), the attempts left and the last answer's feedback.
  - A wrong answer says "Not correct." and the attempts line drops; a value that
    cannot be an answer (empty, bad IPv4, nothing picked) is explained and costs
    nothing; a solved field shows its answer and locks; a spent field says "No
    attempts left". The form refreshes on `report_submitted`.
  - The debrief waits behind an open form like it does behind the terminal.
    Showing the failed card is task 2.8b.
- [x] **2.8b Failed debrief card** (SPEC §7.2 step 6): on `mission_failed`,
  stop play and show the failed objective, the answers and the evidence
  lines from `Sim.debrief_view()`, and Retry / Main menu.
  *Tests (sim):* `debrief_view` has no answers before failure and has the
  answers and `evidence` after.
  *Done when:* running out of attempts on any field shows the card, and
  Retry reloads the mission from its starting state.
  - `DebriefView.report_fields()` (filled for a completed mission too) gives each
    field's `label`, `answer`, `last_value`, `solved` and `evidence`, where each
    evidence entry is `{source, file, line, text}` with the cited log line looked up.
    `ReportState.debrief_rows()` builds it from the scenario's `equals` and
    `evidence`; neither reaches a live view.
  - `MissionCard` gets `Kind.FAILED`: "TICKET FAILED", the objectives with `[!]` on
    the one that failed, the failed objective named in the body, a scrolling
    answers-and-evidence block, and Retry / Main menu (`retry_requested`,
    `menu_requested`). Esc does not dismiss it; Enter picks Retry.
  - `game/main.gd` closes any open window on `mission_failed` and shows the card at
    once; Retry reloads the mission by id (so the briefing shows again), Main menu
    goes to the menu. Nothing is saved on failure.
- [x] **2.9 Write `scenarios/m2_log_triage.json`.** About 150–300 log lines
  mixing normal traffic with an SSH brute force from one IP that ends in a
  successful login. Solution steps use a new `report` step type in the smoke
  test.
  *Done when:* the smoke test passes.
  - `scenarios/m2_log_triage.json` ("Who Knocked?", sequence 2): two servers (`WEB1`
    in rack_a slot 1, `DB1` in slot 2), 193 log lines in three files. In WEB1's
    `auth.log` one address (203.0.113.45, NL) fails 44 passwords across common
    usernames in about three minutes, then is accepted for `deploy`. Lookalikes keep
    the answer from being the name or the noise: a scanner (192.0.2.88, DE) fails five
    times and never gets in, an office admin has one typo, and `deploy` also logs in by
    key from the CI server. The report asks for the attacker IP, the attack type (six
    options, so a guess is not a coin flip) and the compromised account, each with
    evidence lines. Three attempts per field.
  - New solution step `{ "report": { "field", "value" } }`: validator rules
    (`_check_solution_report`, the step kinds message now names all three),
    `ScenarioRunner._apply_step`, and the schema reference.
  - `tests/scenario/test_m2_log_triage.gd` pins what makes it fair (one heavy-failure
    address that then gets in, the lookalikes, evidence text, no answer in any live
    view); the smoke test picks the file up on its own.
  - Folded in from the Codex review of the failed card: it now lets Tab and the arrow
    keys reach its buttons (`MissionCard.blocks_key`), and Enter or Space picks the
    button with focus, so a keyboard-only player can choose Main menu.
- [x] **2.10 Mission catalog + select screen.** Core
  `summarize_scenario`; `Sim.scenario_catalog()` reads every file in
  `res://scenarios/` and returns summaries sorted by `sequence`; the screen
  locks a mission until the previous `sequence` is completed in saved
  progress.
  *Tests:* summaries for valid files; invalid files skipped; a duplicate
  `sequence` across files is reported and both files are left out.
  - `NetworkSim.summarize_scenario(data, file_id)` (static) validates the whole file
    like `load_scenario` and returns a `ScenarioSummary` (`source`, `id`, `title`,
    `sequence`, `errors`, `ok()`). An invalid file gets its `errors` and no title,
    where SPEC §3.3 said `null` plus errors, so a caller always has something to
    report.
  - `ScenarioCatalog.build()` (pure) sorts the valid summaries by `sequence`, drops
    invalid files and every file that shares a `sequence`, and lists why in
    `problems`; `ScenarioCatalog.is_locked()` says a mission waits for the one
    before it in the list, not for any earlier one.
  - `Sim.scenario_catalog()` reads every `*.json` in the scenario folder and logs
    the problems with `push_warning`; `Sim.catalog_problems()` returns them.
  - `MainMenu` draws one row per mission (title, "Completed" / "Not started" /
    "Locked", Start). `start_mission(id)` refuses a locked or unknown mission, and
    the menu no longer loads a mission just to read its title. It asks
    `Sim.is_mission_locked()` for the lock rule rather than calling the catalog
    class itself (Codex review). Completing a mission
    already saves through `Progress`, so the next one unlocks on the next visit.
- [ ] **2.11 Threat map (should-have):** 2D world map, arcs from `geo`
  countries for lines with `src_ip`; click to jump to the line in the log
  viewer. Pure UI over `query_logs`.
- [ ] **2.12 Playtest** with `docs/playtest/m2_log_triage.md`.
  - Checklist written (`docs/playtest/m2_log_triage.md`) and a first scripted run done
    under Xvfb (`docs/playtest/results/m2_log_triage/PLAYTEST.md`): 25 checks passed
    and it found three small UI problems, all fixed with tests (a clipped file list
    in the log viewer, green ticks on the failed card, and a spare-cable line and
    hint prompt on a mission that has neither). Left unticked, like 1.33, until a human
    does the new-player run and the lowest-spec performance check.

**Exit criteria:** M2 playable after M1 from mission select; CI green.

---

## M3 — Web patch mission

Goal: `m3_web_patch`. A web server has a SQL injection in its login page and
a reflected XSS in its search page. For each one, the player proves the
exploit with `curl` from a PC, patches the code, and proves the exploit now
fails.

- [x] **3.1 Server files + patch regions** (`sim/web/`): files stored as
  prefix + region + suffix per vuln; `read_file`, `patch_views`,
  `write_patch` (bumps `patch_rev`), `patch_applied` signal; `device_view`
  exposes server `services` metadata but redacts `files`, `vulns`, `accept`
  regexes, fixtures, and `exploit` metadata.
  *Tests:* read; patch replaces only the region; a patch that changes the
  line count keeps prefix and suffix intact and `patch_views` reports the
  new line range; `patch_rev` increments per save; unknown vuln; signal;
  `device_view` on a server excludes `files`, `vulns`, `accept` patterns,
  fixtures, and `exploit` metadata.
  - Done: `SourceFile` (prefix/region/suffix lines, at most one region, keeps its
    starting region text for the 3.9 debrief), `Vuln` (with `from_entry` for the
    3.3 loader) and `PatchView` in `sim/web/`; `Server.files`/`vulns` are typed.
    `NetworkSim` gains `add_source_file`, `add_vuln`, `source_paths`, `read_file`,
    `patch_views`, `write_patch` and `patch_rev` (-1 when unknown, for 3.4/3.5).
    Log and source files share one set of paths per device. Every save bumps
    `patch_rev`, even with unchanged text. A trailing newline in saved text only
    ends the last line, and an empty save leaves one empty line to type on.
    `DeviceView.services()` copies only `id`, `port` and `root`. `Sim` wraps
    `read_file`, `patch_views`, `write_patch` and re-emits `patch_applied`.
    The loader still rejects `files`/`vulns`/`services` until 3.3.
- [x] **3.2 Patch matcher** (`sim/web/patch_matcher.gd`): normalization
  (strip comments and whitespace outside string literals) + anchored
  full-match against `accept` regexes.
  *Tests:* normalization keeps string contents; comment markers inside
  strings are kept; full match only (extra statements fail); every
  `accept_fixtures` / `reject_fixtures` entry in SPEC §7.5 behaves as listed.
  - Done: `PatchMatcher.normalize`, `is_accepted` and `compile` (anchors with
    `\A(?:…)\z`, and the bare pattern must compile too, so `a)|(b` can't slip
    out of the anchors). Backslash escapes inside strings are honoured; an
    unterminated string is kept and an unterminated block comment dropped.
    Whitespace goes even between words (`return $x` → `return$x`), so accept
    patterns are written without it, as the SPEC's are. The SPEC's `sqli_login`
    vuln is copied verbatim to `tests/web/fixtures/spec_sqli_login_vuln.json`.
- [x] **3.3 Schema + validator** for `files`, `services`, `vulns`
  (SPEC §7.5): compile regexes; region inside the file; reject a scenario
  whose region starts accepted, whose accept fixture fails, or whose reject
  fixture passes; update `scenario-schema.md`; reject duplicate or overlapping
  patch regions for the same device/file before state construction.
  *Tests:* one bad fixture per rule, including identical and partially
  overlapping ranges; accept regions in separate files.
  - Done: `ScenarioValidator` checks server `files`, `services` and `vulns`
    (hosts get "only servers have …"), and `ScenarioLoader` now installs them
    (services as `{id, port, root}`, files as `SourceFile`s, vulns via
    `Vuln.from_entry` with their regions marked). Every vuln key is required
    except `reject_fixtures`; `accept_fixtures` needs at least one entry, `kind`
    is `sqli` or `xss`, and the exploit's two bodies must differ. Since
    `SourceFile` holds one region, any second region in a file is rejected, not
    only overlapping ones (identical, overlapping and apart each get their own
    message naming both vulns). Source paths share the device's tree with its
    logs. Fixtures and the starting region are judged only when every `accept`
    pattern compiles. Tests: `tests/scenario/test_validator_m3.gd` and
    `test_loader_m3.gd` on the new `fixtures/valid_m3.json`. The `patch`/`http`
    solution steps still wait for 3.8.
- [x] **3.4 Simulated HTTP + HTTP log** (`NetworkSim.http_request`,
  SPEC §7.6).
  *Tests:* unreachable (each ping fail reason maps to a curl error); no
  service; normal route; exploit vs patched response; raw and
  percent-encoded payloads match the same way; each request is logged with
  the right target device and outcome.
  - Done: `HttpUrl` (`sim/web/http_url.gd`) parses `[http://]<ipv4>[:port]/<route>?<query>`;
    the scheme is optional as in curl, a fragment is dropped, the route and every
    query key and value are percent-decoded (`+` is a space in the query only) and
    a repeated key keeps its last value, as PHP does. `HttpResult` (`outcome`
    NORMAL/VULNERABLE/PATCHED/ERROR, `status`, `body`, curl-style `error`,
    `dst_device`, `vuln_id`, `fail_reason`) and `HttpLogEntry`. Curl errors:
    `(1)` another scheme, `(3)` no host or a bad port, `(6)` a host name (no DNS),
    `(7) … Network is unreachable` for NO_IP/NO_GATEWAY/WRONG_SUBNET, `(7) … No route
    to host` for NO_ROUTE/ACL_DENIED, `(28) … Connection timed out` for the rest,
    and `(7) … Connection refused` when the device that answered (the ping's last
    hop) has no service on the port, including a PC or router. `vuln_id` is set
    only when the request carried that vuln's exploit payload, so plain page
    requests never touch `exploit_test`. `NetworkSim` gains `http_request`,
    `http_log` (copies, cleared on load) and `vuln_patched`; every request from a
    host or server is logged, even a bad URL, then `http_requested(src_id, vuln_id,
    outcome)` fires and objectives are re-checked; a router or unknown source is
    refused and not logged. `Sim` re-emits `http_requested`. Tests:
    `tests/web/test_http_url.gd`, `tests/core/test_network_sim_http.gd`.
- [x] **3.5 `vuln_patched` and `exploit_test` objective types**,
  re-evaluated on `patch_applied` and `http_requested`.
  *Tests:* `vuln_patched` pass/fail; `exploit_test vulnerable` passes only
  after a vulnerable response from `from`; `exploit_test patched` fails
  until a patched response is logged after the fix, and fails again if the
  latest request was from before the patch; patch → curl → break → re-patch
  with no new curl fails (stale `patch_rev`); a request to a different
  server with the same vuln id doesn't count.
  - Done: the validator takes both types (`device` a server, `vuln` one of its
    vulns, `from` a PC, `expect` `vulnerable`/`patched`); a vuln named on a
    server whose `vulns` list or config is malformed is not flagged on top of
    that. `ObjectiveState.Type` gains `VULN_PATCHED` and `EXPLOIT_TEST`, and the
    evaluator sets `detail` for the steps still to do (see
    `scenario-schema.md`). With `order`, patching before proving the exploit
    leaves the fix locked, and the player has to put the bug back to prove it,
    which is the intended teaching order. Tests:
    `tests/scenario/test_validator_m3_objectives.gd`,
    `tests/scenario/test_objectives_m3.gd`.
- [x] **3.6 `curl` on the PC shell** and `edit <file>` on the server shell.
  `edit` returns `ShellAction.OPEN_EDITOR` with the device id and path
  (SPEC §5); the terminal UI opens the editor. The host/server tokenizer accepts
  double-quoted arguments.
  *Tests:* parse (including a quoted URL with spaces and single quotes),
  output goldens, and `edit` returning the action and path (unknown file →
  error, no action).
  - Done: the quoted-argument tokenizer was already in place from 1.15/2.5.
    `curl <url>` (`HostCommands`, `CliFormatters.curl`) prints the body or curl's
    error line; an unquoted URL with spaces, an option or no URL prints the usage
    and sends nothing. `edit <file>` (`ServerCommands`) returns
    `CliResult.open_editor(device, path)` for a source file, with
    `CliResult.editor_device`/`editor_path` to split `action_arg`; a log is
    read-only, and a directory or a missing file fails, all with no action.
    `ServerFiles` now lists source files next to logs, so `ls`/`cat`/`grep`/`tail`
    read them as written and follow saved patches. The terminal emits
    `editor_requested(device_id, path)` for 3.7 to open the editor. Tests:
    `tests/cli/test_curl_command.gd`, `tests/cli/test_edit_command.gd`, and a
    terminal test.
- [x] **3.7 Code editor UI:** `CodeEdit` with line numbers, basic PHP
  highlighting; reads `Sim.read_file` + `Sim.patch_views`; lines outside
  the patch regions locked and shaded,
  Save → `Sim.write_patch`, hint on a rejected patch, unsaved-changes guard
  on close.
  - Done: `PatchEditor` (`ui/patch_editor.gd`/`.tscn`, a CanvasLayer above the
    terminal) wraps a `CodeEdit` with line numbers and a `CodeHighlighter` for PHP
    (keywords, strings, `//`/`#`/`/* */` comments, numbers, function calls). It
    reads `Sim.read_file` and `Sim.patch_views`. Lines outside the region are
    shaded and an edit that changes one (or joins the region onto one) is undone
    at once, with a status line saying so; Enter at the end of the last locked
    line before the region grows the region. Ctrl+S saves through
    `Sim.write_patch`, then asks the new `Sim.vuln_patched` (a yes/no, never the
    patterns) and shows "accepted" or the vuln's hint; the locks follow the saved
    region's new line range. Esc with unsaved changes warns once, a second Esc
    discards. A file with no region opens read-only. `main.gd` opens it on the
    terminal's `editor_requested`, hiding the terminal with the new
    `Terminal.suspend()`/`resume()` so its session and transcript survive. Tests:
    `tests/ui/test_patch_editor.gd` (`main.gd` wiring is untested, as before).
- [x] **3.8 Write `scenarios/m3_web_patch.json`** with `login.php` (SQLi →
  prepared statement) and `search.php` (XSS → `htmlspecialchars`). Per
  vuln: ordered `exploit_test vulnerable` → `vuln_patched` →
  `exploit_test patched`. The smoke test uses the new `http` and `patch`
  solution steps, and also checks that patching without any `curl` leaves
  the `exploit_test` objectives failing.
  *Done when:* the smoke test passes.
  - Done: "Patch Tuesday" (sequence 3): WEB1 (10.0.10.5) and PC-1 (10.0.10.20)
    pre-cabled through S1 in VLAN 1, so the mission is about the code, not the
    network. Six objectives in one order (`order` 1–6), SQLi first, then XSS,
    because `order` can't express two independent chains. The briefing prints
    both curl commands and both `edit` commands; a test runs them through the
    real PC and server shells. Each vuln has extra `reject_fixtures` for the
    obvious non-fixes (commented-out code, `addslashes`, `prepare` on the
    concatenated string, `strip_tags`, `str_replace`, deleting the output).
    The validator accepts `{device, patch: {vuln, text}}` (a server and one of
    its vulns) and `{device, http}` (a PC and a URL curl can send) and a device
    step has exactly one of `commands`/`patch`/`http`. `ScenarioRunner` replays
    them through `write_patch` (failing a save that isn't an accepted fix) and
    `http_request` (failing only on a curl error). Shortcut tests in
    `tests/scenario/test_m3_web_patch.gd`: patching with no curl, plain page
    requests, a retest before the last save, breaking the fix again, and XSS
    before the login page. The debrief is plain text until 3.9.
- [x] **3.9 Debrief content:** explain each vuln, show the before/after
  diff (from `debrief_view()`), and link to OWASP pages.
  - Done: vulns gain two optional keys, `explain` and `learn_more` (`{label,
    url}` links, https only), checked by the validator and loaded onto `Vuln`.
    `DebriefView.patches()` holds, per vuln, its kind, file, explanation, links,
    starting and last-saved region text, whether that is an accepted fix, and a
    diff from the new pure `LineDiff` (`sim/web/line_diff.gd`, LCS by line,
    `"  "`/`"- "`/`"+ "` markers). Like the rest of the debrief it is a snapshot
    taken when the mission ends. `MissionCard` adds the patch block (in a
    monospaced font) to its scrolling area and a row of `LinkButton`s, which
    open in the player's browser; `patch_text` and `patch_links` are static and
    golden-tested. `m3_web_patch.json` now carries an explanation and two OWASP
    links per vuln (the attack page and the prevention cheat sheet), and its
    `debrief` text is the shared lesson. I have not seen the card in a windowed
    build.
- [ ] **3.10 Playtest** with `docs/playtest/m3_web_patch.md`. Any bypass
  found becomes a `reject_fixtures` entry.
  - Checklist written (`docs/playtest/m3_web_patch.md`) and a first scripted run done
    under Xvfb (`docs/playtest/results/m3_web_patch/PLAYTEST.md`): 90 checks passed
    after fixes for four problems, each with tests: terminal history is now kept per
    device across close and reopen, fixing before proving now says how to get back
    and WEB1 keeps `.bak` copies of the original code, eight common correct fixes
    that were refused are now accepted (with reject fixtures for each near miss), and
    the HUD redraws on a save or a request. Left unticked, like 1.33 and 2.12, until a
    human does the new-player run and the lowest-spec performance check.

**Exit criteria:** all three missions playable in sequence; CI green.

---

## R1 — v1 release

- [ ] **R.1 Export presets** for Windows, Linux and Web. Web build tested in
  Chrome and Firefox.
  - Presets, `tools/export_all.sh`, `tools/web_smoke.js` and
    `tests/game/test_export_presets.gd` done; results in `docs/release/r1_exports.md`.
    All three export cleanly. The Linux build boots to the menu with all missions,
    and the web build passed in Chromium (boot, mission start, saved settings across
    a reload). Left unticked until the web build is checked in Firefox and the
    Windows build is run on Windows; neither was possible in the container.
- [ ] **R.2 Performance pass** on the target spec (SPEC §2). Record fps per
  mission in `docs/perf.md`.
  - `tools/perf/perf_run.gd` and `docs/perf.md` done. Every budget item that doesn't
    depend on the GPU is met: at most 164 draw calls (limit 300), 12.6k triangles
    (limit 200k) and 505 MB RAM (limit 1.5 GB), with no real-time shadows. The room
    no longer renders behind the full-screen terminal, editor, log viewer and report
    form, which cut those screens' frame time by about 3x in software rendering.
    Left unticked until the fps columns are filled in on HD 4000-class hardware.
- [x] **R.3 CI release job:** on a version tag, build all three exports and
  attach them to a GitHub release.
  - [PR #35](https://github.com/jimjamscott22/netsec-3d-simulator/pull/35)
    added the release workflow, shared Godot setup and archive packaging.
    Pull requests and manual runs produce build artifacts. Version-tag pushes
    can publish a release.
  - The tagged workflow passed tests, exports, Chromium smoke and publication
    for [v1.0.0-rc.1](https://github.com/jimjamscott22/netsec-3d-simulator/releases/tag/v1.0.0-rc.1).
    Verified all published SHA-256 checksums and archive contents. The published
    Linux executable started headlessly. Running the Windows build on Windows
    remains part of R.1.
- [ ] **R.4 Host the web demo** (itch.io or GitHub Pages; see SPEC §11).
  - The owner chose GitHub Pages. `release.yml` deploys the smoke-tested web
    build on a stable version tag, or on a manual run with "Deploy the web demo"
    ticked; pre-release tags and pull requests don't deploy. The build passed
    `tools/web_smoke.js` served from a sub-folder, as on a Pages project site.
    Details and the one-time setup in `docs/release/r4_web_demo.md`. Left
    unticked until Pages is turned on and a run has put the demo live.
- [x] **R.5 README:** pitch, GIF of the M1 cabling + ping, architecture
  diagram, how to run tests, credits for free assets and their licenses.
  - `docs/media/m1_cabling_ping.gif` (2.8 MB) is recorded in the game by
    `tools/capture/make_readme_gif.sh`, which drives `tools/capture/readme_gif.gd`
    in Movie Maker mode: the player cables PC-B, configures R1 from its console,
    pings PC-B and gets the debrief (the switch's VLAN setup is applied before the
    clip). The README also gained play and download links, a Credits section and
    an up-to-date status, test commands and layout. `tests/tools/test_readme.gd`
    checks the GIF and that every source in `assets/CREDITS.md` is credited.
- [x] **R.6 Credits screen** listing asset sources and licenses.
  - `ui/credits_panel.gd` (`CreditsPanel`), opened by a Credits button beside
    Settings on the main menu (one row, so the menu is no taller and
    `tools/web_smoke.js` still finds the mission rows). It lists every asset
    with its source link and license, then the Godot license
    (`Engine.get_license_text()`) and Godot's third-party components, and the
    Cisco disclaimer. `tests/ui/test_credits_panel.gd` checks it links every
    source in `assets/CREDITS.md`.

**Exit criteria:** tagged `v1.0.0` release with three builds and a public
web demo.

---

## M4 — Remote access and routing (post-v1)

`m4_remote_access`. Commands from `ios-cli.md` (Remote access and routing).

- [x] **4.1** `enable secret` (hashed in running-config), `username … secret`.
  - `NetworkSim.set_enable_secret`/`set_user_secret`/`remove_user`, the
    `enable secret`, `username … secret` and `no` forms on routers and switches,
    and hashed `username` lines in `show running-config`. The scenario `users`
    key stays an M4 placeholder until the mission needs it (4.4/4.5).
- [x] **4.2** `ip domain-name`, `crypto key generate rsa`, `line vty 0 4`,
  `transport input ssh`, `login local`.
  - `NetworkSim.set_domain_name`/`generate_rsa_key`/`set_vty_option`, `VtyLine`
    (16 per router and switch), the commands and `no` forms, and
    `ip domain-name` plus the `line con 0`/`line vty` blocks in
    `show running-config` (the M1 goldens gained the default line blocks).
    `crypto key generate rsa` doesn't ask for a modulus; it always makes 1024 bits.
- [x] **4.3** `ip route` + `show ip route`; static routes in the resolver's
  longest-prefix match.
  - `NetworkSim.add_static_route`/`remove_static_route`, router-only
    `ip route` and `no ip route <net> <mask> [<next-hop>]` with the IOS error
    strings, and `CliFormatters.ip_route` (codes block, gateway of last resort,
    classful "subnetted" headers, C/L/S/S*, extra next hops as continuation
    lines). The resolver already did the longest-prefix match (task 1.8), so
    it gained a test, not code.
- [x] **4.4** `ssh -l <user> <ip>` and the `ssh` objective type, with each
  missing precondition reported precisely.
  - `SshResult`, `NetworkSim.ssh_check`/`ssh_login`, and `ssh -l` on IOS
    (PRIV_EXEC) and the PC shell: the password prompt, then the far end's CLI
    nested in the terminal (`CliSession.start_ssh`, `in_ssh`) until `exit`,
    with each client's real messages. Over SSH, `enable` without an enable
    secret prints `% No password set`.
  - The `ssh` objective (`ObjectiveState.Type.SSH`, `ssh_reason`, a `detail`
    naming what is missing) and hints keyed on SSH reasons;
    `ScenarioView.hints()` now gives reason names.
- [ ] **4.5** A second router model if the mission needs two routed
  segments; scenario + smoke test + playtest.
  - No new model: R2 is a second `router_2port` in rack B, with PC-B cabled
    straight to it. `scenarios/m4_remote_access.json` ("Remote Hands"): static
    routes both ways between 192.168.10.0/24 and 172.16.20.0/24 over a /30,
    then SSH to R2 as BRANCH for netadmin. Objectives `ping` (`to_device` PC-B,
    `via` R2), `config` (R2's hostname) and `ssh`; hints for `NO_ROUTE` and
    each SSH reason. Hosts and cables are locked and there are no spare cables;
    shortcut tests in `tests/scenario/test_m4_remote_access.gd`.
  - Checklist `docs/playtest/m4_remote_access.md` and a first scripted run
    (`docs/playtest/results/m4_remote_access/PLAYTEST.md`). It fixed the HUD
    repeating the SSH address and the mission card running off a 720p screen
    (M3's debrief too): the card now shrinks its report block to fit, checked
    for every mission by `test_every_briefing_and_debrief_fits_a_720p_screen`.
  - Stays unticked until a human does the new-player run and the lowest-spec
    performance check, like 1.33, 2.12 and 3.10.

## M5 — NAT and ACLs (post-v1)

`m5_nat_acl`. Commands from `ios-cli.md` (NAT and ACLs).

- [x] **5.1** Standard ACLs + `ip access-group in|out`; `ACL_DENIED` in the
  router pipeline; `show access-lists`.
  - `AclEntry` (`sim/devices/acl_entry.gd`), `Router.acls`,
    `Interface.acl_in`/`acl_out`, `NetworkSim.add_acl_entry`/`remove_acl`/
    `set_access_group`, the `<acl-std>` argument type, and `access-list`
    (`any`, `host`, a bare address or address plus wildcard), `no access-list`
    (the whole list, as on IOS), `ip access-group <n> in|out` and
    `show access-lists`; ACL lines in `show running-config`;
    `DeviceView.acls()` and each interface's `acl_in`/`acl_out`.
  - The resolver checks the inbound list on arrival and the outbound list
    after the route lookup and once L2 delivery would succeed, so link and VLAN
    faults are reported first (a router's own packets skip its outbound lists);
    the reply is now sourced from the pinged address, so a router answering
    for another of its interfaces is filtered by that address.
  - No scenario `acls` config yet: `m5_nat_acl` (5.5) adds it if a mission
    starts with lists in place.
- [x] **5.2** `ip nat inside|outside`, `ip nat inside source static`;
  NAT order of operations; `show ip nat translations`.
  - `NatRule` (`sim/devices/nat_rule.gd`, with `NatRule.Role`),
    `Router.nat_rules`, `Interface.nat_role`,
    `NetworkSim.add_static_nat`/`remove_static_nat`/`set_nat_role` (one-to-one:
    `NAT_LOCAL_IN_USE`, `NAT_GLOBAL_IN_USE`, `NO_MATCHING_NAT`), the
    commands with IOS's messages, `show ip nat translations`, NAT lines in
    `show running-config`, `DeviceView.nat_rules()` and each interface's
    `nat_role`.
  - The resolver tracks the packet's source and destination: outside→inside
    rewrites the destination after the inbound ACL and before routing,
    inside→outside rewrites the source after routing and before the outbound
    ACL. The router answers for a global address in an outside interface's
    subnet; its own pings are not translated and there is no hairpinning. The
    reply goes to the source the far end saw, so both round trips work
    (`tests/net/test_nat.gd`, with a mutation check that the ACL/NAT order is
    pinned).
  - No scenario `nat` config yet, as with ACLs: 5.5 adds it if the mission
    starts with mappings in place.
- [x] **5.3** `no_ping` objective type with required `expect_reason`;
  validator enforces pairing with a `ping` objective.
  - `ObjectiveState.Type.NO_PING`: passes only while the ping fails with
    exactly `expect_reason`. A ping that gets through reads "still reachable"
    (and, since the M2 bonus, one whose request arrives and only the reply is
    lost reads "still gets there; only the reply is lost", with no hint);
    a failure for another reason (a pulled cable, a shut port) reports that
    reason and its hint, so breaking the network never passes it.
  - The validator checks `expect_reason` against the `FailReason` names and
    requires a `ping` objective that shares the `no_ping`'s `from` or `to_ip`.
    `FUTURE_OBJECTIVES` is now empty.
  - Tests: `tests/scenario/test_validator_m5.gd`,
    `tests/scenario/test_objectives_m5.gd`.
- [x] **5.4** Static-NAT round-trip connectivity test.
  - `tests/net/test_nat_round_trip.gd`: PC-A behind R1 (NAT), a provider
    router ISP with no route back to 192.168.10.0/24, and SRV behind ISP.
    Without NAT the reply dies at ISP (`NO_ROUTE`); with a static mapping
    PC-A reaches SRV and SRV reaches PC-A at its global address, both on an
    outside subnet (R1 answers for it) and as a block ISP routes to R1. The
    private address stays unreachable from outside, and an ACL at the
    provider edge sees only the global address. Single-router cases are in
    `tests/net/test_nat.gd` (task 5.2).
- [ ] **5.5** Scenario + smoke test + playtest. Optional: add an "ACL-block
  the attacker" bonus objective to M2.
  - `scenarios/m5_nat_acl.json` ("Front Door"): R1 (EDGE) and S1 in rack A,
    the provider router ISP and WEB (198.51.100.10) in rack B, staff PC-A and
    guest PC-B on the desks. ISP has no route to 192.168.10.0/24, so PC-A needs
    the static mapping to 203.0.113.10 and the inside/outside roles; then a
    standard ACL on R1 blocks PC-B. Objectives: `ping` PC-A to WEB and WEB to
    203.0.113.10 (`to_device` PC-A, `via` R1), and `no_ping` PC-B to WEB
    (`ACL_DENIED`, `at` R1). Hints for `NO_ROUTE`, `HOST_UNREACHABLE` and
    `ACL_DENIED`. Hosts and cables are locked; no spare cables. No scenario
    `acls`/`nat` start config was needed. Shortcut tests in
    `tests/scenario/test_m5_nat_acl.gd`.
  - ISP starts with an enable secret the player doesn't have: with it open, NAT
    and a route back on ISP passed every objective with no NAT on R1 (found in
    code review). As a second guard, `no_ping` gained an optional `at` (the
    device where the drop must happen), so an ACL on ISP would not pass the
    guest objective either. Its detail for a failure of another kind now reads
    "unreachable for another reason" (it read "for the wrong reason", which
    blamed the player at the mission's start). The debrief was cut to fit 720p.
  - Checklist `docs/playtest/m5_nat_acl.md` and a first scripted run
    (`docs/playtest/results/m5_nat_acl/PLAYTEST.md`); M5 room views in
    `docs/perf.md` and `tools/perf/perf_run.gd`.
  - Stays unticked until a human does the new-player run and the lowest-spec
    performance check, like 4.5.
  - The optional M2 bonus is done. Objectives take `"bonus": true` (the
    mission completes without them, a lost one never fails it, and one never
    holds back another's lock; "Bonus: " on the HUD and the debrief). Routers
    can start with access lists (`acls`, interface `acl_in`/`acl_out`).
    M2 now has EDGE (R1, rack A slot 4) between web1 (198.18.10.10) and the
    provider: ISP, PROVIDER-SW, a customer router (CPE) and two neutral
    servers in rack B, INET1 (203.0.113.80/26 on an ISP subinterface, another
    user) and INET2 (the attacker, 203.0.113.45/30 behind CPE).
    Bonus objectives: `no_ping` INET2 → web1 (`ACL_DENIED` at R1) and `ping`
    INET1 → web1 via R1, both `order` 2 after the attacker-IP report (`order`
    1). Guards, each a test in `tests/scenario/test_m2_bonus.gd`: before the
    report the bonus is locked, so trying `deny host` entries one by one
    can't reveal the attacker through the tick; ISP (enable secret) takes
    traffic from our side only from web1's address (`acls` 1 is a lone
    `permit host 198.18.10.10`), so pinging or SSHing log addresses from EDGE
    can't single out the attacker's host either, whatever address EDGE gives
    Gi0/1 (a list that denied only .2 was dodged on .3, found in review;
    servers have no ping, and the switch can't ping). Review then showed that
    re-addressing Gi0/1 as web1 plus a static NAT whose global is the old
    transit address brought ISP's replies back to EDGE: in a stateless model
    any round trip web1 makes, EDGE can copy. So no round trip from our side
    to the attacker exists at all: ISP's subinterface toward CPE has an
    outbound `deny any` (`acls` 2), which also hides CPE's address next to
    the attacker; the attacker's packets still reach web1, and the no_ping
    detail for a lost reply now reads "still gets there; only the reply is
    lost" (`PingResult.reply_failed`). Blocking the attacker's whole /24, or
    leaving out `permit any`, cuts off INET1; a shut port or a bogus route is not a
    block. `tools/playtest/drive_mission.gd` gained `@report`, and
    `tools/playtest/m2_log_triage.txt` replays the mission with the bonus.
    Known residue (parked): after the same re-addressing, INET1 (in the
    attacker's /24, so a /24 block cuts it off) answers EDGE, so a full scan
    of 203.0.113.0/24 would show that network is live.

---

## M6 — Rogue DHCP (post-v1)

`m6_rogue_dhcp`, "Wrong Turn": a home router hands out addresses on the staff
network, and the player stops it with DHCP snooping. The rules, layout and
known shortcuts are in the
[design](superpowers/specs/2026-12-27-m6-rogue-dhcp-design.md).

- [x] **6.1 DHCP servers and leases (sim).** `DhcpPool`, `DhcpLease` and
  `DhcpResult` in `sim/devices` and `sim/net`; `Router.dhcp_pool` and its
  bindings; `Host.dhcp`, its lease and a display-only MAC;
  `NetworkSim.dhcp_renew`, `dhcp_release` and the read-only `dhcp_check`.
  Server search floods through `L2`; `answers_first`, then device id, decides.
  `set_host_network` ends a lease. Scenario keys for a router's pool and a
  host's `dhcp: true`, with validation; the loader gives DHCP hosts their first
  lease once every device and link exists. `locked` still allows renewing.
  *Done when:* tests cover two servers (the rogue wins), a server in another
  VLAN, a full pool, excluded addresses, renewing to the same address, no
  server, a cable down, and every validation error; loading a scenario twice
  gives the same leases.
  - The search is `Dhcp` (`sim/net/dhcp.gd`); `NetworkSim.host_mac` gives the
    display-only MAC. A pool serves only through a router interface with the
    pool's own network and mask. A server with no free address stays silent, so
    the next one answers; it also skips addresses that something on its network
    already uses. A release the server can't hear leaves its binding.
  - Tests: `tests/net/test_dhcp.gd`, `tests/scenario/test_scenario_dhcp.gd`.
- [x] **6.2 DHCP commands.** PC shell: `ipconfig /all`, `/release`, `/renew`,
  with Windows' wording for a static adapter, a disconnected one and a timeout.
  IOS routers: `show ip dhcp binding` in user EXEC, and the pool in
  `show running-config`. Update `ios-cli.md`.
  *Done when:* parse, state and golden tests pass, and `ipconfig` output for
  static hosts is unchanged.
  - A successful `/release` or `/renew` prints the adapter as `ipconfig` does.
    The pool's `answers_first` is a sim rule, so running-config leaves it out.
  - Tests: `tests/cli/test_dhcp_commands.gd`.
- [x] **6.3 DHCP snooping.** `ip dhcp snooping`, `ip dhcp snooping vlan <n>`,
  `ip dhcp snooping trust` and their `no` forms on switches; offers dropped on
  untrusted ports; the binding table; `show ip dhcp snooping`,
  `show ip dhcp snooping binding` and running-config lines;
  `DeviceView` `dhcp_snooping` (enabled, VLANs, trusted ports). Update
  `ios-cli.md`.
  *Done when:* tests show the rogue blocked with only the right port trusted,
  the real server blocked with none trusted, no effect until both global and
  VLAN commands are set or in another VLAN, existing leases kept, and pings
  never affected.
  - `L2.find(..., dhcp_offer)` drops the offer and lists the switches crossed
    (`L2Hop`). `Dhcp.hears` ignores snooping, so 6.4 can tell "blocked" from
    "not there". Scenarios can't start with snooping on: no mission needs it.
  - Tests: `tests/net/test_dhcp_snooping.gd`, `tests/cli/test_snooping_commands.gd`.
- [x] **6.4 `dhcp_lease` objective.** `ObjectiveState.Type.DHCP_LEASE` with
  `from` and `server`, passing only if a renew now would get `server` again; the
  four `DHCP_*` reasons as hint keys; `config` paths under `dhcp_snooping`,
  including a list of port names. Update `scenario-schema.md`.
  *Done when:* each reason has a test, shut / renew / `no shutdown` does not
  pass, and the HUD shows the matching hint.
  - `NetworkSim.lease_check` returns a `LeaseCheck`; the HUD names a wrong server
    by its address, as `ipconfig /all` does, so finding the device is left to the
    player. Tests: `tests/scenario/test_objectives_m6.gd` (fixture `valid_m6.json`).
- [ ] **6.5 Mission, smoke test and playtest.** `scenarios/m6_rogue_dhcp.json`,
  one test per shortcut in the design's table, a scripted run
  (`tools/playtest/m6_rogue_dhcp.txt`), the checklist
  `docs/playtest/m6_rogue_dhcp.md`, room views in `docs/perf.md`, and
  `CHANGELOG.md`, README and SPEC §7.1.
  *Done when:* the smoke test and every shortcut test pass, both cards fit
  1280×720, and a human has done the new-player run and the lowest-spec check.
  - Built, with a first scripted run (`docs/playtest/results/m6_rogue_dhcp/`).
    Open: the human new-player run and the lowest-spec check.
  - The HUD no longer names the rogue server: a wrong-server lease reads "a
    renew now would not get it from R1", so the diagnosis is the player's.
  - Six missions scroll in the menu, so it now opens on the next one to play.

**Exit criteria:** the mission can be finished only by snooping VLAN 10 with
R1's port as the one trusted port.

---

## M7 — ARP spoofing (post-v1)

`m7_arp_spoof`, "Middleman": a box added at reception quietly relays staff
traffic, and the player shuts it out with Dynamic ARP Inspection. The rules,
layout and known shortcuts are in the
[design](superpowers/specs/2026-12-29-m7-arp-spoofing-design.md); read it with
these tasks. Each task is test-first and one commit, ticks its box, and passes
the purity check and the full suite. New sim files: `sim/net/arp.gd` (`Arp`),
`sim/net/arp_result.gd` (`ArpResult`), `sim/devices/arp_acl_entry.gd`
(`ArpAclEntry`).

**Where it is most likely to go wrong** (each has a test below): a MAC copied
from `arp -a` in Windows form; a filter naming a list that no longer exists;
`arp -a` on a PC with no address; the same entry typed twice; snooping turned
off and on again, which empties the bindings until the PCs renew.

- [x] **7.1 ARP and inspection (sim).**
  - `NetworkSim.host_mac` also answers for routers, from its own range
    (`0200010000NN`, device id order). Host MACs don't change.
  - `Host.arp_spoof: Array[String]`: ids of the devices it impersonates.
  - `Switch`: `arp_inspection_vlans: Array[int]`,
    `arp_acls: Dictionary[String, Array]` of `ArpAclEntry {permit, ip, mac}`,
    `arp_filters: Dictionary[int, String]`; `Interface.arp_trusted`.
  - `NetworkSim.set_arp_inspection_vlan(device_id, vlan_id, enabled)`,
    `set_arp_trust(port, trusted)`, `add_arp_acl(device_id, name)`,
    `add_arp_acl_entry(device_id, name, permit, ip, mac)`,
    `remove_arp_acl_entry(…same…)`, `remove_arp_acl(device_id, name)`,
    `set_arp_filter(device_id, name, vlan_id)` (`""` removes), all returning
    `ConfigResult`.
  - `NetworkSim.arp_resolve(asker_id, ip) -> ArpResult` with `reason`
    (`NONE`, `BLOCKED`, `NO_ANSWER`), `answerer_id` and `mac`. A spoofer of the
    owner wins when its reply reaches the asker and it reaches the owner.
  - `L2.reach`/`find` take the sender's address and MAC, as they take
    `dhcp_offer`, and drop at an untrusted inspecting ingress port.
  - `Resolver._deliver` uses the same resolution, request and reply both;
    `PingResult.FailReason.ARP_BLOCKED` goes at the end of the enum. An L1 or
    VLAN fault is still reported first.

  Tests, `tests/net/test_arp.gd`:
  `test_spoofer_answers_for_the_gateway`,
  `test_ping_through_a_spoofer_has_the_same_hops`,
  `test_inspection_drops_the_spoofed_reply`,
  `test_trusting_the_spoofer_port_lets_it_back`,
  `test_static_host_without_an_entry_is_arp_blocked` (both directions),
  `test_access_list_allows_the_static_host`,
  `test_deny_entry_does_not_fall_back_to_bindings`,
  `test_filter_naming_a_missing_list_uses_bindings`,
  `test_duplicate_entry_is_kept_once`,
  `test_snooping_off_and_on_blocks_until_renew`,
  `test_dhcp_renew_works_with_inspection_on`, and
  `test_router_macs_leave_host_macs_alone`.

- [x] **7.2 Commands.** Depends on 7.1.
  - PC: `arp -a` in `HostCommands`, Windows layout (`Interface:`, then
    `Internet Address  Physical Address  Type`, `dynamic`), every other address
    on the subnet that resolves now, in address order; otherwise
    `No ARP Entries Found.`
  - Switches: the commands in the design's "Commands added", with
    `CliMode.Id.ARP_ACL_CONFIG` (`(config-arp-nacl)#`, own `exit`/`end`).
    `mac host` takes `H.H.H` only. Output from `CliFormatters.arp_inspection`,
    `arp_inspection_log(sim, sw)` (one line per port, address and MAC being
    dropped now) and `arp_access_lists`; running-config prints each line so it
    can be typed back. Check the layouts against Cisco's docs.
  - Update `references/ios-cli.md`.

  Tests, `tests/cli/test_arp_commands.gd`: parse with abbreviations, state and
  `no` form for each command; golden output for `arp -a` and each `show`;
  `test_arp_a_without_an_address_says_no_entries`;
  `test_mac_host_rejects_the_windows_form`.

- [x] **7.3 Scenario keys and the `arp_entry` objective.** Depends on 7.1.
  - Switch `config.dhcp_snooping: {"vlans": [..], "trusted_ports": [..]}`
    (present means on), applied by the loader before the first leases. Host and
    server `config.arp_spoof: ["R1", ..]`. All errors carry JSON paths.
  - `ObjectiveState.Type.ARP_ENTRY` with `from` and `to` (a host or router
    each, not the same one), and `arp_reason`; `NetworkSim.arp_check(from_id,
    to_id) -> ArpResult` asks for `to`'s address on the shared subnet and adds
    the reason `SPOOFED`. Hint keys `ARP_SPOOFED`, `ARP_BLOCKED` (the same hint
    a failing ping uses), `ARP_NO_ANSWER`.
  - `config` paths `["arp_inspection", "vlans" | "trusted_ports"]` through
    `DeviceView.arp_inspection()`.
  - Update `references/scenario-schema.md`.

  Tests: `tests/scenario/test_objectives_m7.gd` (fixture `valid_m7.json`): a
  passing case, one per reason, and the HUD's detail line;
  `test_loader_starts_snooping_with_a_full_binding_table`;
  `tests/scenario/test_validator_m7.gd`: one test per validation error.

- [ ] **7.4 Mission, smoke test and playtest.** Depends on 7.2 and 7.3.
  - `scenarios/m7_arp_spoof.json` (sequence 7): the design's layout, objectives
    and passwords for R1, SW2 and IMPLANT; briefing, hints and debrief within
    the 1280×720 card test.
  - `tests/scenario/test_m7_arp_spoof.gd`: one test per row of the design's
    shortcut table, plus anything a player can type on a reachable console.
  - `tools/playtest/m7_arp_spoof.txt` and a scripted run,
    `docs/playtest/m7_arp_spoof.md`, room views in `docs/perf.md`,
    `CHANGELOG.md`, README, SPEC §6.1 and §7.1, `CLAUDE.md`.

  *Done when:* the smoke test and every shortcut test pass, both cards fit, and
  a human has done the new-player run and the lowest-spec check (the box stays
  unticked until then).

**Exit criteria:** the mission can be finished only with snooping still on,
inspection on VLAN 10, R1's port as the one trusted port, and PRINT allowed by
an access list.

---

## Done from the parking lot

- [x] Pause menu over the game (`ui/pause_menu.tscn`, `PauseMenu`): Esc in
  the room opens it once no cable end is in hand, also when the mouse got
  away; never over a card or a full-screen window. Resume, Settings (the
  same `SettingsPanel` as the main menu, Esc backs out to the menu) and Main
  menu (ends the attempt, as the note on the menu says). It takes every key
  and click while open. `Player.pause_requested`; with nothing connected
  (the player scene alone) Esc still just frees the mouse. Tests in
  `tests/ui/test_pause_menu.gd`; `tools/playtest/drive_mission.gd` gained
  `@key <name>`, and `tools/playtest/pause_menu.txt` checks it in the game.
- [x] A global config command typed in a sub-mode (`hostname X`, `ip route
  …`, `username …` in `config-if`, `config-vlan` or `config-line`) now drops
  the session back to `(config)#`, as IOS does (found in task 4.1). The
  registry marks a match found only through the sub-mode's fallback
  (`CliMatch.via_fallback`) and calls `CliSession.leave_sub_mode()` before
  the handler runs; each sub-mode registers its own `exit` and `end`. Tests
  in `tests/cli/test_cli_session.gd` and `tests/cli/test_ios_commands.gd`.
- [x] Server shell counting for log work (found in the M2 playtest): `grep -c`
  (with `-i` in any order: `-i -c`, `-c -i`, `-ic`, `-ci`) prints the number
  of matching lines, and `wc -l <file>` prints `<N> <file>`; `help` lists `wc`.
  Tests in `tests/cli/test_server_shell.gd`.
- [x] Mission select scrolls (needed before a sixth mission): the list takes
  its full height, or what the window leaves after the title and buttons, so
  Quit and Settings' Back stay on a 1280×720 screen (`MainMenu._fit_missions`;
  with five missions Back had already slid off). Focusing a row scrolls all of
  it into view. `tools/web_smoke.js` now looks for mission 1's row instead of
  a fixed pixel, which had been wrong since the list grew past three missions
  and would have failed the next release. Tests in `tests/ui/test_main_menu.gd`.
- [x] Console passwords (`line console 0`, `password`, `login`) and `show` in
  user EXEC (found in the M4 playtest). A protected console asks before user
  EXEC (`CliSession.start_console_login`, `greeting`); SSH skips it. Every
  `show` but `running-config` now works at `>`, so over SSH to a router with no
  enable secret too. Scenarios can set `console_password`; M2's ISP,
  PROVIDER-SW and CPE and M5's ISP have one, because `show ip route` at `>`
  would print the route to M2's attacker. `password` and `login` also work on
  vty lines, for show. Tests in `tests/cli/test_console_password.gd`.
- [x] Version tracking: `CHANGELOG.md` (Keep a Changelog, an Unreleased
  section on top), `tools/changelog_notes.sh` prints a tag's section, and the
  release workflow refuses a tag without one and puts it first in the release
  notes. `tools/set_version.sh` stamps the tag into `project.godot` in the
  release job's checkout, and the main menu shows it bottom right
  (`MainMenu.version_label()`, "Development build" when unstamped). Tests in
  `tests/tools/test_versioning.gd` and `tests/ui/test_main_menu.gd`.

- [x] Bonus stars in mission select (from the M2 bonus): `Progress` saves the
  missions whose bonus objectives all passed by the time the mission ended
  (`"bonus"` in `progress.json`; an older save has none and loads as before),
  and nothing takes one back. `ScenarioSummary.has_bonus` marks the rows, which
  show "Bonus earned" or "Bonus not earned" beside a filled or outline star
  (`ui/bonus_star.gd`, drawn because the font has no star glyph). Tests in
  `tests/game/test_progress.gd` and `tests/ui/test_main_menu.gd`.

---

## Parking lot

Ideas that are out of scope until a milestone pulls them in:

- M2 bonus residue: once EDGE re-addresses Gi0/1 as web1 (wide mask, NAT
  alias for 198.18.0.2), INET1 and ISP's .65 answer it, so scanning all of
  203.0.113.0/24 shows that network is live and points at its one log
  address. INET1 stays in that /24 so a /24 block fails the bonus; moving it
  out, or live decoys in the other log networks, would close this. An
  overlap check on `ip address` (IOS's "% … overlaps with …") would make the
  trick one step longer, not impossible.
- `no_ping` still passes on a drop of the expected kind on the *reply* leg
  (an outbound list toward the source), though the source's packets still
  arrive; requiring the drop on the request leg would be stricter.
- `NetworkBackend` interface + real FRRouting/VyOS containers (SPEC §10).
- Diegetic terminal rendered on the monitor mesh instead of full-screen zoom.
- Swap the PC's box monitor for Kenney's `computerScreen.glb` (keep the
  `Console` `Area3D` where the terminal opens), and a Blender PC chassis.
- Rack interior depth: move the slot markers and device origins back so devices
  sit between the rails instead of in front of them.
- Score / timer / hint penalties.
- Building a DHCP pool on IOS (`ip dhcp pool`, `network`, `default-router`,
  `ip dhcp excluded-address`) and DHCP relay; M6's pools come from the scenario.
- Localization.
- Server shell `ls`/`cat`/`grep` of M3 source files: `ServerFiles` lists only
  log files today; it could merge `NetworkSim.source_paths` and `read_file`.
- An open SSH session stays up when the path to the far end breaks (a cable
  pulled, a route removed); IOS would drop it once the TCP session times out.
  Sessions also don't take vty lines, so more than five at once still work
  (found in task 4.4).
- `ping` and `ssh` in user EXEC: IOS allows both at `R2>`; here they still
  need privileged mode.
- `login local` on `line console 0` (IOS asks for `Username:` too), and
  `service password-encryption` for the line passwords.
- ACL extras left out of task 5.1: match counts in `show access-lists`
  (`(5 matches)`; the core would have to count pings), named and extended
  ACLs, `remark`, sequence-numbered edits, and IOS's warning when an entry is
  already covered by an earlier one.
- `no vlan <id>`, `no hostname`, `no interface <subif>` and other `no` forms
  not needed by `m1_vlan_ping`.
- More missions: DHCP starvation, ARP spoofing, firewall rules, phishing.
- An ACL that permits only the one other internet host (`permit host
  203.0.113.80`) also passes the M2 bonus; it needs that address, which
  nothing in the game shows, so it was left (from the M2 bonus).
- PC `ping` blocked by an ACL prints "Request timed out." Windows shows
  "Reply from <router>: Destination net unreachable." when the router sends
  ICMP administratively-prohibited; the core would need to say which device
  dropped it in the PC's output (it already has `PingResult.fail_at`).
- ARP-style first ping (`.!!!!` on the first IOS ping to a new target). It is
  cosmetic, but the success-rate line would then need to read 80 percent, so
  the terminal would have to rewrite core output. Left out of task 1.28.
- Terminal sessions that survive closing the window (today each open starts a
  fresh `CliSession`, like a console line that timed out).
