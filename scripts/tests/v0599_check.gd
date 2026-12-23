extends SceneTree

# SHA-256 of the compact library at 51289d2, excluding the eight rebaked entries.
const KEEP_HASH := "349b5f5ac53d90277dfcd66a92afd8f54f0bd801e497055fa219827204082994"
const UPDATED := ["crouchIdle", "crouchWalk", "proneIdle", "proneWalk", "crawl",
	"swimTread", "swimBreast", "swimFreestyle"]


static func unchanged(raw: String, clips: Dictionary) -> bool:
	var start := raw.find('"clips":{') + 9
	var kept := PackedStringArray()
	var keys := clips.keys()
	for i in keys.size():
		var end := raw.find(',"' + keys[i+1] + '":', start) if i+1 < keys.size() else raw.length()-3
		if end < start:
			return false
		if keys[i] not in UPDATED:
			kept.append(raw.substr(start, end-start))
		start = end+1
	return (raw.get_slice('"clips":{', 0) + '"clips":{' + ",".join(kept) + "}}").sha256_text() == KEEP_HASH


func _initialize():
	var raw := FileAccess.get_file_as_string(SoftLoco.CLIPS_PATH)
	var clips: Dictionary = JSON.parse_string(raw).clips
	var fails := int(not unchanged(raw, clips))
	for key in UPDATED:
		var clip: Dictionary = clips[key]
		fails += int(clip.n != 40 or clip.fmt != "quat" or clip.bones.size() != 19 or clip.bones.has("C_Head_a"))
	print("v0599_check: fails=", fails)
	quit(int(fails > 0))
