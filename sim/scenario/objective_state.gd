class_name ObjectiveState
extends RefCounted
## One objective's live status, as returned by NetworkSim.objective_states()
## (SPEC §3.3). Every call builds fresh instances from the current sim state, so
## changing one has no effect on the sim or on later calls. It carries no
## `equals` value or any other answer.

enum Type { PING, CONFIG, REPORT, VULN_PATCHED, EXPLOIT_TEST, SSH, NO_PING, DHCP_LEASE, ARP_ENTRY }

var id: String
var type: Type = Type.PING
var description: String
## 0 when the objective has no `order`.
var order: int = 0
## A bonus objective (`"bonus": true`) is extra credit: the mission completes
## without it and it never fails the mission. It may wait for earlier steps
## (`order`), but never locks another objective.
var bonus: bool = false
## An ordered objective waits for every objective with a lower `order` to pass.
## A locked objective is never passed, and shows no reason or hint.
var locked: bool = false
var passed: bool = false
## Can no longer pass: a `report` objective whose field ran out of attempts.
## Stays true until the scenario is reloaded, even while the objective is locked.
var failed: bool = false
## `ping` objectives, and `ssh` ones whose target doesn't answer: why the ping
## failed, else NONE. `no_ping` objectives: the reason the ping fails when it is
## not the expected one, else NONE.
var fail_reason: PingResult.FailReason = PingResult.FailReason.NONE
## `ssh` objectives only: the first missing SSH precondition, else NONE.
## UNREACHABLE comes with `fail_reason`.
var ssh_reason: SshResult.FailReason = SshResult.FailReason.NONE
## `dhcp_lease` objectives only: why the lease doesn't count yet, else NONE.
var lease_reason: LeaseCheck.FailReason = LeaseCheck.FailReason.NONE
## `arp_entry` objectives only: why the answer isn't the right one, else NONE.
var arp_reason: ArpResult.Reason = ArpResult.Reason.NONE
## The scenario's hint for `fail_reason`, `ssh_reason`, `lease_reason` or
## `arp_reason`, or "".
var hint: String = ""
## Short status, such as "reached, but not through R1" or "re-run the exploit
## since your last save". "" when there is none.
var detail: String = ""
