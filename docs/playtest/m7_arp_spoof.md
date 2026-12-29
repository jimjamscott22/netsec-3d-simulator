# Playtest checklist: m7_arp_spoof

Plan task 7.4. Run on the lowest-spec machine available (Compatibility
renderer, Intel HD 4000-class target). Ideally one run is by someone who has
not read the solution. Record findings under "Findings"; each bug becomes a fix
commit plus a regression test where it touches the sim, and every shortcut
becomes a regression test in `tests/scenario/test_m7_arp_spoof.gd`.

Setup: `godot --path .`, start from the main menu with a save that has
completed M1 to M6 but not M7. Note machine, OS, build. The answer is in the
`solution` of `scenarios/m7_arp_spoof.json`; a new-player run should not open it.

## 1. Flow
- [ ] Mission select lists seven missions and opens with "Middleman" focused
      and in view; Settings, Credits and Quit stay on screen.
- [ ] The briefing is readable and names INTRA, R1, S1 and its ports, PRINT,
      and what we can't change. It does not say what is wrong.
- [ ] HUD shows 11 objectives and fits the screen, also after pressing H.
- [ ] The debrief card appears on completion with Continue visible.
- [ ] Progress is saved and the menu shows mission 7 as Completed.

## 2. The room
- [ ] As M6, with a small server (the box) in rack B where the home router was.
- [ ] Every cable is locked.

## 3. Finding the fault
- [ ] Both PCs ping INTRA and PRINT at the start.
- [ ] After pinging, `arp -a` on a PC shows one MAC for several addresses.
- [ ] SW2 asks for a console password; R1 can be read but not configured; the
      box's console shows nothing useful and changes nothing.

## 4. The fix
- [ ] With inspection on VLAN 10 and no trusted port, pings fail and the hint
      points at the port to R1.
- [ ] After trusting Gi0/1, only PRINT is unreachable and
      `show ip arp inspection log` lists its address and MAC.
- [ ] The access list and filter bring PRINT back and finish the mission.

## 5. Fairness and shortcuts
- [ ] Shutting or moving Fa0/5 does not finish the mission.
- [ ] Trusting Fa0/5 or any other extra port does not finish the mission.
- [ ] Turning DHCP snooping off does not finish the mission.

## 6. Performance (lowest machine)
- [ ] Steady frame rate in the room, above all in the corner views that see both
      racks (record FPS: ____).
- [ ] No hitch opening or closing a terminal.
- [ ] Load time from menu to room (record: ____ s).

## 7. New-player run (exit criterion)
- [ ] Finished from mission select without reading the solution. Time: ____ min.
- [ ] Did they spot the shared MAC with `arp -a`, or only from the hint? Where
      did they get stuck? ____

## Findings

First scripted run (December 29, 2026): see `results/m7_arp_spoof/PLAYTEST.md`
for findings 1–2. Add findings from the human runs below, numbered from 3.

| # | Area | What happened | Severity | Fix / test |
|---|------|---------------|----------|------------|
|   |      |               |          |            |
