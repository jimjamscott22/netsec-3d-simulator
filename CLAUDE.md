# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project state

A Godot 4.7 (GDScript, Compatibility renderer) first-person game that teaches
CCNA-level networking and entry-level security: the player cables gear in a
server room and fixes it through an IOS-style terminal.

The Godot project exists with GdUnit4, the purity check and a CI workflow
(M0 tasks 0.1 to 0.5, all done). M1a (plan tasks 1.1 to 1.8) is done: IPv4 and
interface-name helpers, device model catalog, `NetworkSim` with cabling and
events, `PingResult`/`FailReason`, and the L2/L3 resolvers behind `ping`. M1b is
under way: the tokenizer, `CommandRegistry`, `CliSession` and the M1 config
commands (`IosCommands`, tasks 1.9 to 1.12), the `show` formatters and
commands (`CliFormatters`, task 1.13), the IOS `ping` command (task 1.14) and
the PC mini shell (`HostCommands`/`HostSession`, task 1.15; M1b is complete) are
done. M1c is under way: the scenario validator (`ScenarioValidator`, task 1.16)
and the scenario loader (`NetworkSim.load_scenario`, `ScenarioLoader`,
`ScenarioView`, task 1.17) and the objective evaluator (`ObjectiveEvaluator`,
`ObjectiveState`, `NetworkSim.objective_states`, task 1.18) and the real
`scenarios/m1_vlan_ping.json` with its shortcut-regression tests (task 1.19) the
scenario smoke harness (`ScenarioRunner` in `tests/support/`, task 1.20) and the
`Sim` autoload (`game/sim.gd`, task 1.21; M1c is complete) are done. M1d (the 3D
world and cabling) is under way: the greybox room (`world/room.tscn`, `Room`,
task 1.22) and the player controller (`world/player.tscn`, task 1.23) are
done. The router, switch, and PC scenes (`world/devices/`, task 1.24) and
the room builder (`world/room_builder.gd`, task 1.25) are done. Cabling
interaction and live cable and LED updates (tasks 1.26–1.27) complete M1d.
M1e is under way: the terminal UI (`ui/terminal/`, `Terminal`,
`TerminalReveal`, task 1.28) is done, opened from a router or switch console
port or a PC screen. The mission HUD (`ui/mission_hud.gd`, `MissionHud`, task
1.29) is done: objectives with live ticks, spare cables and the H-key hint.
The briefing and debrief cards (`ui/mission_card.gd`, `MissionCard`, with
`NetworkSim.debrief_view()`/`DebriefView`, task 1.30) are done. The main menu
(`ui/main_menu.tscn`, `MainMenu`, `SettingsPanel`, the startup scene) and the
`Progress` autoload (`game/progress.gd`, saves to `user://progress.json`) are
done (task 1.31). The light art pass (task 1.32) is done: CC0 assets live in
`assets/` (see `assets/CREDITS.md`), the room is textured and dressed by
`world/room_dressing.gd`, and the rack, switch and router models come from
`tools/blender/build_models.py`. The M1 playtest (task 1.33) was not finished
(the owner chose to carry on and fix what it finds later), and M2 is under way
in plan order: the log model and `query_logs` (`sim/logs/`, task 2.1), the
`logs`/`report` schema, validator and loader (task 2.2), and report state,
`submit_report`, `report_view` and the `report` objective type (task 2.3), and
a report field out of attempts failing the mission with `mission_failed` (task
2.4), and the server mini shell (`ServerSession`, `ServerCommands`, task 2.5) are
done, as is the server model scene and the SOC desk with its monitor
(`server_1u.tscn`, `SocMonitor`, task 2.6) and the log viewer UI
(`ui/log_viewer.gd`, `LogViewer`, task 2.7) and the report form UI
(`ui/report_form.gd`, `ReportForm`, task 2.8) and the failed debrief card
(`MissionCard.Kind.FAILED`, `DebriefView.report_fields()`, task 2.8b) and the
real M2 mission (`scenarios/m2_log_triage.json` with the `report` solution step,
task 2.9) and the mission catalog and select screen (`ScenarioSummary`,
`ScenarioCatalog`, `Sim.scenario_catalog()`, `MainMenu`, task 2.10). The owner
skipped task 2.11 (the threat map, a should-have). The M2 playtest checklist
(`docs/playtest/m2_log_triage.md`) and a first scripted run are done (task 2.12);
it stays unticked until a human does the new-player run and the lowest-spec
performance check, like 1.33. M3 is under way: server source files and patch
regions (`sim/web/`: `SourceFile`, `Vuln`, `PatchView`; `NetworkSim.read_file`,
`patch_views`, `write_patch`, `patch_rev`, the `patch_applied` signal and
`DeviceView.services()`, task 3.1) and the patch matcher (`PatchMatcher`,
task 3.2) and the `files`/`services`/`vulns` schema, validator and loader
(task 3.3) and simulated HTTP with the HTTP log (`HttpUrl`, `HttpResult`,
`HttpLogEntry`, `NetworkSim.http_request`/`http_log`/`vuln_patched`, the
`http_requested` signal, task 3.4) and the `vuln_patched` and `exploit_test`
objective types (task 3.5) and `curl` on the PC shell and `edit` on the server
shell (`CliResult.open_editor`, the terminal's `editor_requested` signal, task
3.6) and the code editor UI (`ui/patch_editor.gd`, `PatchEditor`,
`Sim.vuln_patched`, `Terminal.suspend()`/`resume()`, task 3.7) and the real
`scenarios/m3_web_patch.json` mission with the `patch` and `http` solution
steps (task 3.8) and the M3 debrief content (vuln `explain`/`learn_more`,
`DebriefView.patches()`, `LineDiff`, the patch block and OWASP links on
`MissionCard`, task 3.9) are done. The M3 playtest checklist
(`docs/playtest/m3_web_patch.md`) and a first scripted run are done (task 3.10);
like 1.33 and 2.12 it stays unticked until a human does the new-player run and
the lowest-spec performance check.
R1 is under way: the export presets (`export_presets.cfg`, `tools/export_all.sh`,
`tools/web_smoke.js`, task R.1) are done and tested in Chromium; R.1 stays
unticked until a human checks the web build in Firefox and runs the Windows build.
The performance pass (task R.2: `tools/perf/perf_run.gd`, `docs/perf.md`, the
room not rendering behind full-screen windows in `game/main.gd`) is done except
for frame rates on target hardware, so it stays unticked.
The CI release job (task R.3: `.github/workflows/release.yml`,
`.github/actions/setup-godot`, `tools/package_release.sh`) is done; it stays
unticked until a first version tag has made a GitHub release.
R.3 is now ticked. The web demo (task R.4) goes to GitHub Pages: `release.yml`'s
`pages` job deploys the smoke-tested web build on a stable tag or a manual run
that asks for it (`docs/release/r4_web_demo.md`). It stays unticked until the
owner turns Pages on and the demo is live.
The README (task R.5) is done, with the mission 1 GIF that
`tools/capture/make_readme_gif.sh` records in the game. The credits screen
(task R.6: `ui/credits_panel.gd`, `CreditsPanel`, a Credits button beside
Settings on the main menu) is done.
Every R1 task left needs the owner (Pages, Firefox/Windows, hardware fps,
playtests, the v1.0.0 tag), so work moved on to M4: `enable secret` and
`username … secret` (`NetworkSim.set_enable_secret`, `set_user_secret`,
`remove_user`, task 4.1) are done, as is the rest of the SSH setup
(`ip domain-name`, `crypto key generate rsa`, `line vty`, `transport input ssh`,
`login local`; `VtyLine`, `NetworkSim.set_domain_name`, `generate_rsa_key`,
`set_vty_option`, task 4.2), and static routes (`ip route`, `no ip route`,
`show ip route`; `NetworkSim.add_static_route`, `remove_static_route`,
`CliFormatters.ip_route`, task 4.3), and the SSH client with the `ssh`
objective (`SshResult`, `NetworkSim.ssh_check`/`ssh_login`, `ssh -l` on IOS and
the PC shell with the far end's CLI nested in the terminal, task 4.4).
The M4 mission (`scenarios/m4_remote_access.json`, "Remote Hands": a second
`router_2port` in rack B, static routes both ways, SSH to R2 as BRANCH) and its
playtest checklist (`docs/playtest/m4_remote_access.md`) with a first scripted
run are done (task 4.5); like 3.10 it stays unticked until a human does the
new-player run and the lowest-spec performance check. The mission card now
shrinks its report block so every card fits a 1280×720 screen.
M5 is under way: standard ACLs (`AclEntry`, `access-list`, `ip access-group`,
`show access-lists`; `NetworkSim.add_acl_entry`/`remove_acl`/
`set_access_group`, `ACL_DENIED` in the resolver's router pipeline, task 5.1)
are done, as is static NAT (`NatRule`, `ip nat inside|outside`,
`ip nat inside source static`, `show ip nat translations`;
`NetworkSim.add_static_nat`/`remove_static_nat`/`set_nat_role`, NAT's place in
the resolver's router pipeline, task 5.2), and the `no_ping` objective
(`ObjectiveState.Type.NO_PING`, a required `expect_reason` and a paired `ping`
objective, task 5.3), and the static-NAT round-trip test across a provider
router (`tests/net/test_nat_round_trip.gd`, task 5.4). The M5 mission
(`scenarios/m5_nat_acl.json`, "Front Door": static NAT for the staff PC to a
provider's web server, then a standard ACL on R1 to block the guest PC; the
provider's router keeps an enable secret the player doesn't have, and the
`no_ping` objective's optional `at` makes the drop count only on R1) and its
playtest checklist (`docs/playtest/m5_nat_acl.md`) with a first scripted run
are done (task 5.5); like 4.5 it stays unticked until a human does the
new-player run and the lowest-spec performance check. Task 5.5's optional M2
bonus is done too: objectives can be `"bonus": true` (the mission completes
without them; `ObjectiveState.bonus`, "Bonus: " on the HUD and debrief),
routers can start with access lists (scenario `acls`, interface
`acl_in`/`acl_out`), and M2 gained EDGE and a locked provider side in rack B
so the player can block the attacker with an ACL once the IP is reported
(`tests/scenario/test_m2_bonus.gd`). M6 is tasks
6.1 to 6.5 (a rogue DHCP server stopped with DHCP snooping; design in
`docs/superpowers/specs/2026-12-27-m6-rogue-dhcp-design.md`); DHCP servers
and leases (`Dhcp`, `DhcpPool`, `DhcpLease`, `DhcpResult`,
`NetworkSim.dhcp_check`/`dhcp_renew`/`dhcp_release`, scenario `dhcp_pool` and
`dhcp`, task 6.1) are done, as are `ipconfig /all`, `/release` and `/renew` and the
router's `show ip dhcp binding` (task 6.2), and DHCP snooping on switches
(`NetworkSim.set_dhcp_snooping`/`set_dhcp_snooping_vlan`/`set_dhcp_trust`,
`SnoopBinding`, `DeviceView.dhcp_snooping()`, task 6.3), and the `dhcp_lease`
objective with `config` paths under `dhcp_snooping` (`LeaseCheck`,
`NetworkSim.lease_check`, `ObjectiveState.lease_reason`, task 6.4). The M6
mission (`scenarios/m6_rogue_dhcp.json`, "Wrong Turn": DHCP snooping on S1
against a home router at reception; reception's consoles are locked and R1 is
read-only) and its playtest checklist (`docs/playtest/m6_rogue_dhcp.md`) with a
first scripted run are done (task 6.5); like 5.5 it stays unticked until a human
does the new-player run and the lowest-spec performance check. M7 is tasks 7.1 to 7.4
(ARP spoofing stopped with Dynamic ARP Inspection; design in
`docs/superpowers/specs/2026-12-29-m7-arp-spoofing-design.md`); who answers ARP
(`sim/net/arp.gd`, `ArpResult`, `NetworkSim.arp_resolve`/`arp_check`, host
`arp_spoof`, `ARP_BLOCKED`, task 7.1), `arp -a` and the inspection commands
(task 7.2), the `arp_entry` objective and switch `dhcp_snooping` scenario key
(task 7.3) and the mission `scenarios/m7_arp_spoof.json` ("Middleman") with its
playtest checklist (`docs/playtest/m7_arp_spoof.md`) and a first scripted run
(task 7.4) are done; 7.4 stays unticked until a human does the new-player run
and the lowest-spec performance check. The main menu
opens on the next mission to play. The other open tasks need the owner (playtests, R1 checks).
From the parking lot, the pause menu is done (`ui/pause_menu.tscn`,
`PauseMenu`, `Player.pause_requested`): Esc in the room with nothing to
cancel opens Resume / Settings / Main menu; the plan records such items
under "Done from the parking lot". So is IOS dropping back to `(config)#`
after a global command typed in a sub-mode (`CliSession.leave_sub_mode`), and
`grep -c` / `wc -l` in the server shell. Mission select scrolls when
the rows don't fit the window (`MainMenu._fit_missions`). Consoles can ask for a password (`line console 0`,
`password`, `login`; scenario `console_password`), and every `show` but
`running-config` works in user EXEC. Sound cues are synthesized in code
(`ui/sfx.gd`, `Sfx`), keys are rebindable (`game/key_bindings.gd`,
`KeyBindings`; read a key's name from `Progress`, don't hard-code it in
prompts), a down port's LED blinks and its crosshair label says the state, and
the UI scales with the window plus a console text size setting. Mission select
shows a star for a mission with a bonus (`ui/bonus_star.gd`); `Progress` saves
the earned ones.

## Source of truth (read before working)

- `docs/SPEC.md`: what the game is. It wins over everything else on scope.
- `docs/IMPLEMENTATION_PLAN.md`: the order of work. Do tasks top-down, one at a
  time. Tick the box (`- [x]`) in the same commit that finishes a task. Put
  ideas that come up mid-task in the plan's "Parking lot", not in the current
  task.
- `.claude/skills/netsec-sim/SKILL.md`: the architecture rules. Load the
  `netsec-sim` skill for any work here. Its references hold the detailed
  contracts:
  - `references/ios-cli.md`: CLI modes, prompts, exact error strings, commands per milestone.
  - `references/scenario-schema.md`: scenario JSON schema and objective types.
  When you add a command or objective type, update the matching reference file.

Note: the SPEC adds `sim/logs/` and `sim/web/` (M2/M3), which the skill's
layout diagram leaves out.

## Commands

These are the commands the plan sets up (GdUnit4 in `addons/gdUnit4`, purity script in `tools/`):

```sh
# Run all tests headless (Linux/macOS)
addons/gdUnit4/runtest.sh -a res://tests
# Run one suite or directory (example path; suites mirror sim/)
addons/gdUnit4/runtest.sh -a res://tests/net/test_resolver.gd
# Sim-core purity check (CI fails on any hit)
tools/check_sim_purity.sh
# Self-test of the purity check against tools/purity_fixtures/
tools/test_check_sim_purity.sh
```

GdUnit4 refuses to run under `--headless` unless you pass `--ignoreHeadlessMode`
(CI does, through a `--headless` wrapper set as `GODOT_BIN`); locally,
`GODOT_BIN` must point at the Godot binary. If the GdUnit4 runner path or flags differ in the installed version, check its
docs instead of guessing. CI (`.github/workflows/ci.yml`, task 0.4) runs Godot
headless on Ubuntu: it imports the project, then runs the purity check, then GdUnit4.

## Architecture in one screen

Dependencies only point inward: `world/` and `ui/` → `game/` (the `Sim` autoload) → `sim/`.

- **`sim/` is a pure, deterministic core.** Classes are `RefCounted`/`Resource`,
  never `Node`. No `get_tree`, `Input`, `Time`, `OS.get_ticks_*`, timers,
  `await`, randomness, autoloads, or imports from `world/`/`ui/`/`game/`. Any
  timing (ping animation, boot delay) is cosmetic and lives in the UI.
- **`NetworkSim`** (`sim/core/`) is the only entry point for state changes. It emits
  past-tense signals on `SimEvents`. Its public API and signal table are in
  SPEC §3.3–3.4.
- **`game/sim.gd` (`Sim` autoload)** owns one `NetworkSim`, does all file IO
  (scenario JSON), and re-emits signals. It is the only path from the
  presentation layer into the core.
- **Read-only views** (`scenario_view`, `device_view`, `objective_states`,
  `report_view`, `patch_views`, `debrief_view`) are how the world and UI see
  state. The presentation layer never reads scenario JSON or imports `sim/`
  scripts (not even `models.gd`). Views never contain answers, `solution`,
  `accept` regexes, server `files`/`vulns`, or exploit metadata. The exception
  is `debrief_view`, which only returns data once the mission has ended.
- **Connectivity has no packets.** `ping()` does a deterministic path search
  (L1 oper-up → next-hop decision → L2 BFS within a VLAN → router pipeline →
  the reply path must also resolve). It returns a precise `FailReason`, and the
  first reason hit wins, because mission hints are keyed on it.
- **Scenarios** are JSON in `scenarios/`. They are fully validated (errors
  carry JSON paths, and all errors are reported at once) before any state is
  built. Objectives are pure predicates, re-evaluated on events and never polled.
- **Interface names** are stored in canonical full form. Normalize all input
  through `sim/net/ifname.gd`. Ports are addressed as `"<device_id>:<FullName>"`.
- **The CLI** uses a `CommandRegistry` that handles unique-prefix abbreviation,
  `no`, `?`, Tab and `do` centrally. All `show` output comes from
  `sim/cli/formatters.gd` and is golden-tested. A handler returns a `CliResult`
  whose `ShellAction` asks the UI to act (for example to open the editor). The
  core never references UI classes.

## Rules that are easy to miss

- **Missions must resist shortcuts.** A teaching mission pairs its `ping`
  objective with `config` objectives, `to_device`/`via`, `locked` hosts and
  `reserved_ports` (SPEC §7.3). Every known bypass becomes a regression test
  or a `reject_fixtures` entry.
- Every sim change ships with GdUnit4 tests in the same commit. A CLI command
  needs three kinds of test: parse (with abbreviations), state change, and
  `show` golden. Every scenario file needs a smoke test; it gets one
  automatically from `tests/scenario/test_scenario_smoke.gd`, which scans
  `res://scenarios/` (the replay logic is `ScenarioRunner`). It fails at the
  start, then passes after applying its `solution`.
- Use static typing everywhere, `class_name` on reusable scripts, and enums
  (never string literals) for modes and fail reasons.
- `.tscn` files belong to the editor: only make small, surgical text edits.
  Never touch `.godot/` or `*.import`.
- Line endings are LF everywhere except `*.cmd`/`*.bat`/`*.ps1` (CRLF, see
  `.gitattributes`).
- A change a player would notice adds a line under "Unreleased" in
  `CHANGELOG.md`. A release tag needs its own section there, or the release
  workflow fails (`tools/changelog_notes.sh`). Never commit a
  `config/version` in `project.godot`: the release job stamps it
  (`tools/set_version.sh`) and the main menu shows it.
- Before finishing any task, run the purity check and the full test suite and
  report the results.

## Working notes (learned the hard way)

- **Scripted playtests:** `tools/playtest/drive_mission.gd` loads a mission
  into the real game scene and replays a step file through the terminal,
  saving screenshots and printing objective states (exit 0 if all pass). See
  its header, `tools/playtest/m4_remote_access.txt` and
  `tools/playtest/m2_log_triage.txt` (`@report <field> <value>` files a
  report answer; `@key Escape` presses a key, see
  `tools/playtest/pause_menu.txt`). Without a display:
  `xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --resolution 1280x720 -s tools/playtest/drive_mission.gd -- <mission> <steps> <out dir>`,
  with `XDG_DATA_HOME` set to a scratch folder. Each `@open` starts a fresh
  CLI session, so IOS devices begin in user mode (`enable` first). It does
  not walk the player or test the crosshair; a human still does that.
- After adding a script, run `godot --headless --import` so Godot writes its
  `.uid` file, and commit the `.uid` with the script.
- GdUnit4 output is coloured; pipe it through `sed 's/\x1b\[[0-9;]*m//g'`
  before grepping for `FAILED` or `Overall Summary`.
- GDScript: a format string that starts with `%` broke here; build such a
  string with `+` instead. Numbers from
  `JSON.parse_string` are floats: wrap them in `int()` before `assert_int`.
- Every mission card must fit 1280×720: the full suite's
  `test_every_briefing_and_debrief_fits_a_720p_screen` fails on a long
  briefing or debrief, so trim the text rather than the test.
- **Mission bypasses:** Codex reviews every PR, and its findings that mattered
  were shortcuts. Before opening a mission PR, try what a player could type
  on *every* console they can reach, not just the intended one (a "provider"
  router with an open console let NAT be done there in M5). Lock such devices
  with a scenario `console_password` and `enable_secret` the player isn't given
  (the secret alone leaves `show ip route` open in user EXEC), and turn each
  bypass into a test.
