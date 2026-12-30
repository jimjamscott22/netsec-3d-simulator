# M7 "Middleman": ARP spoofing and Dynamic ARP Inspection

Design for mission 7, `m7_arp_spoof`. The tasks are 7.1 to 7.4 in
[`IMPLEMENTATION_PLAN.md`](../../IMPLEMENTATION_PLAN.md). The plan's ticks say
what is built.

## Intent

Mission 6 showed a rogue box breaking a network. Mission 7 shows the quieter
kind: everything works, and someone is reading it. The player learns that ARP
believes whoever answers, how to spot that from `arp -a`, and how Dynamic ARP
Inspection (DAI) checks ARP against the DHCP snooping binding table from
mission 6, with an ARP access list for devices that have no lease.

**Goals.** One new idea per step: see it, block it, repair what blocking broke.
Reuse mission 6's room layout and models.

**Non-goals.** Packets, ARP caches and timeouts; DAI's extra `validate` checks,
rate limits and err-disable; a packet capture or the stolen data itself; IP
Source Guard.

**Anti-goals.** A mission that can be passed without looking at ARP, or one
where the fix is to shut reception off.

## Approaches

| Approach | Trade-off |
| --- | --- |
| **Silent interception** (chosen) | True to real ARP spoofing. Pings can't detect it, so it needs an objective that asks who an address resolves to |
| Black hole: claim the gateway and drop | Less work, but plays like mission 6 |
| Interception with a captured login | Clearer stakes, but needs a simulated login and a log to read |

## The mission

**Ticket.** An audit found intranet passwords being used from outside. Nothing
is broken. Last week's change (DHCP snooping on the staff switch) is still in
place. Find out who is in the middle and shut them out.

### Layout

| Device | Place | Role |
| --- | --- | --- |
| R1 `CORE` | rack A | Gateway and DHCP server, as in M6. Read-only to the player |
| S1 `STAFF-SW` | rack A | The switch the player configures. Snooping is already on for VLAN 10, Gi0/1 trusted |
| INTRA | rack A | Intranet server, 10.0.50.10 |
| SW2 `RECEPTION-SW` | rack B | Plain switch behind S1 Fa0/5, password unknown |
| IMPLANT | rack B | A small box someone added to reception (server model). DHCP; its shell is read-only and it has no files |
| PRINT | rack B | Print server, static 192.168.10.20 |
| PC-A, PC-B | desks | Staff PCs on DHCP |

IMPLANT claims R1's address and both PCs' addresses. All cables are locked and
there are no spares.

### Playing it

