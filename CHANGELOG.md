# Changelog

What changed in each release of NetSec 3D Simulator, newest first. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions
follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html): a tag such as
`v1.0.0` is a release, and a tag with a suffix such as `v1.0.0-rc.2` is a
pre-release.

Every pull request that changes what a player sees or does adds a line under
**Unreleased**. To cut a release, rename that heading to the version and date
(`## [1.0.0-rc.2] - 2026-12-23`), start a new empty Unreleased section above it,
add the version's link at the bottom, merge that, and push the tag. The release
workflow uses the section as the release notes and refuses a tag that has none
(see "Making a release" in the README).

## [Unreleased]

### Added

- Mission 7, "Middleman": a box at reception answers ARP for the gateway and
  the staff PCs and reads their traffic. Spot it with `arp -a` and stop it with
  Dynamic ARP Inspection on the staff switch.
- Mission select shows a star for a mission with a bonus objective: an outline
  until you earn it, filled once you have. Replaying without the bonus keeps the
  star. A bonus earned before this change was not saved, so earn it once more.
- `arp -a` on PCs, and `ip arp inspection`, `arp access-list` and their `show`
  commands on switches.
- Sounds for cabling, a link coming up, a refused cable, an objective passing,
  the mission ending and ping replies. The Volume setting now controls them.
- A Console text size setting (Normal, Large, Extra large) for the terminal,
  log viewer and code editor.
- Rebindable keys (Settings, then Controls) and an Invert mouse look setting.

### Changed

- A port's label says whether its link is up, down, reserved or has no cable,
  and the light on a plugged port that is down blinks, so colour isn't the
  only sign.
- The interface now grows with the window, so text stays readable on large and
  high-resolution screens.

## [1.0.0-rc.3] - 2026-12-29

Six missions: the third release candidate adds mission 6.

### Added

- Mission 6, "Wrong Turn": staff PCs get their addresses from a home router
  someone plugged in at reception. Find it with `ipconfig /all` and stop it with
  DHCP snooping on the staff switch (#58, #59).

### Changed

- The main menu opens on the next mission to play, scrolled into view, instead
  of always on mission 1 (#59).

## [1.0.0-rc.2] - 2026-12-28

Five missions: the second release candidate adds missions 4 and 5.

### Added

- Mission 4, "Remote Hands": a second router in rack B, static routes both
  ways, and SSH to the far router as BRANCH. Behind it, `enable secret`,
  `username … secret`, `ip domain-name`, `crypto key generate rsa`, `line vty`
  with `transport input ssh` and `login local`, `ip route` and `show ip route`,
  and `ssh -l` on IOS and the PC shell (#38, #39, #40, #41).
- Mission 5, "Front Door": static NAT for the staff PC to a provider's web
  server, then a standard ACL on R1 to block the guest PC. Behind it,
  `access-list`, `ip access-group`, `show access-lists`, `ip nat inside|outside`,
  `ip nat inside source static` and `show ip nat translations` (#42, #43, #44,
  #45, #46).
- Bonus objectives. Mission 2 gained one: block the attacker with an ACL on the
  edge router once you have reported the IP (#48).
- A pause menu: Esc in the room opens Resume, Settings and Main menu (#48).
- `grep -c` and `wc -l` in the server shell (#50).
- A credits screen on the main menu (#37).
- Console passwords (`line console 0`, `password`, `login`), and `show`
  commands in user EXEC mode (#52).
- The build's version in the corner of the main menu (#53).
- The web demo deploys to GitHub Pages on a stable release tag (#36).
- DHCP, not used by a mission yet: `ipconfig /all`, `/release` and `/renew` on
  PCs and `show ip dhcp binding` on routers (#55, #56), and DHCP snooping on
  switches with `ip dhcp snooping`, `ip dhcp snooping vlan`,
  `ip dhcp snooping trust`, `show ip dhcp snooping` and its `binding` table
  (#57). The notes on the GitHub release left these out.

### Changed

- A global command typed in an interface, VLAN or line sub-mode now drops back
  to `(config)#`, as IOS does (#49).
- The mission list on the main menu scrolls when it no longer fits the
  window (#52).
- The README has a GIF of mission 1, play and download links, and credits (#36).

### Fixed

- The patch editor keeps two-space indentation.

## [1.0.0-rc.1] - 2026-12-13

The first release candidate, with three missions.

### Added

- Mission 1, "Day One: Get Them Talking": cable the room, set up VLANs and
  router-on-a-stick from an IOS-style console, and ping across.
- Mission 2, "Who Knocked?": triage the logs from the SOC desk and file a
  report.
- Mission 3, "Patch Tuesday": patch a vulnerable web app in the code editor
  and prove the fix with `curl`.
- The main menu with mission select, settings and saved progress; the briefing
  and debrief cards; the mission HUD.
- Windows, Linux and Web builds.

[Unreleased]: https://github.com/jimjamscott22/netsec-3d-simulator/compare/v1.0.0-rc.3...HEAD
[1.0.0-rc.3]: https://github.com/jimjamscott22/netsec-3d-simulator/compare/v1.0.0-rc.2...v1.0.0-rc.3
[1.0.0-rc.2]: https://github.com/jimjamscott22/netsec-3d-simulator/compare/v1.0.0-rc.1...v1.0.0-rc.2
[1.0.0-rc.1]: https://github.com/jimjamscott22/netsec-3d-simulator/releases/tag/v1.0.0-rc.1
