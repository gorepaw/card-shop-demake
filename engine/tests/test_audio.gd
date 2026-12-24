extends RefCounted
## Audio: built-in sounds resolve, override files win and loop, volumes clamp.


func run(t) -> void:
	var a: Node = load("res://scripts/audio.gd").new()   # not in the tree: never saves settings
	var dir := "user://test_audio"
	DirAccess.make_dir_recursive_absolute(dir)
	a.dirs = PackedStringArray([dir])
	for n in ["music_shop", "music_duel", "jingle_win", "jingle_lose", "jingle_day_end", "sfx_cursor",
			"sfx_confirm", "sfx_cancel", "sfx_cash", "sfx_door", "sfx_pack_open", "sfx_card_flip",
			"sfx_summon", "sfx_activate", "sfx_attack", "sfx_damage", "sfx_recover"]:
		t.check("built-in " + n, a.stream(n) != null)
	var shop: AudioStreamWAV = a.stream("music_shop")
	t.check("music loops from its smpl chunk", shop.loop_mode == AudioStreamWAV.LOOP_FORWARD and shop.loop_end > 0)
	t.check("unknown sound is null", a.stream("sfx_no_such") == null)

	# A 0.1 s override without loop points: it wins, and music loops it whole.
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_8_BITS
	w.mix_rate = 8000
	var silence := PackedByteArray()
	silence.resize(800)
	w.data = silence
	w.save_to_wav(dir.path_join("music_shop.wav"))
	a.reload()
	var o: AudioStreamWAV = a.stream("music_shop")
	t.check("override wins", o != null and o.mix_rate == 8000)
	a._loop(o)
	t.check("unlooped override loops whole", o.loop_mode == AudioStreamWAV.LOOP_FORWARD and o.loop_end == 800)

	a.music_volume = 99
	a.sfx_volume = -3
	t.check("volumes clamp", a.music_volume == a.STEPS and a.sfx_volume == 0)
	t.check("silent volume is -80 dB", a._db(0) == -80.0 and is_equal_approx(a._db(a.STEPS), 0.0))
	DirAccess.remove_absolute(dir.path_join("music_shop.wav"))
	DirAccess.remove_absolute(dir)
	a.free()
