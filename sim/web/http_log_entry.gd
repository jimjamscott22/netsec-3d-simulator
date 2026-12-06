class_name HttpLogEntry
extends RefCounted
## One line of the sim's HTTP log (SPEC §7.6). `exploit_test` objectives read
## these, so the log is ordinary sim state and objectives stay pure predicates.

var src_id: String
## The device that answered, or the one that owns the target address when the
## request failed; "" when none does.
var dst_device: String
## The vuln whose exploit payload the request carried, else "".
var vuln_id: String
## That vuln's `patch_rev` when the request was made; -1 without a vuln.
var patch_rev: int
var outcome: HttpResult.Outcome


func _init(p_src: String, p_dst: String, p_vuln: String, p_rev: int, p_outcome: HttpResult.Outcome) -> void:
	src_id = p_src
	dst_device = p_dst
	vuln_id = p_vuln
	patch_rev = p_rev
	outcome = p_outcome


func copy() -> HttpLogEntry:
	return HttpLogEntry.new(src_id, dst_device, vuln_id, patch_rev, outcome)
