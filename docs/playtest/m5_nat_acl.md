# Playtest checklist: m5_nat_acl

Plan task 5.5. Run on the lowest-spec machine available (Compatibility
renderer, Intel HD 4000-class target). Ideally one run is by someone who has
not read the solution. Record findings under "Findings"; each bug becomes a fix
commit plus a regression test where it touches the sim, and every shortcut
becomes a regression test in `tests/scenario/test_m5_nat_acl.gd`.

Setup: `godot --path .`, start from the main menu with a save that has
completed M1 to M4 but not M5 (or play them first). Note machine, OS, build.
The answer is in the `solution` of `scenarios/m5_nat_acl.json`; a new-player
run should not open it.

## 1. Flow
- [ ] Mission select lists five missions, "Front Door" last. With a save that
      has not completed M4, mission 5 reads Locked and its Start button is
      disabled. All five rows, Settings, Credits and Quit fit at 1280×720.
- [ ] After completing mission 4, mission 5 reads Not started and starts.
- [ ] The briefing card is readable, names R1 (EDGE), the provider router (and
      that we don't have its console password), PC-A,
      PC-B, WEB, the public address 203.0.113.10, and closes with a clear key.
- [ ] HUD shows 3 objectives. At the start the guest line reads "(still gets
      there; only the reply is lost)": the guest's pings reach WEB and only the
      answers die (the provider has no route back), so it is not blocked. It shows
      "H hint · Tab objectives" and no "Spare cables" line.
- [ ] The debrief card appears on completion, fits on a 1280×720 screen with
      Continue visible, and Continue returns to the menu.
- [ ] Progress is saved (`user://progress.json`) and the menu shows mission 5
      as Completed.

## 2. The room
- [ ] R1 and S1 sit in rack A (slots 1 and 3), ISP and WEB in rack B (slots 1
      and 3). PC-A is on desk 1 and PC-B on desk 2, both cabled to S1. The
      R1–ISP cable runs between the racks. No spare cable is needed.
- [ ] Every cable is locked: trying to unplug one says so.
- [ ] The crosshair names R1's console port and both PC screens; interacting
      opens the right terminal. Esc returns to the room.

## 3. NAT
- [ ] At the start, PC-A's ping to 198.51.100.10 times out and H shows the NAT
      hint (the provider has no route to private addresses).
- [ ] `show ip nat translations` on R1 is empty at the start; after the static
      mapping it lists `--- 203.0.113.10 192.168.10.10 --- ---`.
- [ ] With the mapping but without `ip nat inside`/`ip nat outside` on the
      interfaces, the ping still fails and the hint still fits.
- [ ] With all three pieces, both ping objectives tick: PC-A reaches WEB, and
      WEB reaches PC-A at 203.0.113.10.
- [ ] Typos read sensibly: mapping a second public address to PC-A, the same
      public address to PC-B, and `no ip nat inside source static` of a
      mapping that isn't there.

## 4. The access list
- [ ] `access-list 10 deny host 192.168.10.50` alone, applied with
      `ip access-group 10 in` on Gi0/0, also cuts PC-A off (the implicit deny);
      the HUD and the H hint say so.
- [ ] After `access-list 10 permit any`, PC-A works again and the guest
      objective ticks. `show access-lists` lists both lines.
- [ ] The list applied outbound on Gi0/1 also works, as the hint explains
      (the guest has no translation, so its address is unchanged).
- [ ] Pinging WEB from PC-B times out once the list is in place.

## 5. Fairness and shortcuts
- [ ] Shutting PC-B's switch port or R1's Gi0/0 does not tick the guest
      objective: it is unreachable for another reason (and Gi0/0 also cuts
      PC-A off).
- [ ] Denying the whole 192.168.10.0/24 cuts PC-A off and fails the ping
      objectives.
- [ ] ISP's console asks for a password the briefing says we don't have;
      after three wrong tries it says `% Bad passwords` and asks again, and
      never reaches `ISP>`. Nothing on ISP (a route back, NAT, an access list) can
      stand in for the work on R1. Should a block on ISP ever be possible, the
      guest objective's `at` makes it read "blocked, but not at R1".
- [ ] Claiming 203.0.113.10 as a /32 on an R1 subinterface does not tick
      "WEB reaches PC-A": the objective needs PC-A to answer.
- [ ] PC-A, PC-B and WEB are locked: their addresses can't be changed.
- [ ] Nothing during play shows the solution beyond what the briefing and
      hints give.

## 6. Performance (lowest machine)
- [ ] Steady frame rate in the room, including the corner views that see both
      racks (record FPS: ____).
- [ ] No hitch opening or closing a terminal.
- [ ] Load time from menu to room (record: ____ s).

## 7. New-player run (exit criterion)
- [ ] Finished from mission select without reading the solution. Time: ____ min.
- [ ] Did they know which interface is inside and which outside? Did they hit
      the implicit deny, and did the hint get them past it? Where did they get
      stuck? ____

## Findings

First scripted run (December 18, 2026): see `results/m5_nat_acl/PLAYTEST.md`
for findings 1–5. Add findings from the human runs below, numbered from 6.

| # | Area | What happened | Severity | Fix / test |
|---|------|---------------|----------|------------|
|   |      |               |          |            |
