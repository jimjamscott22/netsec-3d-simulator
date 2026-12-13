# M3 web patch playtest

December 9, 2026. Tested `7fe2ddc` (task 3.9) plus the fixes in the commit that adds this file. The checklist is `docs/playtest/m3_web_patch.md`.

Linux container, Godot 4.7.2, Compatibility renderer at 1280×720. The rendered run used Xvfb and Mesa llvmpipe (software OpenGL, no GPU). A temporary driver script, kept outside the repository, sent real key and action events through the viewport and placed the player within reach of targets; each interaction used the game's crosshair ray and the interact action, and the curl commands were typed key by key. The run used a fresh save file in a scratch data folder. It was run several times while the fixes below went in; the last run had 90 passing checks and none failing.

| Checklist section | Result | Evidence |
|---|---|---|
| Flow | Passed | The menu listed the three missions in order. Patch Tuesday read Locked on a fresh save and after mission 1 alone, and Not started after mission 2. The briefing showed ticket SEC-2310, named `curl` and `edit`, and closed with Enter. The HUD showed six objectives, five of them as "Next step: …", with "Tab objectives" alone (no hint prompt, no spare-cable line). The debrief waited while the terminal was open, showed both diffs and four OWASP links, Continue went back to the menu, and the mission saved as Completed. |
| Room | Passed | The crosshair reached PC-1's screen and WEB1's console and opened each terminal. |
| curl on PC-1 | Passed | `?` and `cu?` helped and kept the typed text. A plain page answered and ticked nothing. An unquoted URL with spaces printed usage; a wrong port, a host name and `ftp://` each gave their own error. The injection returned "Welcome, admin!" and ticked `sqli_proved`. |
| Server console and editor | Passed after fixes | `ls`, `cat`, read-only `edit` on a log and `edit` on a missing file behaved. The editor hid the terminal, started the caret in the region, and undid typing on a locked line and Backspace at the region's start. `addslashes` and `strip_tags` were refused with the hint; the prepared statement and `htmlspecialchars` were accepted. Esc warned once about unsaved changes and closed at once after a save. Several common fixes were refused (finding 3); auto-indent is finding 5. |
| Order and retests | Passed after fixes | The retest objective waited for a new curl, and Up recalled it (finding 1). The XSS objectives unlocked only after the login page's three. Fixing first left the fix objective locked and the exploit unprovable; the player could not see why (finding 2) and the HUD did not redraw (finding 4). |
| Fairness and shortcuts | Passed | Through `Sim.write_patch`/`vuln_patched`, 14 SQL injection and 13 XSS variants were judged: deleting or commenting the line, `addslashes`, `quote()`, `prepare` with concatenation, `prepare` then `query`, executing the wrong variable, returning early, `strip_tags`, `str_replace`, `urlencode`, `addslashes`, `htmlspecialchars_decode`, escaping then echoing the raw value, and dropping the echo were all refused. Every one is a `reject_fixtures` entry, so the validator checks them on every load. A `.bak` copy is not a route (`test_a_backup_is_not_a_route_with_the_exploit`). |
| Performance | Smoke measurement only | Software rendering gave 39–51 FPS idle in the room and 0.7 s from menu to the first room frame (4.3 s on the very first cold run, shader compilation on the CPU). These say nothing about the target hardware. |
| New-player run | Open | The run used the known fixes. |

## Findings

