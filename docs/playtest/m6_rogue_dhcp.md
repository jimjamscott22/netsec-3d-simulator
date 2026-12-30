# Playtest checklist: m6_rogue_dhcp

Plan task 6.5. Run on the lowest-spec machine available (Compatibility
renderer, Intel HD 4000-class target). Ideally one run is by someone who has
not read the solution. Record findings under "Findings"; each bug becomes a fix
commit plus a regression test where it touches the sim, and every shortcut
becomes a regression test in `tests/scenario/test_m6_rogue_dhcp.gd`.

Setup: `godot --path .`, start from the main menu with a save that has
completed M1 to M5 but not M6. Note machine, OS, build. The answer is in the
`solution` of `scenarios/m6_rogue_dhcp.json`; a new-player run should not open it.

## 1. Flow
- [ ] Mission select lists six missions and scrolls at 1280×720. It opens with
      "Wrong Turn" focused and in view; Settings, Credits and Quit stay on
      screen. With a save that has not completed M5, mission 6 reads Locked.
- [ ] The briefing is readable and names INTRA, R1 (CORE), S1 (STAFF-SW) and its
      ports, PRINT, and what we can't change. It does not say what is wrong.
- [ ] HUD shows 6 objectives, all open. Nothing on it names 192.168.1.1 or the
      home router before the player presses H.
- [ ] The debrief card appears on completion, fits 1280×720 with Continue
      visible, and Continue returns to the menu.
- [ ] Progress is saved and the menu shows mission 6 as Completed.

## 2. The room
- [ ] Rack A holds R1, S1 and INTRA (slots 1, 3, 5); rack B holds SW2, HOME and
      PRINT (slots 1, 3, 5). PC-A is on desk 1, PC-B on desk 2. One cable runs
      between the racks, from S1 to SW2.
- [ ] Following the cable from S1 Fa0/5 to rack B leads to the home router.
- [ ] Every cable is locked: trying to unplug one says so.

## 3. Finding the fault
- [ ] `ipconfig /all` on a PC shows 192.168.1.100 or .101, with 192.168.1.1 as
      gateway and DHCP server.
- [ ] `ipconfig /release` then `/renew` brings a 192.168.1.x address back.
- [ ] `show ip dhcp binding` on R1 works at `CORE>` and lists no leases.
- [ ] SW2 and HOME ask for a console password and never let the player in.

## 4. The fix
- [ ] With snooping on for VLAN 10 and no trusted port, `/renew` times out and
      the hint points at the port to R1.
- [ ] After trusting Gi0/1, the hint says to renew; after `/renew` the PC has a
      192.168.10.x address and pings INTRA and PRINT.
- [ ] `show ip dhcp snooping binding` lists the PCs that have renewed.

## 5. Fairness and shortcuts
- [ ] Shutting Fa0/5, or moving it to another VLAN, leaves PRINT unreachable, and
      the hint says why the port has to stay.
- [ ] Shut Fa0/5, renew, open it again: the lease objectives go back to open.
- [ ] `ipconfig /set` is refused on both PCs.
- [ ] Trusting Fa0/5 as well, or any other extra port, does not finish the mission.
- [ ] R1 can't be configured: `enable` asks for a secret.

## 6. Performance (lowest machine)
- [ ] Steady frame rate in the room, above all in the corner views that see both
      racks: this is the heaviest mission so far (record FPS: ____).
- [ ] No hitch opening or closing a terminal.
- [ ] Load time from menu to room (record: ____ s).

## 7. New-player run (exit criterion)
- [ ] Finished from mission select without reading the solution. Time: ____ min.
- [ ] Did they find the rogue server from `ipconfig /all`, or only from the hint?
      Did they remember to renew? Where did they get stuck? ____

## Findings

First scripted run (December 28, 2026): see `results/m6_rogue_dhcp/PLAYTEST.md`
for findings 1–3. Add findings from the human runs below, numbered from 4.

| # | Area | What happened | Severity | Fix / test |
|---|------|---------------|----------|------------|
|   |      |               |          |            |
