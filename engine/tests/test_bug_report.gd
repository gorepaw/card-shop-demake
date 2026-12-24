extends RefCounted
## Bug reports: one folder per report with the message, context, save and screenshot.


func run(t) -> void:
	var root := "user://test_bug_reports"
	var shot := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	var ctx := {"build": "dev", "shop": {"phase": "DAY"}, "save": {"day": 3}}
	var a := BugReport.write(root, "the register ate my cash", shot, ctx)
	var b := BugReport.write(root, "second one", null, {})
	t.check("writes a folder", a != "" and DirAccess.dir_exists_absolute(a))
	t.check("same second gets its own folder", b != "" and b != a)
	var rep = JSON.parse_string(FileAccess.get_file_as_string(a.path_join("report.json")))
	t.check("message and context", rep is Dictionary and rep["message"] == "the register ate my cash"
		and rep["shop"]["phase"] == "DAY" and not rep.has("save"))
	var save = JSON.parse_string(FileAccess.get_file_as_string(a.path_join("save.json")))
	t.check("save written apart", save is Dictionary and int(save["day"]) == 3)
	t.check("screenshot", FileAccess.file_exists(a.path_join("screenshot.png")))
	t.check("no save or shot when absent", not FileAccess.file_exists(b.path_join("save.json"))
		and not FileAccess.file_exists(b.path_join("screenshot.png")))
	DirAccess.make_dir_recursive_absolute(root.path_join("_done"))
	t.check("count skips the archive", BugReport.count(root) == 2)
	t.check("build info has a version", BuildInfo.version() != "")
	for dir in [a, b]:
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(f))
		DirAccess.remove_absolute(dir)
	DirAccess.remove_absolute(root.path_join("_done"))
	DirAccess.remove_absolute(root)