| # | Area | What happened | Severity |
|---|---|---|---|
| 1 | Terminal | Closing a console threw away its history, so every retest meant retyping the long injection URL. **Resolution: fixed.** The terminal keeps each device's history across close and reopen (the IOS mode still starts over) and forgets it when a scenario loads; `CliSession.restore_history`; tests `test_history_survives_closing_and_reopening_a_console`, `test_loading_a_scenario_forgets_the_history` and three `restore_history` tests in `tests/cli/test_cli_session.gd`. | Medium |
| 2 | Order | A player who fixed the code before proving the exploit hit a silent dead end: the exploit answered "Login failed." and nothing said why or how to get the old code back. **Resolution: fixed.** The proving objective now says "the code is already fixed, so the exploit can't work: put the old code back to prove the hole first", WEB1 keeps read-only `login.php.bak` and `search.php.bak`, and the briefing mentions them. Tests `test_fixing_first_tells_the_player_how_to_get_back`, `test_once_proved_the_already_fixed_detail_never_shows`, `test_web1_keeps_read_only_backups_of_the_original_code`; the driver restored the backup and proved the exploit. | High |
| 3 | Patch matcher | Eight correct, common fixes were refused: a single-quoted query or echo, `array()` instead of `[]`, the query in a variable, a named `:name` placeholder, `$_GET['user']` inline, `bindParam`/`bindValue`, `htmlentities`, `ENT_*` flags with a charset, and escaping into a variable before the echo. **Resolution: fixed.** The accept patterns allow them; 8 SQL injection and 7 XSS accept fixtures and new reject fixtures for each near miss (for example a `:name` query with a positional array, an escaped variable with `$q` echoed). | High |
| 4 | HUD | The HUD redrew only on objective, config and link events, so after a save or a curl that flipped nothing its details were stale (the finding 2 message never appeared). **Resolution: fixed.** It also redraws on `patch_applied` and `http_requested`; test `test_m3_details_follow_saves_and_requests` (fails with the fix removed). | Medium |
| 5 | Editor | `indent_automatic` is on, but Enter in the driver's run did not carry the indent to the new line. It may be the synthetic key events. **Resolution: no change.** The matcher ignores whitespace outside strings, so the fix is accepted either way; the checklist line now asks the human run to confirm. | Low |
| 6 | Performance | Only software rendering was available. **Resolution: recorded** as a smoke measurement; the real check is R.2 on the target spec. | Low |

All 1,363 GdUnit4 tests passed across 74 suites after the fixes, and the simulation purity check and its self-test passed.

## Still open for a human

This run was scripted under Xvfb with software rendering, so these are unverified: movement and typing feel, frame rate on the lowest-spec machine, whether the hints are enough to find both fixes without the answers, whether auto-indent works with a real keyboard (finding 5), and the new-player run. Task 3.10 stays unticked until they are done.

## December 12, 2026 follow-up on finding 5

Reproduced on `fef4c93` with Godot 4.7.2 on Ubuntu, Compatibility renderer,
1280×720, Xvfb and llvmpipe. A temporary driver loaded each mission directly
and opened the terminal or viewer. It sent keys and mouse movement through
X11 with xdotool. This was a focused input check, not a new-player run.

In WEB1's terminal, typing `edit /var/www/login.php` and pressing Enter opened
the editor. Enter at the initial caret moved from a two-space indent to column
zero. A four-space indent survived as a tab. The same happened in `search.php`.
**Fixed** by matching CodeEdit's indentation to the source files. Both pages
now keep two spaces on Enter and six after typing four more spaces and text.
The regression test is `test_enter_keeps_the_two_space_indent_in_the_patch_region`.
Esc warned about unsaved changes, a second Esc restored the terminal, and
closing the terminal restored the room and mouse capture.

### Shared movement and screen checks

In each mission, Enter dismissed the briefing. Short W/S and A/D presses
moved in opposite directions and returned to spawn. The player stayed on
the floor. Left Ctrl lowered the camera from 1.65 m to 0.95 m and releasing
it restored standing height. Relative mouse motion changed yaw and pitch.

In M1 the S1 terminal suppressed 3D rendering while typing `show vlan brief`.
In M2, F2 switched from the log viewer to the report form with 3D still
disabled. Esc restored rendering and mouse capture in both missions.

The driver initially triggered a focus error by switching scenes before
deferred focus ran. Waiting six frames on the menu between missions cleared
it. These checks do not rate movement feel, puzzle difficulty or hardware
performance. The three new-player runs remain open.
