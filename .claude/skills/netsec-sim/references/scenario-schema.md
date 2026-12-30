# Scenario schema

Each mission is one JSON file in `res://scenarios/`, named `<id>.json`.
`sim/scenario/validator.gd` (`ScenarioValidator.validate(data, file_id)`)
checks the whole file before the loader builds any state. It returns every
problem at once as `<json path>: <problem>` strings, such as
`devices[1].config.interfaces["Gi0/9"]: unknown interface "GigabitEthernet0/9" for model switch_24`
(an empty list means valid). A mistake is reported once: a device with a bad
model doesn't also flag its links and objectives. JSON numbers arrive as floats,
and a whole-number float counts as an integer. Passing `file_id` checks `id`
against the file name.

Keys and objective types that belong to a later milestone are rejected with
`is not supported yet (arrives in M<n>)` until that milestone adds their rules:
router/switch
`users`/`domain_name`/`lines` (M4). (`no_ping` objectives arrived in M5, task
5.3.) Any other unknown key is an error, which catches typos.

## Loading

`NetworkSim.load_scenario(data, file_id = "")` runs the validator and returns a
`LoadResult` (`ok`, `errors`). A bad file changes nothing. A good one replaces
the whole sim state: devices with their starting config (a router's physical
ports start shut, hostname defaults to the id), start links (`locked` defaults
to false), reserved ports, `spare_cables`, log files (read with `query_logs`), server
services, source files and vulns (read with `read_file` and `patch_views`) and the
player's report (filed with `submit_report`, read with `report_view`). Loading
emits no signals; the world reads `scenario_view()` (title, briefing, hints, each
device's placement and ordered physical interface list, links, reserved ports,
log descriptors `{source, file, lines}`, report fields `{id, label, kind,
options}` and `report_max_attempts()`; never objectives, report answers or
`solution`) and `device_view()` afterwards.

## Top level

| Key | Type | Required | Notes |
| --- | --- | --- | --- |
| `schema_version` | int | yes | Currently `1`. Bump it on breaking changes and migrate files. |
| `id` | string | yes | snake_case, matches the file name |
| `sequence` | int | yes | Position in the campaign (1, 2, 3…), unique across files. Mission select sorts by it and unlocks a mission once the previous one is done |
| `title` | string | yes | Shown in the mission HUD |
| `briefing` | string | yes | 1–4 sentences, written in the voice of the in-game boss/ticket |
| `devices` | array | yes | See Devices |
| `links` | array | yes | Cables present at start; may be empty |
| `spare_cables` | int | no | Cables the player can place; default 0 |
| `reserved_ports` | array of `"<device>:<port>"` | no | Ports no cable may use (start links included). Use them to block topology shortcuts |
| `logs` | array | no | Log files; each entry has `source` (device id), `file` (path), and `lines`. See Logs and reports |
| `report` | object | no | Report `fields` and optional `max_attempts`. See Logs and reports |
| `objectives` | array | yes | At least one |
| `hints` | array | no | Keyed by fail reason (see Hints) |
| `debrief` | string | no | Shown after the mission ends, via `debrief_view()`: what was fixed and how a real admin would do it |
| `solution` | array | yes | Known solution, used by the smoke test only — never shown in game |

## Devices

```json
{
  "id": "S1",
  "type": "switch",
  "model": "switch_24",
  "hostname": "S1",
  "rack": "rack_a",
  "slot": 3,
  "config": { }
}
```

- `type`: `router` | `switch` | `host` | `server`.
- `model` picks the interface list and the 3D model from a model catalog in
  `sim/devices/models.gd`, for example:
  - `router_2port`: Gi0/0–Gi0/1
  - `switch_24`: Fa0/1–Fa0/24, Gi0/1–Gi0/2
  - `pc`: Eth0
  - `server`: Eth0
- `id` is letters, digits, `-` and `_` (ports are written `<id>:<interface>`),
  unique. `hostname` is optional, one word. `type` and `model` must agree.
- `rack` + `slot` (integer from 1) place a router, switch or server in the world.
  Hosts use `desk` instead, never `rack`/`slot`. Two devices can't share a
  rack slot or a desk.
