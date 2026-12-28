# M6 "Wrong Turn": rogue DHCP and DHCP snooping

Design for mission 6, `m6_rogue_dhcp`. The tasks are 6.1 to 6.5 in
[`IMPLEMENTATION_PLAN.md`](../../IMPLEMENTATION_PLAN.md). The plan's ticks say what is built.

## The mission

**Ticket.** Since this morning, staff can't open the intranet server. The
network team changed nothing. Find out why and make sure it can't happen again.

**What happened.** Someone plugged a home router into the reception switch. It
runs a DHCP server, so staff PCs get its addresses and its gateway, and their
traffic goes to a box that can't reach the intranet.

**What the player learns.** How a PC gets its address, how to spot a rogue DHCP
server from `ipconfig /all`, and how DHCP snooping stops one: server messages
are accepted only on trusted ports.

### Layout

| Device | Place | Role |
| --- | --- | --- |
| R1 `CORE` | rack A | Real DHCP server and gateway. Gi0/0 192.168.10.1/24, Gi0/1 10.0.50.1/24. The pool excludes 192.168.10.1 to .20 |
| S1 `STAFF-SW` | rack A | The switch the player configures. All used ports are access VLAN 10 |
| INTRA | rack A | Intranet server, 10.0.50.10, behind R1 |
| SW2 `RECEPTION-SW` | rack B | Plain switch in VLAN 1, uplinked to S1 Fa0/5 |
| HOME | rack B | The home router. Gi0/0 192.168.1.1/24, DHCP server, no other link |
| PRINT | rack B | Reception's print server, static 192.168.10.20 |
| PC-A, PC-B | desks | Staff PCs on DHCP, S1 Fa0/1 and Fa0/2 |

S1 Gi0/1 goes to R1. SW2 Fa0/1 goes to S1, Fa0/2 to HOME, Fa0/3 to PRINT.
Every cable is locked and there are no spares. PRINT replaces the reception PC
of the first sketch, because the room has two desks and both are in use.

HOME is a `router_2port`, so no new 3D model is needed.

### Playing it

1. `ipconfig /all` on PC-A shows 192.168.1.100, gateway and DHCP server
   192.168.1.1. `ipconfig /release` and `/renew` bring the same lease back.
2. On R1, `show ip dhcp binding` works in user EXEC and is empty: R1 never
   leased an address to these PCs.
3. On S1: `ip dhcp snooping`, `ip dhcp snooping vlan 10`, and on Gi0/1
   `ip dhcp snooping trust`.
4. `ipconfig /renew` on both PCs. They get 192.168.10.x from R1.
5. `show ip dhcp snooping` and `show ip dhcp snooping binding` confirm it.

### Objectives

| Type | Passes when |
| --- | --- |
| `dhcp_lease` PC-A from R1, and PC-B from R1 | see below |
| `ping` PC-A and PC-B to 10.0.50.10, `to_device` INTRA, `via` R1 | staff reach the intranet |
| `ping` PC-A to 192.168.10.20, `to_device` PRINT | reception still works |
| `config` S1 `dhcp_snooping.trusted_ports` equals `["GigabitEthernet0/1"]` | only R1's port is trusted |

## Rules of the simulation

**No clock.** A lease changes only on `/release`, `/renew`, `/set` or at mission
load. Leases are infinite, which IOS can do too (`lease infinite`), so no
expiry time is ever shown.

**Who answers.** A DHCP server is a router with a pool whose interface shares a
VLAN with the client. When several can be reached, a pool marked
`answers_first` wins, then device id order. HOME is marked. This matches real
life: before offering an address, IOS pings it twice to check that it is free,
so a home router usually answers sooner.

**Which address.** The client's earlier address from that server if there is
one, otherwise the lowest free address in the pool that is not excluded.

**Snooping.** It acts in a VLAN once both the global command and
`ip dhcp snooping vlan <n>` are set. An offer entering the switch through an
untrusted port in that VLAN is dropped. Ports are untrusted by default, so
turning it on with no trusted port blocks R1 as well. Turning snooping on
doesn't touch existing leases: the player must renew.

**A renew nobody answers** prints the Windows timeout error and keeps the old
lease. After `/release` the PC has no address (real Windows would pick
169.254.x.x; that is left out).

**MAC addresses.** The `show` tables and `ipconfig /all` print one, so each host
gets a fixed, locally administered address derived from its place in device id
order. It is display only: forwarding stays free of MACs and ARP.

## Objective type `dhcp_lease`

```json
{ "id": "lease_a", "type": "dhcp_lease", "from": "PC-A", "server": "R1", "description": "PC-A gets its address from R1" }
```

It passes only if the host's lease came from `server` **and** a renew right now
would get `server` again. The second half is needed. Checked on the current
sim with this layout: shutting Fa0/5 gets PC-A to the intranet once it has an
R1 address, so shut, renew, `no shutdown` would otherwise finish the mission
with the home router still able to answer.

`NetworkSim.dhcp_check(host_id)` works this out without changing state, as
`ssh_check` does. When the objective fails it reports the first match, and
mission hints can use these names:

| Reason | Meaning |
| --- | --- |
| `DHCP_BLOCKED` | No offer arrives, and snooping dropped one from `server` |
| `DHCP_NO_SERVER` | No offer arrives for another reason |
| `DHCP_WRONG_SERVER` | A renew now would get another server's lease |
| `DHCP_STALE_LEASE` | A renew now would get `server`, but the host hasn't renewed |

## Shortcuts and what stops them

Each row becomes a test in `tests/scenario/test_m6_rogue_dhcp.gd`.

| Shortcut | Stopped by |
| --- | --- |
| Shut S1 Fa0/5, or move it to another VLAN | PRINT's `ping` |
| Shut Fa0/5, renew, open it again | `dhcp_lease` checks a renew now |
| Type the address by hand | PCs are `locked`, which refuses `/set` but allows `/release` and `/renew` |
| Unplug HOME | Locked cables |
| Fix it on SW2 or HOME | Console password and enable secret the player isn't given |
| Re-address R1 or build another VLAN there | R1 has an enable secret; its `show` commands still work |
| Trust every port, or Fa0/5 | `dhcp_lease` and the `config` objective |
| Trust Gi0/1 but never turn snooping on | `dhcp_lease` |

## Left out

- Building a DHCP pool on IOS. R1's is part of the scenario. It would make a
  good task of its own later.
- Option 82. On real gear, a snooping switch adds it to requests and an IOS
  DHCP server may then refuse them. The debrief says so and names the usual
  fix, `no ip dhcp snooping information option`.
- Snooping rate limits, DHCP starvation, DHCP relay.
- ARP spoofing. It suits mission 7: Dynamic ARP Inspection checks ARP against
  the snooping binding table this mission introduces.
- Finding and removing the home router. The debrief says that this comes next,
  and that a hostile rogue server could read traffic, not just break it.
