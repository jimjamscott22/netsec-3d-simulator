class_name LineDiff
extends RefCounted
## A line-by-line diff of two short texts, for the M3 debrief's before/after view
## of a patch region. Lines are compared exactly (indentation included), and the
## longest common subsequence decides which lines are unchanged. Patch regions are
## a handful of lines, so the quadratic table is fine.
##
## Each output line starts with a two-character marker: `"  "` unchanged, `"- "`
## only in `before`, `"+ "` only in `after`. Within a changed stretch, removals
## come before additions, as in a unified diff.

const SAME: String = "  "
const REMOVED: String = "- "
const ADDED: String = "+ "


static func lines(before: String, after: String) -> Array[String]:
	var a: PackedStringArray = _split(before)
	var b: PackedStringArray = _split(after)
	# lcs[i][j] = length of the longest common subsequence of a[i:] and b[j:].
	var lcs: Array[PackedInt32Array] = []
	for i in a.size() + 1:
		var row := PackedInt32Array()
		row.resize(b.size() + 1)
		lcs.append(row)
	for i in range(a.size() - 1, -1, -1):
		for j in range(b.size() - 1, -1, -1):
			if a[i] == b[j]:
				lcs[i][j] = lcs[i + 1][j + 1] + 1
			else:
				lcs[i][j] = maxi(lcs[i + 1][j], lcs[i][j + 1])
	var out: Array[String] = []
	var i: int = 0
	var j: int = 0
	while i < a.size() or j < b.size():
		if i < a.size() and j < b.size() and a[i] == b[j]:
			out.append(SAME + a[i])
			i += 1
			j += 1
		elif j >= b.size() or (i < a.size() and lcs[i + 1][j] >= lcs[i][j + 1]):
			out.append(REMOVED + a[i])
			i += 1
		else:
			out.append(ADDED + b[j])
			j += 1
	return out


## True when the texts differ (by line, ignoring one trailing newline).
static func changed(before: String, after: String) -> bool:
	return _split(before) != _split(after)


## Lines of `text`; a trailing newline only ends the last line, and "" is no lines.
static func _split(text: String) -> PackedStringArray:
	if text.is_empty():
		return PackedStringArray()
	return text.trim_suffix("\n").split("\n")