1. `ping` to INTRA works from both PCs.
2. `arp -a` on PC-A: 192.168.10.1 and another address (IMPLANT's own) have the
   **same MAC**. `ping` PRINT, then `arp -a` also shows PRINT's MAC.
3. On S1: `ip arp inspection vlan 10`, and on Gi0/1
   `ip arp inspection trust`. `arp -a` is now clean.
4. PRINT has stopped answering: it has no lease, so no binding.
   `show ip arp inspection log` shows its address and MAC being dropped.
5. On S1, allow exactly that pair:

```
arp access-list PRINT-ARP
 permit ip host 192.168.10.20 mac host 0200.0000.00NN
ip arp inspection filter PRINT-ARP vlan 10
```

### Objectives

| Type | Passes when |
| --- | --- |
| `arp_entry` PC-A → R1, PC-B → R1 | the PC reaches the real gateway |
| `arp_entry` R1 → PC-A, R1 → PC-B | replies reach the real PCs |
| `ping` PC-A and PC-B to INTRA, `via` R1 | staff still work |
| `ping` PC-A to PRINT, `to_device` PRINT | the print server is repaired |
| `config` S1 `arp_inspection.trusted_ports` equals `["Gi0/1"]` | only R1's port skips inspection |
| `config` S1 `dhcp_snooping.enabled` equals true, `dhcp_snooping.vlans` equals `[10]` and `dhcp_snooping.trusted_ports` equals `["Gi0/1"]` | last week's protection is still in place |
| `config` S1 `Fa0/5` is an access port in VLAN 10 | the office can't be moved to a VLAN the protection doesn't cover |

## Rules of the simulation

**No cache.** Who an address resolves to is worked out when asked, like DHCP
offers. `arp -a` on a PC lists each address on its subnet that answers right
now. A real cache lists only what was used and lags behind changes.

**Who answers.** A device that spoofs an address beats the real owner, because
real attackers keep re-sending. This applies only while the spoofer's reply can
reach the asker and the spoofer can reach the real owner to pass traffic on.

**Interception is invisible to ping.** The spoofer forwards everything, so a
spoofed path delivers like the real one, with the same hops. There is no
`tracert`, and TTL is not modelled.

**Inspection.** It acts in a VLAN once `ip arp inspection vlan <n>` is set; it
doesn't need snooping to be on, but without bindings only the access list can
allow anything. ARP entering an untrusted port must match the access list or a
snooping binding (address and MAC), in that order. A `deny` entry drops it
without falling back to bindings. Trust is separate from snooping's trust.

**Both directions.** A delivery needs the request and the reply to pass. A
static host behind an untrusted port therefore can't talk at all: ping fails
with the new reason `ARP_BLOCKED`. DHCP and SSH rules are otherwise unchanged.

**MACs.** Router interfaces on the subnet need one too: every device gets a
fixed address from its place in device id order. Existing host MACs must not
change. Printed Cisco style on the switch, `0200.0000.0001`, and Windows style
(`02-00-00-00-00-01`) on PCs, as `ipconfig /all` does.

**Scenarios.** New keys: a switch may start with DHCP snooping on (vlans and
trusted ports), and a host may list the devices it
impersonates (not addresses, since the PCs' come from DHCP). The loader applies
snooping before the first leases, so the binding table starts full.

## Commands added

- PC: `arp -a`.
- Switch: `ip arp inspection vlan <n>`, `ip arp inspection trust` (interface),
  `arp access-list <name>` with `permit|deny ip host <ip> mac host <mac>`
  (new mode `config-arp-nacl`), `ip arp inspection filter <name> vlan <n>`,
  their `no` forms, `show ip arp inspection`, `show ip arp inspection log`,
  `show arp access-list`, and running-config lines.

## Objective type `arp_entry`

```json
{ "id": "gw_a", "type": "arp_entry", "from": "PC-A", "to": "R1", "description": "PC-A reaches the real gateway" }
```

It passes if `from`, asking for `to`'s address on their shared subnet, gets
`to` itself. Naming a device and not an address suits DHCP clients. Hint
reasons: `ARP_SPOOFED`, `ARP_BLOCKED`, `ARP_NO_ANSWER` (no shared subnet, or
no path).

## Shortcuts and what stops them

Each row becomes a test in `tests/scenario/test_m7_arp_spoof.gd`.

| Shortcut | Stopped by |
| --- | --- |
| Shut S1 Fa0/5, or move it to another VLAN | PRINT's `ping` |
| Trust Fa0/5 | the PC → R1 `arp_entry` and the `config` objective |
| An access list that permits everything, or IMPLANT's MAC with R1's address | `arp_entry` (only `host` pairs can be written) |
| Fix only the PCs' view of the gateway | the R1 → PC `arp_entry` pair |
| Move the whole office to another VLAN, or make every port a trunk, and list the PCs' pairs | the Fa0/5 `config` objective |
| Move DHCP snooping's trust to Fa0/5 | the `dhcp_snooping.trusted_ports` objective |
| Turn DHCP snooping off (the bindings stop applying), after listing the PCs' own pairs in the access list | the `dhcp_snooping` `config` objectives |
| Trust every port | `config` and `arp_entry` |
| Fix it on R1, SW2 or IMPLANT | passwords the player isn't given (R1, SW2); IMPLANT's shell is read-only |
| Unplug IMPLANT | locked cables |

## Calls made here, for you to check

- **The print server needs an ARP access list**, not a DHCP address. It is what
  an admin does for a static device, and it is the mission's real puzzle. It
  costs one new CLI sub-mode.
- **`show ip arp inspection log`** is stateless: it lists what is being dropped
  now. Real IOS keeps a history.
- **Names:** "Middleman" for the mission and `IMPLANT` for the rogue box.
- **Debrief** says that DAI stops the lie but not the box, that HTTPS would
  have protected the passwords, and that they should be changed.

## Left to the builder

Class and file names, how the binding table is cleared when snooping is turned
off, exact IOS output layouts (check them against Cisco's docs), and the task
split.
