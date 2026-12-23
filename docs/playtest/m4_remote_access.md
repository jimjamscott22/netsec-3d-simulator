# Playtest checklist: m4_remote_access

Plan task 4.5. Run on the lowest-spec machine available (Compatibility
renderer, Intel HD 4000-class target). Ideally one run is by someone who has
not read the solution. Record findings under "Findings"; each bug becomes a fix
commit plus a regression test where it touches the sim, and every shortcut
becomes a regression test in `tests/scenario/test_m4_remote_access.gd`.

Setup: `godot --path .`, start from the main menu with a save that has
completed M1 to M3 but not M4 (or play them first). Note machine, OS, build.
The answer is in the `solution` of `scenarios/m4_remote_access.json`; a
new-player run should not open it.

## 1. Flow
- [ ] Mission select lists four missions, "Remote Hands" last. With a save that
      has not completed M3, mission 4 reads Locked and its Start button is
      disabled. All four rows, Settings, Credits and Quit fit at 1280×720.
- [ ] After completing mission 3, mission 4 reads Not started and starts.
- [ ] The briefing card is readable, names R1, R2, PC-A, PC-B, the two networks,
      the user netadmin and its secret, and closes with a clear key.
- [ ] HUD shows 3 objectives. The SSH line reads "(172.16.20.1 does not answer)"
      at the start. It shows "H hint · Tab objectives" and no "Spare cables" line.
- [ ] The debrief card appears on completion, fits on a 1280×720 screen with
      Continue visible, and Continue returns to the menu.
- [ ] Progress is saved (`user://progress.json`) and the menu shows mission 4
      as Completed.

## 2. The room
- [ ] R1 and S1 sit in rack A (slots 1 and 3), R2 in rack B (slot 1). PC-A is on
      desk 1, cabled to S1; PC-B is on desk 2, cabled straight to R2. The
      R1–R2 cable runs between the racks. No spare cable is needed.
- [ ] Every cable is locked: trying to unplug one says so.
- [ ] The crosshair names R1's and R2's console ports and both PC screens;
      interacting opens the right terminal. Esc returns to the room.

## 3. Routing
- [ ] At the start, PC-A's ping to 172.16.20.10 times out and H shows the
      routing hint (both routes, both directions).
- [ ] `show ip route` on each router lists only its connected and local
      routes; after `ip route` it lists the static route with `S` and
      `[1/0] via`.
- [ ] With only R1's route, the ping still fails and the hint still fits (the
      reply has no way back).
- [ ] With both routes, the ping objective ticks. A default route
      (`ip route 0.0.0.0 0.0.0.0 …`) on each router also works.
- [ ] Typos read sensibly: a bad mask, a next hop that is not an address, and
      `no ip route` of a route that isn't there.

## 4. SSH from PC-A
- [ ] Before any setup, `ssh -l netadmin 172.16.20.1` on PC-A times out.
- [ ] As each piece goes in on R2, the HUD and the H hint move to the next one:
      hostname, domain name, RSA key, `transport input ssh`, `login local`,
      user.
- [ ] `crypto key generate rsa` before `ip domain-name` refuses with the IOS
      message; after it, it prints the key name `BRANCH.corp.local`.
- [ ] Once set up, `ssh -l netadmin 172.16.20.1` asks for a password without
      echoing it; a wrong one says so and the right one gives `BRANCH>`.
- [ ] At `BRANCH>`, `show ip interface brief` and `show ip route` work;
      `show running-config` needs `enable`.
- [ ] On BRANCH, `enable` without an enable secret says `% No password set`;
      with one set, it asks for it. `exit` closes the connection and returns to
      `C:\>`.
- [ ] `ssh` from R1's console (`ssh -l netadmin 172.16.20.1` in privileged
      mode) also works and nests the BRANCH prompt.

## 5. Fairness and shortcuts
- [ ] SSH set up on R1 instead of R2 does not tick the SSH objective.
- [ ] Moving PC-B's gateway onto R1 (an address on R1's Gi0/1) breaks the ping
      instead of passing it; the ping objective needs the path through R2.
- [ ] Renaming R1 BRANCH does not tick the hostname objective.
- [ ] Claiming 172.16.20.1 as a /32 on R1 and running SSH there does not tick
      the SSH objective: the HUD says R1 answered, not R2.
- [ ] PC-A and PC-B are locked: their addresses can't be changed.
- [ ] Nothing during play shows the solution beyond what the briefing and
      hints give.

## 6. Performance (lowest machine)
- [ ] Steady frame rate in the room, including the corner views that see both
      racks (record FPS: ____).
- [ ] No hitch opening or closing a terminal, or on the SSH login.
- [ ] Load time from menu to room (record: ____ s).

## 7. New-player run (exit criterion)
- [ ] Finished from mission select without reading the solution. Time: ____ min.
- [ ] Did they think of the route back on their own, or from the hint? Did
      the SSH hints name each missing piece clearly? Where did they get stuck? ____

## Findings

First scripted run (December 16, 2026): see `results/m4_remote_access/PLAYTEST.md`
for findings 1–4. Add findings from the human runs below, numbered from 5.

| # | Area | What happened | Severity | Fix / test |
|---|------|---------------|----------|------------|
|   |      |               |          |            |
