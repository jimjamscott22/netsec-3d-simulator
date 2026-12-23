# Playtest checklist: m2_log_triage

Plan task 2.12. Run on the lowest-spec machine available (Compatibility
renderer, Intel HD 4000-class target). Ideally one run is by someone who has
not read the solution or the logs' story. Record findings under "Findings"; each
bug becomes a fix commit plus a regression test where it touches the sim.

Setup: `godot --path .`, start from the main menu with a save that has not
completed M2 (delete `user://progress.json` for a clean run). Note machine, OS,
build. The answers are in `scenarios/m2_log_triage.json`; a new-player run
should not open it.

## 1. Flow
- [ ] Mission select lists "Day One: Get Them Talking" and "Who Knocked?" in
      that order. With a fresh save, mission 2 reads Locked and its Start
      button is disabled.
- [ ] After completing mission 1, mission 2 reads Not started and starts.
- [ ] Briefing card (ticket SEC-2231) appears, is readable (including the
      Bonus paragraph), and closes with a clear key.
- [ ] HUD shows 3 report objectives, each with "(3 attempts left)", then two
      greyed lines "Bonus: Next step: …". It shows "H hint · Tab objectives"
      and no "Spare cables" line.
- [ ] Debrief card appears on completion with the report answers and the cited
      log lines, and Continue returns to the menu.
- [ ] Progress is saved (`user://progress.json`) and the menu shows mission 2
      as Completed.

## 2. The room and the SOC desk
- [ ] Two server models sit in rack A (slots 1 and 2), with a socket and a
      console port on the front; EDGE (a router) sits in slot 4, cabled to
      web1 and to rack B.
- [ ] Rack B holds the provider's router (ISP), a switch, two servers (INET1,
      INET2) and a small router (CPE) in front of INET2, all cabled; none of
      their labels gives the attacker away.
- [ ] A third desk stands between the two PC desks with a monitor on it. The
      monitor is lit, and the crosshair reads "SOC monitor" when aimed at it.
- [ ] On mission 1 the same monitor is dark and shows no prompt.
- [ ] Interacting with the monitor opens the log viewer; Esc returns to the room.

## 3. Log viewer
- [ ] Three files are listed, each with its device, path and line count, and
      none is cut off. Up/Down change the file.
- [ ] Lines show their file line numbers and are readable at 1280x720.
- [ ] Typing in the filter keeps only matching lines (any letter case) and
      highlights each match; the count line says "N of M lines".
- [ ] A filter with no match says so. A filter containing `[` and `]` works.
- [ ] The filter text stays when switching files and clears when the viewer is
      reopened.
- [ ] PgUp/PgDn scroll. F2 (or the "File report" button) opens the report form.

## 4. Server consoles
- [ ] The console port on WEB1 and DB1 opens a shell with prompt `analyst@web1:/$`;
      Esc closes it.
- [ ] `ls /var/log`, `cat`, `grep` (with and without `-i`, and `-c` to count),
      `wc -l`, `tail -n` and `help`
      work and match what the viewer shows.
- [ ] Errors read sensibly (unknown file, wrong usage, unknown command).

## 5. Report form
- [ ] One row per field: Attacker IP (an IPv4 box), Attack type (a list of six
      options), Compromised account (a text box).
- [ ] A wrong answer says "Not correct." and the attempts drop by one.
- [ ] A malformed IP, an empty box or an unpicked option is explained and costs
      nothing.
- [ ] A right answer shows "Solved", locks the row, and keeps the answer shown.
- [ ] Enter in a box submits that field; Esc closes the form.
- [ ] Completing the last field ends the mission; the debrief waits until the
      form is closed.

## 6. Failing and retrying
- [ ] Using up the attempts on any field closes any open window at once and
      shows the failed card: "TICKET FAILED", the failed objective marked `[!]`,
      the answers, what you filed and the evidence lines.
- [ ] Esc does not dismiss the card. Tab moves focus between Retry and Main menu,
      and Enter picks the button with focus (Retry to start with).
- [ ] Retry reloads the mission with 3 attempts on every field and shows the
      briefing again. Main menu leaves for the menu. Nothing is saved as completed.

## 7. Fairness (the answer must come from the logs)
- [ ] The answers do not appear in the briefing, the HUD, the form or any view
      during play.
- [ ] One address (203.0.113.45) fails dozens of logins and then gets in as
      `deploy`; no other address does both.
- [ ] The scanner (192.0.2.88, a handful of failures, never gets in) and the
      legitimate `deploy` key logins from the CI server do not confuse a careful
      reader into a wrong answer.
- [ ] The attack-type list has six options, so guessing it is not a coin flip.

## 8. Bonus: block the attacker on EDGE
- [ ] Before the attacker's IP is reported, both bonus lines stay greyed, even
      after an access list is put on EDGE.
- [ ] After reporting 203.0.113.45 the bonus unlocks: the block line reads
      "(still gets there; only the reply is lost)" (the provider lets nothing
      from our side into the attacker's network, but the attacker's packets
      still reach web1) and "Everyone else can still reach web1" is ticked.
- [ ] On EDGE: `access-list 10 deny host 203.0.113.45`, `access-list 10 permit
      any`, `interface g0/1`, `ip access-group 10 in` ticks the block line, and
      the other line stays ticked. `show access-lists` shows the list.
- [ ] Blocking `203.0.113.0 0.0.0.255`, or leaving out `permit any`, unticks
      "Everyone else…"; H then shows the access-list hint.
- [ ] Shutting EDGE Gi0/1 does not tick the block line; H shows the shutdown hint.
- [ ] ISP, PROVIDER-SW and CPE ask for a console password that isn't in the
      briefing; `ping` from EDGE to any address in the logs fails the same way,
      even after re-addressing EDGE as web1.
- [ ] Filing the last report field ends the mission; the debrief lists both
      bonus lines (`[x]` when done, `[ ]` when not) and the ACL commands.
- [ ] Finishing the report without the bonus still completes the mission.

## 9. Performance (lowest machine)
- [ ] Steady frame rate in the room (record FPS: ____).
- [ ] No hitch opening or closing the viewer, the form or the terminal, or
      scrolling a 100-line log.
- [ ] Load time from menu to room (record: ____ s).

## 10. New-player run (exit criterion)
- [ ] Finished from mission select without reading the solution. Time: ____ min.
- [ ] Which clue did they find first, and where did they get stuck? ____

## Findings

First scripted run: see `results/m2_log_triage/PLAYTEST.md`. The bonus
replays with `tools/playtest/m2_log_triage.txt` (see the "Bonus" section there).
| # | Area | What happened | Severity | Fix / test |
|---|------|---------------|----------|------------|
|   |      |               |          |            |