- `config` is the **starting** state, which is often deliberately broken:
  - Router: `interfaces`, `routes`, `acls`, `dhcp_pool`, `enable_secret`,
    `console_password`. Switch: `interfaces`, `vlans`, `dhcp_snooping`,
    `enable_secret`, `console_password`. (`users`, `domain_name`, `lines` arrive in M4.)
    `console_password` (one word) means `line console 0` has it and `login`.
    Give gear the player must not use both: without the console password,
    user EXEC still runs `show ip route` and most other `show` commands.
  - Host: `ip`, `mask`, `gateway`, and `locked` (default false; true means
    the player can't change the host's addressing). `ip` and `mask` come together.
    `dhcp: true` instead of those three: the host asks for a lease once the
    scenario's links exist, and `locked` still lets the player renew it.
  - Server: as host, plus `files`, `services` and `vulns` (M3; see Patch
    regions below and docs/SPEC.md §7.5). Hosts may not have them.
  - M7, host or server: `"arp_spoof": ["R1", "PC-A"]` makes it answer ARP
    requests for those devices' addresses with its own MAC, ahead of the real
    owner. It lists other devices with addresses (not switches), not addresses,
    so a new lease changes nothing. It is never shown to the player.
  - M7, switch: `"dhcp_snooping": {"vlans": [10], "trusted_ports": ["Gi0/1"]}`
    starts snooping on, before the hosts take their first leases, so the
    binding table is full when the player arrives. Both keys are required.
- Interface names in the file may be short form; the loader normalizes them.
  Two spellings of one interface are an error.

### Interface fields

`interfaces` maps a name to an object of these fields (all optional):

