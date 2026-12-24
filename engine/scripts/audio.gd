extends Node
## Music and sound effects. Every sound has a name ("music_shop", "sfx_cash");
## a file of that name in an audio override folder wins over the original
## chiptune set in res://assets/audio/ (tools/art/gen_audio.py):
##   <packs>/local/audio/  (the importer's output, or files you drop there)
##   user://packs/audio/   (the same, for builds without a packs folder)
## Override files can be .ogg or .wav. Volumes live in user://settings.cfg
## (user://dev_settings.cfg in dev runs, like the dev save).

const BUILTIN := "res://assets/audio"
const SETTINGS := "user://settings.cfg"
const DEV_SETTINGS := "user://dev_settings.cfg"
const VOICES := 6           # simultaneous effects
const STEPS := 10           # volume steps shown in the menu

var music_volume := 8:      # 0..STEPS
	set(v):
		music_volume = clampi(v, 0, STEPS)
		if _music:
			_music.volume_db = _db(music_volume)
		_save()
var sfx_volume := 8:
	set(v):
		sfx_volume = clampi(v, 0, STEPS)
		_save()
var muted := false          # dev runs (--mute, --auto-days) and tests
var dirs := PackedStringArray()  # replaces the override folders (tests)

var _music: AudioStreamPlayer
var _jingle: AudioStreamPlayer
var _voices: Array[AudioStreamPlayer] = []
var _next_voice := 0
var _cache := {}            # name -> AudioStream or null
var _current := ""          # music name playing (or due after a jingle)
var _played_frame := {}     # sfx name -> frame last started, so bursts don't stack
var _loading := true


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_music = AudioStreamPlayer.new()
	add_child(_music)
	_jingle = AudioStreamPlayer.new()
	add_child(_jingle)
	_jingle.finished.connect(_on_jingle_done)
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_voices.append(p)


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(settings_path()) == OK:
		music_volume = int(cfg.get_value("audio", "music", music_volume))
		sfx_volume = int(cfg.get_value("audio", "sfx", sfx_volume))
	_loading = false
	_music.volume_db = _db(music_volume)


## The options file; dev runs (flags after --) keep their own.
static func settings_path() -> String:
	return DEV_SETTINGS if not OS.get_cmdline_user_args().is_empty() else SETTINGS


## Plays a sound effect once.
func play(sound: String) -> void:
	if muted or sfx_volume == 0 or not is_inside_tree():
		return
	var frame := Engine.get_process_frames()
	if _played_frame.get(sound, -1) == frame:
		return
	var s := stream(sound)
	if s == null:
		return
	_played_frame[sound] = frame
	var p := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % VOICES
	p.stream = s
	p.volume_db = _db(sfx_volume)
	p.play()


## Starts looping music; the same track keeps playing. "" stops it.
func music(track: String) -> void:
	if track == _current and (_music.playing or _jingle.playing):
		return
	_current = track
	if _jingle.playing:
		return  # starts when the jingle ends
	_start_music()


## Plays a one-shot tune over silence, then `after` (or what was playing).
func jingle(tune: String, after := "") -> void:
	if after != "":
		_current = after
	if muted or not is_inside_tree():
		return
	var s := stream(tune)
	if s == null:
		return
	_music.stop()
	_jingle.stream = s
	_jingle.volume_db = _db(music_volume)
	_jingle.play()


func stop_music() -> void:
	_current = ""
	_music.stop()
	_jingle.stop()


func current_music() -> String:
	return _current


## The stream for a name: override folders first, then the built-in set.
func stream(sound: String) -> AudioStream:
	if _cache.has(sound):
		return _cache[sound]
	var s: AudioStream = null
	for dir in override_dirs():
		for ext in ["ogg", "wav"]:
			var path: String = dir.path_join("%s.%s" % [sound, ext])
			if FileAccess.file_exists(path):
				s = AudioStreamOggVorbis.load_from_file(path) if ext == "ogg" else AudioStreamWAV.load_from_file(path)
				if s != null:
					break
		if s != null:
			break
	if s == null and ResourceLoader.exists("%s/%s.wav" % [BUILTIN, sound]):
		s = load("%s/%s.wav" % [BUILTIN, sound])
	_cache[sound] = s
	return s


func override_dirs() -> PackedStringArray:
	if not dirs.is_empty():
		return dirs
	return PackedStringArray([Packs.packs_dir().path_join("local").path_join("audio"),
		Packs.USER_PACKS.path_join("audio")])


## Forgets loaded streams, so new override files are picked up.
func reload() -> void:
	_cache.clear()


func _start_music() -> void:
	if muted or _current == "" or not is_inside_tree():
		_music.stop()
		return
	var s := stream(_current)
	if s == null:
		_music.stop()
		return
	_loop(s)
	_music.stream = s
	_music.volume_db = _db(music_volume)
	_music.play()


func _on_jingle_done() -> void:
	_start_music()


## Override files may come without loop points: loop them whole.
static func _loop(s: AudioStream) -> void:
	if s is AudioStreamOggVorbis:
		s.loop = true
	elif s is AudioStreamWAV and s.loop_mode == AudioStreamWAV.LOOP_DISABLED:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = roundi(s.get_length() * s.mix_rate)


static func _db(steps: int) -> float:
	return -80.0 if steps <= 0 else linear_to_db(pow(float(steps) / STEPS, 2.0))


func _save() -> void:
	if _loading:
		return
	var cfg := ConfigFile.new()
	cfg.load(settings_path())
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.save(settings_path())
