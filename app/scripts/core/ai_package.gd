class_name AiPackage
extends RefCounted
## Textos e arquivos do ZIP para a IA de vídeo: LEIA-ME.md, o prompt de cada tomada e a compressão.

const FORMAT := "cenaria-pacote"
const VERSION := 1


static func _t(key: String) -> String:
	return TranslationServer.translate(key)


static func shot_dir(index: int) -> String:
	return "tomadas/%02d" % index


static func readme(pack: Dictionary) -> String:
	var L := PackedStringArray()
	L.append("# " + _t("PKG_TITLE") % pack.project)
	L.append("")
	L.append(_t("PKG_INTRO") % [pack.shots.size(), pack.profile.fps, pack.size[0], pack.size[1]])
	L.append("")
	for i in 7:
		L.append("%d. %s" % [i + 1, _t("PKG_RULE_%d" % (i + 1))])
	L.append("")
	L.append("## " + _t("PKG_FILES"))
	L.append("")
	for i in 6:
		L.append("- " + _t("PKG_FILE_%d" % (i + 1)))
	L.append("")
	L.append("## " + _t("PKG_SHOTS"))
	L.append("")
	for s in pack.shots:
		L.append("- `%s`: %s, %s" % [s.dir, _t("PKG_FRAMES") % [s.use_frames, s.frames], _t("PKG_JOIN_" + s.join)])
	return "\n".join(L) + "\n"


## doc: roteiro só desta tomada (Direction.build). shot: a entrada dela no pacote.json.
## refs: título do elemento → arquivos de referência no pacote.
static func prompt(doc: Dictionary, shot: Dictionary, refs: Dictionary) -> String:
	var L := PackedStringArray()
	L.append("# " + _t("PKG_SHOT") % shot.index)
	L.append("")
	L.append(_t("PKG_JOIN_" + shot.join))
	if doc.project.style != "":
		L.append("")
		L.append("## " + _t("DIR_STYLE_TITLE"))
		L.append("")
		L.append(doc.project.style)
	L.append("")
	L.append("## " + _t("DIR_WHAT"))
	L.append("")
	for sc in doc.scenes:
		if sc.note != "":
			L.append(sc.note)
		for mv in sc.camera.get("moves", []):
			L.append("- %s, %s %s %s: %s" % [_t("DIR_CAMERA"), Direction.timecode(mv.from), _t("DIR_TO"), Direction.timecode(mv.to), Direction.camera_move_text(mv)])
		for e in sc.elements:
			for mv in e.moves:
				L.append("- %s, %s %s %s: %s" % [e.title, Direction.timecode(mv.from), _t("DIR_TO"), Direction.timecode(mv.to), Direction.element_move_text(mv)])
			for x in e.enters:
				L.append("- %s %s %s." % [Direction.timecode(x.t), e.title, _t("DIR_ENTERS") % _t("DIR_VIA_" + x.side)])
			for x in e.exits:
				L.append("- %s %s %s. %s" % [Direction.timecode(x.t), e.title, _t("DIR_EXITS") % _t("DIR_VIA_" + x.side), _t("DIR_GONE")])
		for ev in sc.events:
			L.append("- %s **%s:** %s" % [Direction.timecode(ev.t), ev.who, ev.note])
	L.append("")
	L.append("## " + _t("PKG_CAST"))
	L.append("")
	var seen := {}
	for sc in doc.scenes:
		for e in sc.elements:
			if not e.never_in_frame:
				seen[e.title] = true
	var never: Array = doc.project.never.duplicate()
	for c in doc.cast:
		if not seen.has(c.title):
			continue
		var line := "- **%s:** %s" % [c.title, c.desc if c.desc != "" else _t("DIR_NO_DESC")]
		if refs.has(c.title):
			line += " " + _t("PKG_REF") % ", ".join(PackedStringArray(refs[c.title]))
		L.append(line)
		for n in c.never:
			if not never.has(n):
				never.append(n)
	if not never.is_empty():
		L.append("")
		L.append("## " + _t("DIR_NEGATIVE_TITLE"))
		L.append("")
		L.append("; ".join(PackedStringArray(never)))
	return "\n".join(L) + "\n"


## Compacta a pasta inteira (com subpastas). Devolve "" ou o erro.
static func zip_dir(dir: String, path: String) -> String:
	var zip := ZIPPacker.new()
	if zip.open(path) != OK:
		return "zip"
	var err := _zip_add(zip, dir, "")
	zip.close()
	return err


static func _zip_add(zip: ZIPPacker, root: String, rel: String) -> String:
	var here := root.path_join(rel) if rel != "" else root
	for f in DirAccess.get_files_at(here):
		var name := rel.path_join(f) if rel != "" else f
		if zip.start_file(name) != OK or zip.write_file(FileAccess.get_file_as_bytes(here.path_join(f))) != OK:
			return "zip: " + name
		zip.close_file()
	for d in DirAccess.get_directories_at(here):
		var err := _zip_add(zip, root, rel.path_join(d) if rel != "" else d)
		if err != "":
			return err
	return ""


static func remove_dir(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		remove_dir(dir.path_join(d))
	DirAccess.remove_absolute(dir)