| Device | Field | Value |
| --- | --- | --- |
| router | `admin_up` | true / false (a router's physical ports start shut) |
| router | `ip` + `mask` | an IPv4 address and a contiguous mask, given together |
| router subinterface | `dot1q_vlan` | VLAN id 1 to 4094 (subinterfaces only) |
| router (and subinterface) | `acl_in`, `acl_out` | a standard ACL number 1 to 99 that the router's `acls` defines (`ip access-group <n> in\|out`) |
| switch | `admin_up` | true / false |
| switch | `mode` | `"access"` or `"trunk"` |
| switch | `access_vlan` | VLAN id 1 to 4094 |
| switch | `trunk_allowed` | non-empty list of VLAN ids, each once; leave out to allow all |

A router may start with subinterfaces (`Gi0/0.10`) of its real ports; a switch
may not. The same tables are `ScenarioFields.ROUTER_INTERFACE_FIELDS` /
`SWITCH_INTERFACE_FIELDS` / `HOST_FIELDS`.

`vlans` is `{ "<id>": "<name>" }` (a one-word name). `routes` is a list of
`{ "network", "mask", "next_hop" }`; `network` must be a network address for
`mask`.

`acls` (routers) is `{ "<1-99>": [entry, ...] }`, a standard ACL per number
with at least one entry, in order. An entry is
`{ "action": "permit"|"deny", "source": "<ipv4>"|"any", "wildcard": "<ipv4>" }`;
`wildcard` is optional (no wildcard means one host) and not used with `"any"`.
The loader builds the same `AclEntry` list `access-list` would, so
`show access-lists`, the resolver and `config` objectives (`["interfaces",
"Gi0/1", "acl_in"]`, null for none) treat it exactly like a typed list. M2
uses it on the locked provider router:

```json
"acls": { "1": [ { "action": "permit", "source": "198.18.10.10" } ] },
"interfaces": { "Gi0/0": { "ip": "198.18.0.1", "mask": "255.255.255.252", "acl_in": 1 } }
```

`dhcp_pool` (routers, M6) makes the router a DHCP server:

```json
"dhcp_pool": { "name": "STAFF", "network": "192.168.10.0", "mask": "255.255.255.0", "default_router": "192.168.10.1",
               "excluded": [ { "from": "192.168.10.1", "to": "192.168.10.20" } ], "answers_first": false }
```

`excluded` and `answers_first` are optional. One of the router's `interfaces`
must have an address in that network with that mask; only hosts that share its
VLAN are served. When a host can hear several servers, one with
`answers_first` wins (a home router beats IOS, which pings an address before
offering it), then device id order. Leases never expire.

## Links

```json
{ "a": "S1:Fa0/1", "b": "PC-A:Eth0", "locked": false }
```

- `locked: true` means the player can't unplug it.
- Every endpoint must exist, and each port can be used once. Only physical
  interfaces have sockets (not subinterfaces), and a cable joins two different devices.
- No link may use a port listed in `reserved_ports`, and `connect_link`
  rejects them during play. A port can be reserved once.

## Logs and reports (M2)

```json
"logs": [
  { "source": "WEB1", "file": "/var/log/auth.log",
    "lines": [
      { "t": "2026-03-14T02:11:05Z", "text": "sshd[811]: Failed password for root from 203.0.113.45", "src_ip": "203.0.113.45", "geo": "NL" }
    ] }
],
"report": {
  "fields": [
    { "id": "attacker_ip", "label": "Attacker IP", "kind": "ipv4",
      "evidence": [ { "source": "WEB1", "file": "/var/log/auth.log", "line": 1 } ] },
    { "id": "attack_type", "label": "Attack type", "kind": "choice", "options": ["Brute force", "Port scan"] }
  ],
  "max_attempts": 3
}
```

**Logs.** A log entry has a `source` device id (any device in the file), a
`file` path, and a `lines` array (it may be empty). Every declared
`(source, file)` pair must be unique across `logs`, whether or not any report
`evidence` references it, so `query_logs(source_id, file, ...)` always
identifies a single log. The same path on two devices is two logs.

- `file`: an absolute path with no spaces and no trailing `/`
  (`/var/log/auth.log`), so the server shell can take it as one token. The
  shell shows a device's files as one tree, so no path may sit inside another on
  the same device: `/var/log` can't be a log when `/var/log/auth.log` is one
  (`/var/log/auth.log.1` is fine).
- Each line is an object: `text` (required, one line), `t` (optional timestamp
  text, one line; display only, the sim never reads the clock), `src_ip`
  (optional IPv4, feeds the threat map and the `src_ip` filter), `geo`
  (optional, two uppercase letters, ISO 3166 alpha-2).
- Lines are numbered from 1 in file order. `LogFilter` substring and regex
  filters test the line as the player sees it: `t`, a space, then `text`.

**Report.** `fields` is a non-empty array; `max_attempts` (integer from 1,
default 3) limits wrong submissions per field.

- `id`: snake_case, unique. `label`: non-empty string.
- `kind`: `ipv4`, `choice` or `text`. A `choice` field needs `options`, an array
  of at least two different non-empty strings; other kinds must not have them.
- `evidence` (optional, may be empty): an array of
  `{ "source", "file", "line" }` references. Every supplied pair must identify a
  declared log, and `line` must be an integer from 1 through that log's line
  count. The loader rejects invalid evidence references before building state.

**Answers.** A report field's expected answer is the `equals` of its `report`
objective (see Objectives). Every field needs exactly one such objective: a
field with none has no answer, and two for one field would disagree.

**Filing.** `NetworkSim.submit_report(field, value)` returns a `ReportResult`.
Answers match case-insensitively with surrounding whitespace trimmed and inner
runs of it collapsed (`"  brute   FORCE "` is `"Brute force"`). A `choice` value
must be one of the options (it is filed in the option's own spelling) and an
`ipv4` value an address; text must be non-empty. A value that cannot be an answer
is refused with `INVALID_VALUE` and costs nothing, as do unknown fields, a field
already solved and a field out of attempts. A right answer solves the field; a
wrong one costs an attempt. Either emits `report_submitted(field, correct)` and
re-checks the objectives. Once the mission has ended (completed or failed) every
submission is refused with `MISSION_OVER`. `report_view()` shows per field `attempts_left`,
`last_value` and `solved`, never the answers.

The validator reports each mistake once. When a log's own `source` or `file` is
invalid, evidence that matches no log is not flagged on top of it; a bad report
`kind` doesn't also flag `options`; and when the field list is malformed, or a
`report` objective's `field` matches nothing, neither the objective nor the field
it meant is flagged again.

## Objectives

Every objective has `id`, `type`, `description` (player-facing), and its
type's params, and may have `order` and `bonus` (see below). All objective types are pure predicates over sim state.

| `type` | Params | Passes when |
| --- | --- | --- |
| `ping` | `from`, `to_ip`, `to_device` (optional), `via` (optional) | `NetworkSim.ping(from, to_ip).success`; if `to_device` is set, it is the last entry in `hops`; if `via` is set, that device is in `hops` |
| `no_ping` | `from`, `to_ip`, `expect_reason` (required), `at` (optional) | ping fails **with exactly that `fail_reason`**, e.g. `ACL_DENIED` (M5). `expect_reason` is a `FailReason` name other than `NONE`; `from` must not be a switch. While the ping gets through, the detail is "still reachable"; while its request arrives and only the reply is lost (`PingResult.reply_failed`), it is "still gets there; only the reply is lost", with no hint, since the source is not cut off; while it fails for another reason, the objective reports that reason and its hint, with detail "unreachable for another reason". With `at` (a device id), the ping must also fail on that device; a drop elsewhere reads "blocked, but not at <at>", with no hint, so a block on the wrong router does not count. The validator requires a `ping` objective with the same `from` or the same `to_ip` |
| `ssh` | `from`, `to_ip`, `user`, optional `to_device` | `NetworkSim.ssh_check(from, to_ip, user).ok`: the address answers a ping from `from`, and the router or switch that owns it has a non-factory hostname, a domain name, an RSA key, vty line 0 with `transport input ssh` and `login local`, and the user (M4). `from` must not be a switch; `user` is one word. No password is checked. With `to_device` (a router or switch), the device that answers must be that one, or the objective fails with detail "reached, but X answered, not Y" (so a /32 for `to_ip` on another router is not a way round) |
| `dhcp_lease` | `from`, `server` | `NetworkSim.lease_check(from, server).ok`: `from` has a lease from `server` **and** a renew right now would get that server again (M6). The second half stops a player shutting a rogue server's port, renewing and opening it again. `from` must be a host with `"dhcp": true`, `server` a router with a `dhcp_pool` |
| `arp_entry` | `from`, `to` | `NetworkSim.arp_check(from, to).ok`: `from`, asking for `to`'s address on a network they share, is answered by `to` itself (M7). `from` and `to` are two different hosts, servers or routers. A clean ping in one direction can hide a poisoned cache in the other, so ask for both |
| `report` | `field`, `equals` | the player has filed the right answer for report field `field` (M2). `equals` must suit the field's kind: an IPv4 address, exactly one of a `choice`'s `options`, or non-empty text. At most one per field |
| `config` | `device`, `path`, `equals` | a config value matches. `path` is a key (`"hostname"`) or an array of keys, with interface names normalized (`["interfaces", "Gi0/1", "mode"]`). An object `equals` matches when every key in it matches |
| `vuln_patched` | `device`, `vuln` | the vuln's patch region fully matches an `accept` pattern (M3; see docs/SPEC.md §7.5). `device` must be a server and `vuln` one of its vulns |
| `exploit_test` | `from`, `device`, `vuln`, `expect` | the HTTP log shows the exploit working (`vulnerable`) or, after the fix, failing (`patched`) (M3; see docs/SPEC.md §7.6). `from` must be a PC (`host`), `device` a server, `vuln` one of its vulns, `expect` `vulnerable` or `patched` |

**Isolation objectives must not be cheesable.** A bare "ping fails" check
would pass if the player unplugged a cable, shut a port or deleted a route.
So `no_ping` always names the failure the mission is teaching, and the
validator rejects a `no_ping` without `expect_reason`. A `no_ping` objective
must also be paired with a `ping` objective that has to keep working and
shares its `from` or its `to_ip` (e.g. block Sales → Server while
Accounting → Server still succeeds); the validator rejects one without, so
breaking the network wholesale fails the mission.

Objective `id`s are snake_case and unique. `ping`: `from` must be a device that
can send (not a switch), `to_ip` an IPv4 address, `via` a router.

**`config` paths.** `path` is a key or a list of keys:

| Device | Path | `equals` |
| --- | --- | --- |
| any | `["hostname"]` | one word |
| router, switch | `["interfaces", <name>]` | an object of interface fields (each may be null), or null for "doesn't exist" |
| router, switch | `["interfaces", <name>, <field>]` | that field's value, or null for "not set" |
| switch | `["vlans", <id>]` | the VLAN's name, or null for "doesn't exist" |
| switch | `["dhcp_snooping", "enabled"]` | true or false |
| switch | `["dhcp_snooping", "vlans"]`, `["dhcp_snooping", "trusted_ports"]` | a list of VLAN ids, or of port names (short forms allowed), in any order; `[]` for none. Null is not allowed |
| switch | `["arp_inspection", "vlans"]`, `["arp_inspection", "trusted_ports"]` | as the `dhcp_snooping` lists (M7). Inspection trust is separate from snooping trust |
| host, server | `["ip"]`, `["mask"]`, `["gateway"]`, `["locked"]` | the value, or null |

`<name>` may be short form. A router path may name a subinterface that doesn't
exist yet (the player creates it). `dot1q_vlan` is for subinterfaces only.
`equals` is required; `null` is a real value.

Objectives can set `"order": n` (an integer from 1) for missions that unlock steps one at a time.
An ordered objective is locked (shown greyed, never passes) until every
objective with a lower `order` passes. By default, all objectives are
visible and can be completed in any order.

**Bonus objectives.** `"bonus": true` (default false) makes an objective
extra credit: `mission_completed` fires once every objective that is *not* a
bonus passes, and a bonus that can no longer pass (a `report` out of attempts)
never fires `mission_failed`. At least one objective must not be a bonus. A
bonus may have an `order` and is locked like any other, but it never locks
another objective (an earlier open bonus doesn't hold back a later step).
The HUD and the debrief prefix its line with "Bonus: "; `ObjectiveState.bonus`
and each `DebriefView.objectives()` entry's `bonus` say which they are. Mission
select shows a star for such a mission, earned once all its bonus objectives
have passed (`Progress.is_bonus_earned`). Play
stops when the mission completes, so a bonus counts only if it passed before
then. A required `no_ping` needs a required `ping` partner; a bonus `no_ping`
may pair with a bonus `ping`. M2 uses this for its "block the attacker" bonus,
ordered after the attacker-IP report so the tick can't reveal the attacker.

## Evaluation

`NetworkSim.objective_states()` returns one `ObjectiveState` per objective, in
file order, computed fresh from live state (empty until a scenario loads).
`ObjectiveEvaluator` re-checks everything after every `link_changed`,
`config_changed`, `report_submitted`, `patch_applied` and `http_requested` (never polled), emits `objective_updated(id, passed)` for each
objective whose `passed` changed, in file order, then `mission_completed(id)`
once, the first time all pass. Loading signals nothing; reloading resets this.

- `ping`: a failed ping sets `fail_reason` and the matching `hint`. A ping that
  succeeds but misses a condition has `fail_reason` NONE and a `detail`:
  `reached, but <last hop> answered, not <to_device>` (checked first), or
  `reached, but not through <via>`.
- `ssh`: a failure sets `ssh_reason` (`SshResult.FailReason`) and a `detail`
  naming what is missing and where: `R1 has no domain name`, `R1 has no RSA
  key`, `R1 still has its factory hostname`, `R1's vty lines don't accept SSH`,
  `R1's vty lines don't check local users`, `R1 has no user "admin"`,
  `PC-B answers, but it is not a router or switch`. An unreachable target has
  `ssh_reason` `UNREACHABLE`, the ping's `fail_reason` and its hint, and the
  detail `<to_ip> does not answer`. When `to_device` is set and another device
  answers, `ssh_reason` stays `NONE`, there is no hint, and the detail is
  `reached, but <answering> answered, not <to_device>`.
- `dhcp_lease`: a failure sets `lease_reason` (`LeaseCheck.FailReason`), its hint
  and a `detail`. The first that fits:

  | Reason | When | `detail` |
  | --- | --- | --- |
  | `DHCP_BLOCKED` | no offer arrives, and snooping dropped one from `server` | `a switch drops R1's offers` |
  | `DHCP_NO_SERVER` | no offer arrives for another reason | `no DHCP server answers PC-A`, `PC-A is not connected` or `PC-A has a static address` |
  | `DHCP_WRONG_SERVER` | a renew now would get another server | `a renew now would not get it from R1` |
  | `DHCP_STALE_LEASE` | a renew now would get `server`, but the host has no lease from it | `PC-A has not renewed its address yet` |
- `arp_entry`: a failure sets `arp_reason` (`ArpResult.Reason`), its hint and a
  `detail`, which never names who answers instead:

  | Reason | When | `detail` |
  | --- | --- | --- |
  | `ARP_SPOOFED` | something other than `to` answers | `PC-A's ARP for R1 gets the wrong MAC` |
  | `ARP_BLOCKED` | a switch's inspection drops the answer or the question | `a switch drops the ARP between PC-A and R1` |
  | `ARP_NO_ANSWER` | nobody answers (cut off, shut, or an end has no address) | `PC-A gets no ARP answer for R1` |
- `config` values: "not set" reads as null (no `ip`, `dot1q_vlan` 0, a trunk
  that allows every VLAN, an empty host gateway), so `equals: null` passes
  exactly then. A missing interface or VLAN is null too. An object `equals`
  needs every key it names to match, and ignores the rest. `trunk_allowed`
  compares as a set.
- `order`: an objective is locked while any objective with a lower `order` has
  not passed. A locked objective is never passed and has no `fail_reason`,
  `ssh_reason`, `hint` or ping result; a locked one holds back the ones above it too, so a
  step re-locks if an earlier one stops passing. No `order` means never locked.
- `report`: passes once the field is solved. Until then `detail` reads
  `3 attempts left` (`1 attempt left`). A field that runs out of attempts
  unsolved can never pass: its objective is `failed` (`detail` "out of
  attempts"), even while locked, and stays failed until the scenario reloads.
- `vuln_patched`: passes while `NetworkSim.vuln_patched(device, vuln)` is true,
  so saving broken code again un-passes it. After a save that is not an
  accepted fix, `detail` reads `the saved code is not an accepted fix yet`.
- `exploit_test`: reads `NetworkSim.http_log()`, keeping only entries with this
  `from` as `src_id`, `device` as `dst_device` (the server that answered, so the
  same vuln id on another server never counts) and `vuln` as `vuln_id` (set only
  when the request carried that vuln's exploit payload). `vulnerable` passes once
  any of them got `VULNERABLE`, and stays passed. `patched` passes only while the
  vuln is patched and the latest of them got `PATCHED` with the vuln's current
  `patch_rev`; otherwise `detail` reads `patch the code first`, `run the exploit
  again to prove the fix` (no request yet) or `run the exploit again since your
  last save` (the latest is from before the latest save).
- Failing the mission: the first time any objective is `failed`, the sim fills
  `debrief_view()` (`completed()` false; each objective carries `passed` and
  `failed`) and emits `mission_failed(scenario_id, objective_id)` for the first
  failed objective in file order, once. The mission has then ended:
  `submit_report` refuses with `MISSION_OVER`, as it does after completion, and
  `mission_completed` can no longer fire. Reloading resets all of it.

## Patch regions (M3)

A server's `config` may carry three more keys (full example in docs/SPEC.md §7.5):

- `files`: an object of absolute path (no spaces, no trailing `/`) → the file's
  text. A server's source files and its logs share one tree, so a source path
  can't equal a log path on the same device or sit inside one (or contain one).
- `services`: an array of `{id, port, root}`, all required. `id` is snake_case
  and unique on the server, `port` an integer from 1 to 65535 not used by another
  service on it, `root` an absolute directory path.
- `vulns`: an array of vulns. Every key is required except `reject_fixtures`,
  `explain` and `learn_more`:
  - `id`: snake_case, unique on the server (two servers may share a vuln id).
  - `kind`: `sqli` or `xss`. `service`: a service id on the same server.
    `route`: a path such as `/login.php`, with no spaces, query or fragment.
  - `region`: `{file, first_line, last_line}`. `file` is one of the server's
    `files`; the lines are 1-based and inclusive, `first_line <= last_line`, and
    `last_line` is inside the starting file (a trailing newline only ends the
    last line, so it adds none).
  - `accept`: a non-empty array of regexes. Each must compile on its own and
    inside the matcher's `\A(?:…)\z` anchors.
  - `accept_fixtures` (at least one) must each be accepted, and
    `reject_fixtures` (may be empty) must each be rejected, by `PatchMatcher`
    (normalize, then full-match any `accept` pattern). The starting region text
    must not already be accepted. These are checked only when every `accept`
    pattern compiles.
  - `hint`: non-empty text shown when a save is rejected.
  - `exploit`: `{param, payload, vulnerable_body, patched_body}`, all non-empty
    strings; `payload` is not blank, and the two bodies differ.
  - `explain` (M3 debrief, optional): non-empty text saying what the hole was
    and how the fix closes it.
  - `learn_more` (M3 debrief, optional): a non-empty array of `{label, url}`
    links, `label` non-empty and `url` an `https://` URL with no spaces. The
    debrief card shows each as a link that opens in the player's browser.

At the end of the mission `DebriefView.patches()` lists every vuln (servers by
id, vulns in file order) with its `kind`, `file`, `explain`, `learn_more`, the
region's starting code (`before`), the code as last saved (`after`), whether
that is an accepted fix (`fixed`) and a `LineDiff` of the two (`diff`). None of
it is in any view during play.

Each vuln's region is a 1-based inclusive range in its starting file. A
scenario may declare at most one patch region for each `(device, file)` pair;
the validator rejects a second region in the same file before state is built,
whether its range is identical, overlapping or apart, and the error names both
vuln ids and the file path. Regions in different files are independent.

The loader stores each file as prefix + region + suffix (`SourceFile`) and
copies only `{id, port, root}` of each service. Views never expose `files`,
`vulns`, `accept` patterns, fixtures or `exploit` metadata.

## Hints

```json
"hints": [
  { "reason": "VLAN_MISMATCH", "text": "PC-A and PC-B are plugged into different VLANs." },
  { "reason": "ADMIN_DOWN", "text": "Something is plugged in but administratively down." }
]
```

When a `ping` objective fails, the HUD can show the hint matching the
resolver's `fail_reason`; an `ssh` objective shows the hint for its
`ssh_reason`, or for the ping's reason when the target doesn't answer, a `dhcp_lease`
objective the one for its `lease_reason`, and an `arp_entry` one for its
`arp_reason` (`ARP_BLOCKED` is also a ping reason, and one hint serves both). Hints are
optional; reasons without one show nothing. `reason` is a `PingResult.FailReason`
name other than `NONE`, or an `SshResult.FailReason` name other than `NONE`,
`UNREACHABLE` and `BAD_PASSWORD`, or a `LeaseCheck.FailReason` name other than
`NONE`, or `ARP_SPOOFED` or `ARP_NO_ANSWER` (`ObjectiveEvaluator.hint_reasons()`), with at
most one hint per reason. `ScenarioView.hints()` returns them as
`{reason: <name>, text}`.

## Solution

A non-empty list of `{ "device": "...", "commands": [ ... ] }`,
`{ "link": { "a": "...", "b": "..." } }` and/or
`{ "report": { "field": "<report field id>", "value": "..." } }` steps. A
`report` step files `value` for that field through `submit_report`; the smoke
test fails the step if the sim refuses it or the answer is wrong, and the
validator checks the field exists and `value` is a non-empty string.

M3 adds two more `device` steps; a device step has exactly one of `commands`,
`patch` or `http`:

- `{ "device": "WEB1", "patch": { "vuln": "sqli_login", "text": "..." } }`
  saves `text` into the vuln's patch region through `write_patch`, as the code
  editor does. `device` must be a server and `vuln` one of its vulns; `text` is
  a non-empty string. The smoke test fails the step unless the saved text is an
  accepted fix, so a broken solution is reported at the step, not later.
- `{ "device": "PC-1", "http": "http://10.0.10.5/login.php?user=..." }` sends
  one request through `http_request`, as `curl` does. `device` must be a PC and
  the URL one curl can send (the validator reports the curl `(1)`, `(3)` or `(6)`
  error otherwise). The step fails only on a curl error; a page that shows the
  exploit still working is a normal answer.

The smoke test
(`tests/scenario/test_scenario_smoke.gd`, replay logic in
`tests/support/scenario_runner.gd`) runs for every `*.json` in `scenarios/`
with no registration. It asserts the file loads (its `id` must equal the file
name), that at least one objective fails at the start, then applies the steps
in order through `connect_link`, CLI sessions, `submit_report`, `write_patch`
and `http_request` (stopping at the first step
the sim refuses), then asserts that every objective passes and that
`mission_completed` fired once. When a later milestone adds a solution step
type, add it to `ScenarioRunner._apply_step` and the validator's
`_check_solution_step`. The validator also checks
that the solution is playable: a link step can't use a reserved port or a port
that is already cabled (by a start link or an earlier step), and the link steps
can't outnumber `spare_cables`.

## Full example (M1)

```json
{
  "schema_version": 1,
  "id": "m1_vlan_ping",
  "sequence": 1,
  "title": "Day One: Get Them Talking",
  "briefing": "Accounting (PC-A) and Sales (PC-B) can't reach each other. The router is racked and cabled to the switch. Make PC-A ping PC-B.",
  "devices": [
    { "id": "R1", "type": "router", "model": "router_2port", "hostname": "Router", "rack": "rack_a", "slot": 1, "config": {} },
    { "id": "S1", "type": "switch", "model": "switch_24", "hostname": "Switch", "rack": "rack_a", "slot": 3,
      "config": { "vlans": { "10": "ACCOUNTING" },
                  "interfaces": { "Fa0/1": { "mode": "access", "access_vlan": 10 } } } },
    { "id": "PC-A", "type": "host", "model": "pc", "hostname": "PC-A", "desk": "desk_1",
      "config": { "ip": "192.168.10.10", "mask": "255.255.255.0", "gateway": "192.168.10.1", "locked": true } },
    { "id": "PC-B", "type": "host", "model": "pc", "hostname": "PC-B", "desk": "desk_2",
      "config": { "ip": "192.168.20.10", "mask": "255.255.255.0", "gateway": "192.168.20.1", "locked": true } }
  ],
  "links": [
    { "a": "R1:Gi0/0", "b": "S1:Gi0/1", "locked": true },
    { "a": "S1:Fa0/1", "b": "PC-A:Eth0", "locked": true }
  ],
  "spare_cables": 1,
  "reserved_ports": ["R1:Gi0/1"],
  "objectives": [
    { "id": "ping_ab", "type": "ping", "from": "PC-A", "to_ip": "192.168.20.10", "to_device": "PC-B", "via": "R1",
      "description": "PC-A can ping PC-B through the router" },
    { "id": "trunk", "type": "config", "device": "S1", "path": ["interfaces", "Gi0/1", "mode"], "equals": "trunk",
      "description": "S1 Gi0/1 is a trunk" },
    { "id": "sub10", "type": "config", "device": "R1", "path": ["interfaces", "Gi0/0.10"],
      "equals": { "dot1q_vlan": 10, "ip": "192.168.10.1", "mask": "255.255.255.0" },
      "description": "Gi0/0.10 is VLAN 10's gateway (192.168.10.1/24)" },
    { "id": "sub20", "type": "config", "device": "R1", "path": ["interfaces", "Gi0/0.20"],
      "equals": { "dot1q_vlan": 20, "ip": "192.168.20.1", "mask": "255.255.255.0" },
      "description": "Gi0/0.20 is VLAN 20's gateway (192.168.20.1/24)" },
    { "id": "parent_noip", "type": "config", "device": "R1", "path": ["interfaces", "Gi0/0", "ip"], "equals": null,
      "description": "Gi0/0 itself has no IP address" }
  ],
  "hints": [
    { "reason": "NO_LINK", "text": "PC-B isn't cabled to anything yet." },
    { "reason": "NO_GATEWAY", "text": "Hosts in different subnets need a router to reach each other." },
    { "reason": "VLAN_MISMATCH", "text": "Check which VLAN each switch port is in." }
  ],
  "solution": [
    { "link": { "a": "S1:Fa0/2", "b": "PC-B:Eth0" } },
    { "device": "S1", "commands": [
      "enable", "configure terminal",
      "vlan 20", "name SALES", "exit",
      "interface fa0/2", "switchport mode access", "switchport access vlan 20", "exit",
      "interface gi0/1", "switchport mode trunk", "end" ] },
    { "device": "R1", "commands": [
      "enable", "configure terminal",
      "interface gi0/0", "no shutdown", "exit",
      "interface gi0/0.10", "encapsulation dot1Q 10", "ip address 192.168.10.1 255.255.255.0", "exit",
      "interface gi0/0.20", "encapsulation dot1Q 20", "ip address 192.168.20.1 255.255.255.0", "end" ] }
  ]
}
```
