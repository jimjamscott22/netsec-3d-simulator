# Playtest checklist: m3_web_patch

Plan task 3.10. Run on the lowest-spec machine available (Compatibility
renderer, Intel HD 4000-class target). Ideally one run is by someone who has
not read the solution or the PHP fixes. Record findings under "Findings"; each
bug becomes a fix commit plus a regression test where it touches the sim, and
every bypass of a fix becomes a `reject_fixtures` entry in
`scenarios/m3_web_patch.json`.

Setup: `godot --path .`, start from the main menu with a save that has
completed M1 and M2 but not M3 (or play them first). Note machine, OS, build.
The fixes are in `scenarios/m3_web_patch.json`; a new-player run should not
open it.

## 1. Flow
- [ ] Mission select lists "Day One: Get Them Talking", "Who Knocked?" and
      "Patch Tuesday" in that order. With a save that has not completed M2,
      mission 3 reads Locked and its Start button is disabled.
- [ ] After completing mission 2, mission 3 reads Not started and starts.
- [ ] Briefing card (ticket SEC-2310) appears, is readable, and closes with a
      clear key. The two curl commands and the two `edit` commands in it can be
      read and copied by eye without ambiguity (quotes, `?`, `<`, `>`).
- [ ] HUD shows 6 objectives in order: three for the login page, then three for
      the search page. Later ones read "[ ] Next step: …" until the earlier steps pass. It
      shows "Tab objectives" only: no "H hint" prompt and no "Spare cables" line.
- [ ] Debrief card appears on completion: both fixes as a before/after diff, an
      explanation of each hole, and four OWASP links. Continue returns to the menu.
- [ ] Progress is saved (`user://progress.json`) and the menu shows mission 3
      as Completed.

## 2. The room
- [ ] WEB1 sits in rack A (slot 1) and the switch in slot 3, both cabled; PC-1
      is on desk 1 and cabled to the switch. No spare cable is needed.
- [ ] The crosshair names WEB1's console port and PC-1's screen; interacting
      opens the right terminal. Esc returns to the room.

## 3. curl on PC-1
- [ ] Both briefing commands can be typed key by key, including `?`, `'`, `<`
      and `>`, and print the vulnerable page ("Welcome, admin!" and the echoed
      script tag). `sqli_proved` ticks after the first one.
- [ ] `?` on its own, after `cu` or after `curl ` still shows help.
- [ ] A plain page (`curl http://10.0.10.5/login.php?user=alice`) answers but
      does not tick anything.
- [ ] Errors read sensibly: unquoted URL with spaces (usage), wrong port
      (connection refused), host name instead of an IP (could not resolve), an
      `ftp://` URL (protocol not supported).
- [ ] Up arrow recalls the last curl for the retest.

## 4. Server console and editor
- [ ] On WEB1, `ls /var/www`, `cat /var/www/login.php` and `help` work; `edit`
      on a log says it is read-only; `edit` on a missing file says so.
- [ ] `edit /var/www/login.php` hides the terminal and opens the editor with the
      whole file, line numbers and the editable lines marked. The caret starts in
      the editable region.
- [ ] Typing on a locked line is undone at once and the status line says why.
      Joining the region onto a locked line (Backspace at its start, Delete at
      its end) is undone too.
- [ ] Ctrl+S on a wrong fix says "Saved, but this isn't a fix yet" with the
      hint; on the right fix it says the fix is accepted.
- [ ] Indentation inside the region does not matter: a fix typed with no indent,
      or with extra indent, is still accepted.
- [ ] Esc with unsaved changes warns once; a second Esc discards. Esc after a
      save closes at once. The terminal comes back with its transcript, and Up
      recalls the last curl on PC-1 even after closing and reopening its screen.
- [ ] `cat` shows the saved code afterwards.

## 5. Order and retests
- [ ] Fixing login.php before proving the exploit leaves the fix objective
      locked, and the exploit can then no longer be proved (the page says
      "Login failed."). The HUD says the code is already fixed and to put the old
      code back; `cat /var/www/login.php.bak` shows the original, and the player
      recovers by restoring it, proving the exploit, then fixing it again.
- [ ] After a fix, `sqli_retested` ticks only after the curl is run again.
      Saving again (even unchanged) needs another retest.
- [ ] The search page objectives stay locked until the login page's three pass.

## 6. Fairness and shortcuts (every bypass becomes a reject fixture)
- [ ] Non-fixes are refused with the hint: deleting the code, commenting it
      out, `addslashes`, `prepare` on the concatenated string, `strip_tags`,
      `str_replace` of `<script>`, removing the echo.
- [ ] Equivalent real fixes are accepted: single or double quotes in the SQL,
      `array($user)` instead of `[$user]`, `htmlspecialchars($q, ENT_QUOTES)`,
      comments and extra spaces.
- [ ] Nothing during play shows the accepted patterns, the fixes or the
      exploit payloads beyond what the briefing gives.

## 7. Performance (lowest machine)
- [ ] Steady frame rate in the room (record FPS: ____).
- [ ] No hitch opening or closing the terminal or the editor, or saving.
- [ ] Load time from menu to room (record: ____ s).

## 8. New-player run (exit criterion)
- [ ] Finished from mission select without reading the solution. Time: ____ min.
- [ ] Did they find the fix from the hint alone? Where did they get stuck? ____

## Findings

First scripted run (December 9, 2026): see `results/m3_web_patch/PLAYTEST.md`
for findings 1–6. Add findings from the human runs below, numbered from 7.

| # | Area | What happened | Severity | Fix / test |
|---|------|---------------|----------|------------|
|   |      |               |          |            |
