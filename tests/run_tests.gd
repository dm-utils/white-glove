extends Node
## Headless test runner, run as a scene so autoloads (Platform, Boot) exist like in the real game.
## Exit code 1 on any failure, so CI fails.
##   godot --headless --path . res://tests/run_tests.tscn

const LOCAL_SEED_2026_11_10 := 1575149571 # FNV-1a over "white-glove-daily-2026-11-10", computed independently in Python
const LocalBackend := preload("res://platform/local_backend.gd")
const BootScript := preload("res://boot/boot.gd")
const ContentScript := preload("res://sim/content.gd")
const ANDROID_PACKAGE := "nl.steefbeest.whiteglove"

var _passed := 0
var _failed := 0


func _ready() -> void:
	test_every_script_compiles()
	test_android_preset()
	test_every_text_key_exists()
	test_profile_roundtrip()
	test_debug_args()
	test_profile_merge()
	await test_remote_backend()
	test_fx_and_rng()
	test_every_asset_has_credits()
	test_setting_declarations()
	test_every_language_complete()
	test_sfx()
	test_sdk_has_what_the_game_calls()
	await test_my_data()
	test_touch_and_safe_area()
	test_orientation_both_landscapes()
	test_perf_meter()
	test_characters_and_result()
	test_room_codes()
	test_clean_sim()
	await test_clean_view()
	await test_street()
	await test_art()
	print("tests: %d passed, %d failed" % [_passed, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


func check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + what)


## A parse error anywhere must fail CI, not only show up in the editor.
func test_every_script_compiles() -> void:
	for path in files_under("res://", [".gd"]):
		if path == "res://tests/run_tests.gd":
			continue
		var s: Script = load(path)
		check(s != null and s.can_instantiate(), "script compiles: " + path)


## No player-facing string inline: every tr("KEY") in code and every *_key in data must exist in strings.csv
## with a non-empty English text.
func test_every_text_key_exists() -> void:
	var table := read_strings("res://i18n/strings.csv")
	check(table.size() > 0, "strings.csv is readable")
	var used := {}
	var rx := RegEx.create_from_string("tr\\(\"([A-Z0-9_]+)\"\\)")
	for path in files_under("res://", [".gd", ".tscn"]):
		if path.begins_with("res://tests/"):
			continue
		for m in rx.search_all(FileAccess.get_file_as_string(path)):
			used[m.get_string(1)] = path
	var key_rx := RegEx.create_from_string("\"[a-z_]*key\"\\s*:\\s*\"([A-Z0-9_]+)\"")
	for path in files_under("res://data/", [".json"]):
		for m in key_rx.search_all(FileAccess.get_file_as_string(path)):
			used[m.get_string(1)] = path
	check(used.size() > 0, "found text keys in code")
	for key in used:
		check(table.has(key) and str(table[key]).strip_edges() != "", "text key %s (used in %s) exists in strings.csv" % [key, used[key]])


func test_profile_roundtrip() -> void:
	var b = LocalBackend.new()
	b.profile_path = "user://test_profile.json"
	if FileAccess.file_exists(b.profile_path):
		DirAccess.remove_absolute(b.profile_path)
	var p: Dictionary = b.load_profile()
	check(int(p["version"]) == 0, "fresh profile has version 0")
	p["pearls_total"] = 12
	b.save_profile(p)
	var q: Dictionary = b.load_profile()
	check(int(q["pearls_total"]) == 12, "pearls survive save/load")
	check(int(q["version"]) == 1, "save bumps version")
	check(str(q["updated_at"]).ends_with("Z"), "updated_at is UTC")
	DirAccess.remove_absolute(b.profile_path)


func test_debug_args() -> void:
	var a: Dictionary = BootScript.parse(PackedStringArray(["--scene=match", "--seed=42", "ignored"]))
	check(a.get("scene") == "match" and a.get("seed") == "42", "desktop debug args parse")
	var q: Dictionary = BootScript.parse_query("?scene=match&seed=7")
	check(q.get("scene") == "match" and q.get("seed") == "7", "web query parses")


func test_profile_merge() -> void:
	var a := {"pearls_total": 120, "unlocked_animals": ["crab", "octopus"], "selected_animal": "octopus",
		"stats": {"matches": 10, "wins": 2}, "achievements": {"first_win": 1}, "updated_at": "2026-11-10T10:00:00Z",
		"settings": {"music": 0.5}, "version": 4}
	var b := {"pearls_total": 90, "unlocked_animals": ["gull", "crab"], "selected_animal": "gull",
		"stats": {"matches": 12, "wins": 1, "knockouts": 7}, "achievements": {"first_win": 2, "survivor": 1},
		"updated_at": "2026-11-10T11:00:00Z", "settings": {"music": 0.9}, "version": 2}
	var m: Dictionary = ProfileMerge.merge(a, b)
	check(int(m.pearls_total) == 120, "merge: counters take the max")
	check(m.unlocked_animals == ["crab", "gull", "octopus"], "merge: unlocks are the sorted union")
	check(m.stats == {"knockouts": 7, "matches": 12, "wins": 2}, "merge: stats max per key")
	check(m.achievements == {"first_win": 2, "survivor": 1}, "merge: achievements max tier")
	check(m.selected_animal == "gull" and float(m.settings.music) == 0.9, "merge: choices from the newer profile")
	check(int(m.version) == 4, "merge: write counter max")
	var m2: Dictionary = ProfileMerge.merge(b, a)
	check(m2.unlocked_animals == m.unlocked_animals and m2.stats == m.stats and int(m2.pearls_total) == 120,
		"merge: order of arguments does not change counters and unlocks")
	check(ProfileMerge.merge(a, {}) == a, "merge: empty server keeps local")


func test_remote_backend() -> void:
	var server := {"profile": {"pearls_total": 50, "unlocked_animals": ["crab", "puffer"], "updated_at": "2026-01-01T00:00:00Z"}, "version": 3}
	var puts := []
	var handler := func(method, path, _h, body):
		if path == "/auth/start":
			return [200, {"ok": true, "challenge": "c1"}]
		if path == "/auth/verify":
			return [200, {"ok": true, "token": "cs1_" + "a".repeat(43), "userId": "u1"}]
		if path.ends_with("/profile") and method == HTTPClient.METHOD_GET:
			return [200, {"ok": true, "profile": server.profile, "version": server.version}]
		if path.ends_with("/profile") and method == HTTPClient.METHOD_PUT:
			puts.append(body)
			server.version += 1
			server.profile = body.profile
			return [200, {"ok": true, "version": server.version}]
		return [404, {"error": "not_found"}]
	var node = preload("res://addons/st33f/st33f.gd").new()
	node.configure("white-glove", St33fScriptedTransport.new(handler), St33fTokenStore.new(), "http://test.local", Callable(), "user://st33f/test_queue.json")
	add_child(node)
	var b = preload("res://platform/remote_backend.gd").new(node)
	b.profile_path = "user://test_remote_profile.json"
	if FileAccess.file_exists(b.profile_path):
		DirAccess.remove_absolute(b.profile_path)
	var local: Dictionary = b.load_profile()
	local["pearls_total"] = 80
	b.save_profile(local)
	check(not node.profile_sync.dirty, "signed out: saves stay local")

	await node.sign_in_start("p@example.com")
	await node.sign_in_verify("123456")
	await get_tree().process_frame
	var merged: Dictionary = b.load_profile()
	check(int(merged.pearls_total) == 80 and (merged.unlocked_animals as Array).has("puffer") and (merged.unlocked_animals as Array).has("gull"),
		"after sign-in the cloud copy is merged into the local profile")
	check(node.profile_sync.dirty and node.profile_sync.version == 3, "merged profile is queued for upload on top of server version 3")
	var r: Dictionary = await node.profile_sync.push_now()
	check(r.ok and puts.size() == 1 and int(server.profile.pearls_total) == 80, "upload sends the merged profile")
	DirAccess.remove_absolute(b.profile_path)
	node.queue_free()


func test_fx_and_rng() -> void:
	check(Fx.sin_a(0) == 0 and Fx.sin_a(1024) == 1024 and Fx.cos_a(0) == 1024 and Fx.sin_a(3072) == -1024, "sin table cardinal points")
	var worst := 0
	for a in range(0, 4096, 37):
		worst = maxi(worst, absi(Fx.angle_diff(Fx.atan2_a(Fx.sin_a(a) * 100, Fx.cos_a(a) * 100), a)))
	check(worst <= 2, "atan2 inverts sin/cos within 2 units (worst %d)" % worst)
	check(Fx.isqrt(0) == 0 and Fx.isqrt(15) == 3 and Fx.isqrt(16) == 4 and Fx.isqrt(1_000_000) == 1000, "integer sqrt")
	var r := SimRng.new(1)
	# pinned values: the C++ port must produce exactly these
	check(r.next_u32() == 270369 and r.next_u32() == 67634689, "xorshift32 reference values")


## Every sound the game asks for is defined in data/sfx.json; in CI (after sfx.py --ffmpeg) every sound exists.
func test_sfx() -> void:
	var spec: Dictionary = Content.load_json("res://data/sfx.json")
	var sounds: Dictionary = spec.sounds
	var wanted := ["tap", "win", "whistle"]
	var missing := wanted.filter(func(n): return not sounds.has(n))
	check(missing.is_empty(), "every sound the game plays is in sfx.json (missing: %s)" % ", ".join(missing))
	check(float(spec.peak_dbfs) <= -3.0, "effects are normalised to a peak <= -3 dBFS")
	check(AudioServer.get_bus_index("Sfx") != -1 and AudioServer.get_bus_effect_count(0) > 0, "Sfx bus and a limiter on the master")
	check(Sfx.attenuation_db(0.0, 1920.0) == 0.0 and Sfx.attenuation_db(1920.0, 1920.0) < -10.0 and Sfx.attenuation_db(4000.0, 1920.0) <= -60.0, "sounds fade with distance")
	if OS.has_environment("CI"):
		var absent := sounds.keys().filter(func(n): return not Sfx.has_sound(n))
		check(absent.is_empty(), "every sound was built and imported (missing: %s)" % ", ".join(absent))


## Every St33f client call the game makes exists in the copied SDK (a stale copy only fails at runtime otherwise).
func test_sdk_has_what_the_game_calls() -> void:
	var rx := RegEx.create_from_string("St33f[.]client[.]([a-z_]+)[(]")
	var missing := []
	for path in files_under("res://", [".gd"]):
		if str(path).begins_with("res://addons/") or str(path).begins_with("res://tests/"):
			continue
		for m in rx.search_all(FileAccess.get_file_as_string(path)):
			if not St33f.client.has_method(m.get_string(1)):
				missing.append("%s in %s" % [m.get_string(1), path])
	check(missing.is_empty(), "SDK has every client call the game makes (missing: %s)" % ", ".join(missing))


## "Download my data": signed out it holds what is on this device; the file is written where the player finds it.
func test_my_data() -> void:
	var data: Dictionary = await MyData.gather()
	check(data.device is Dictionary and data.platform == null and data.game == "white-glove", "signed out: the device profile, no platform part")
	var text := JSON.stringify(data, "  ")
	check(not text.contains("cs1_"), "no session token in the export")
	var path := MyData.save(text)
	check(path != "" and FileAccess.file_exists(path) and FileAccess.get_file_as_string(path) == text, "export file written (%s)" % path)
	if path != "":
		DirAccess.remove_absolute(path)
	for i in range(1, 8):
		check(tr("PRIVACY_P%d" % i) != "PRIVACY_P%d" % i, "privacy paragraph %d has a text" % i)


## Phone: two thumbs at once (move + attack), dead zone, the special button keeps its touches; safe-area insets.
func test_touch_and_safe_area() -> void:
	var t := TouchControls.new()
	t.size = Vector2(1920, 1080)
	var ev := func(index: int, pos: Vector2, pressed: bool) -> InputEventScreenTouch:
		var e := InputEventScreenTouch.new()
		e.index = index
		e.position = pos
		e.pressed = pressed
		return e
	var drag := func(index: int, pos: Vector2) -> InputEventScreenDrag:
		var e := InputEventScreenDrag.new()
		e.index = index
		e.position = pos
		return e
	t.handle(ev.call(0, Vector2(300, 700), true))
	t.handle(drag.call(0, Vector2(310, 700)))
	check(t.move == Vector2.ZERO, "a resting thumb does not walk (dead zone)")
	t.handle(drag.call(0, Vector2(600, 700)))
	check(is_equal_approx(t.move.x, 1.0) and is_zero_approx(t.move.y), "joystick: full speed to the right, capped")
	t.handle(ev.call(1, t.attack_center() + Vector2(20, 10), true))
	check(t.attacking and t.move.x > 0.9, "second thumb attacks while the first keeps moving")
	t.handle(ev.call(0, Vector2(600, 700), false))
	check(t.move == Vector2.ZERO and t.attacking, "lifting the move thumb stops walking, attack holds")
	t.handle(ev.call(1, Vector2.ZERO, false))
	check(not t.attacking, "lifting the attack thumb stops attacking")
	var special := Button.new()
	special.size = Vector2(220, 110)
	special.position = Vector2(100, 100)
	t.add_child(special)
	t.blocked.append(special)
	t.handle(ev.call(2, Vector2(150, 150), true))
	t.handle(drag.call(2, Vector2(450, 150)))
	check(t.move == Vector2.ZERO, "a touch on the special button is left to the button")
	t.handle(ev.call(3, Vector2(1500, 300), true))
	t.handle(drag.call(3, Vector2(1800, 300)))
	check(t.move == Vector2.ZERO, "the right half does not start a joystick")
	t.free()


	var i := SafeArea.from_rects(Rect2(88, 0, 2400 - 88 - 88, 1080 - 63), Vector2(2400, 1080), Vector2(1920, 1080))
	check(is_equal_approx(i.left, 70.4) and is_equal_approx(i.right, 70.4) and is_zero_approx(i.top) and is_equal_approx(i.bottom, 63.0), "notch + home bar as insets in viewport units (%s)" % str(i))
	check(SafeArea.from_rects(Rect2(0, 0, 1920, 1080), Vector2(1920, 1080), Vector2(1920, 1080)).left == 0.0, "desktop: no insets")
	check(SafeArea.parse("40,20,40,30").bottom == 30.0, "debug safe=l,t,r,b")


## Frame times: average and p95 over a rolling window (the slow frames are what you feel).
func test_perf_meter() -> void:
	var p := PerfMeter.new()
	for i in 300:
		p.add(1.0 / 60.0 if i % 10 != 0 else 0.05) # every 10th frame is a 50 ms hitch (10 % > the 5 % above p95)
	var s := p.stats()
	check(absf(s.p95_ms - 50.0) < 0.01, "p95 sees the hitches (%.1f ms)" % s.p95_ms)
	check(s.avg_ms > 19.0 and s.avg_ms < 20.5 and s.fps > 45.0, "average and fps (%.1f ms, %.0f fps)" % [s.avg_ms, s.fps])
	p.free()


## A new key goes into every language in the same change, with the same placeholders ({count} etc.).
func test_every_language_complete() -> void:
	var f := FileAccess.open("res://i18n/strings.csv", FileAccess.READ)
	var header := f.get_csv_line()
	var langs := []
	for i in range(1, header.size()):
		if not header[i].begins_with("_"):
			langs.append(i)
	check(langs.size() >= 2, "strings.csv has at least two languages (%s)" % ", ".join(header))
	var rx := RegEx.create_from_string("\\{[a-z_]+\\}")
	var problems := []
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() < 2 or row[0] == "":
			continue
		var en_ph := _placeholders(rx, row[1])
		for i in langs:
			var text: String = row[i] if i < row.size() else ""
			if text.strip_edges() == "":
				problems.append("%s has no %s text" % [row[0], header[i]])
			elif _placeholders(rx, text) != en_ph:
				problems.append("%s: placeholders differ in %s" % [row[0], header[i]])
	check(problems.is_empty(), "every key translated with matching placeholders: " + "; ".join(problems))
	TranslationServer.set_locale("nl")
	check(tr("MENU_PLAY") == "SPELEN", "the Dutch translation is loaded")
	TranslationServer.set_locale("en")
	check(tr("MENU_PLAY") == "PLAY", "English is back")


func _placeholders(rx: RegEx, text: String) -> Array:
	var out := []
	for m in rx.search_all(text):
		out.append(m.get_string())
	out.sort()
	return out


## The same checks the server applies when CI pushes the declarations, so a bad one fails here first.
func test_setting_declarations() -> void:
	var d: Dictionary = Content.load_json("res://data/settings_defs.json")
	var key_rx := RegEx.create_from_string("^[a-z][a-z0-9_]{0,47}$")
	for def in d.defs:
		var ok_type := false
		match str(def.type):
			"bool": ok_type = typeof(def.default) == TYPE_BOOL
			"int": ok_type = typeof(def.default) == TYPE_FLOAT and float(def.default) == floor(float(def.default))
			"float": ok_type = typeof(def.default) == TYPE_FLOAT
			"string": ok_type = typeof(def.default) == TYPE_STRING
		check(key_rx.search(str(def.key)) != null and ok_type and str(def.get("description", "")) != "",
			"setting %s: valid key, default matches type, has a description" % def.key)
	check(Platform.get_config("show_daily", false) == true and Platform.get_config("event_banner", "x") == "",
		"get_config falls back to the declared defaults")


## Asset policy: no file under assets/ without a credits row (source, author, licence, date).
func test_every_asset_has_credits() -> void:
	var credits := FileAccess.get_file_as_string("res://assets/credits.csv")
	# a row may name a file, or a folder ending in "/" for generated sets (e.g. cutout parts)
	var folders: Array = []
	for line in credits.split("\n"):
		var first := line.split(",")[0]
		if first.ends_with("/"):
			folders.append(first)
	for path in files_under("res://assets/", [".svg", ".png", ".jpg", ".webp", ".ttf", ".otf", ".ogg", ".wav", ".glb", ".gltf"]):
		var rel: String = str(path).trim_prefix("res://")
		var covered := credits.contains("\n" + rel + ",") or folders.any(func(f): return rel.begins_with(f))
		check(covered, "credits row for " + rel)
	# cutout parts are imported at 2x so the big menu animal stays sharp
	for path in files_under("res://assets/animals/", [".svg.import"]) + files_under("res://assets/looks/", [".svg.import"]):
		check(FileAccess.get_file_as_string(path).contains("svg/scale=2.0"), "imported at 2x: " + str(path))


# --- helpers ---

func read_strings(path: String) -> Dictionary:
	var out := {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var header := f.get_csv_line()
	var en := header.find("en")
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() > en and row[0] != "":
			out[row[0]] = row[en]
	return out


## WCAG contrast ratio of two opaque colours
func contrast(a: Color, b: Color) -> float:
	var la := luminance(a)
	var lb := luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


func luminance(c: Color) -> float:
	var lin := func(v: float) -> float: return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * lin.call(c.r) + 0.7152 * lin.call(c.g) + 0.0722 * lin.call(c.b)


func files_under(dir: String, exts: Array) -> Array:
	var out := []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for sub in d.get_directories():
		if sub.begins_with("."):
			continue
		out.append_array(files_under(dir.path_join(sub), exts))
	for file in d.get_files():
		for e in exts:
			if file.ends_with(e):
				out.append(dir.path_join(file))
	return out


## Characters load and the result bookkeeping counts pearls, wins and mastery per character.
func test_characters_and_result() -> void:
	var list := Content.characters()
	check(list.size() >= 3 and list.all(func(c): return c.has("id") and c.has("name_key") and c.has("color")), "characters.json: at least 3 with id, name, colour")
	var view_script: GDScript = load("res://view/clean_view.gd")
	var teams: Array = Content.load_json("res://data/characters.json").get("team_colors", [])
	check(teams.size() == 2 and Color(str(teams[0])) == view_script.TEAM_COLORS[0] and Color(str(teams[1])) == view_script.TEAM_COLORS[1], "team shirt colours in characters.json match the team colours in the view")
	var no_shirt := []
	for c in list:
		for t in 2:
			if not ResourceLoader.exists(view_script.person_sprite(str(c.id), t)):
				no_shirt.append(view_script.person_sprite(str(c.id), t))
	check(no_shirt.is_empty(), "every hero has a shirt in each team colour (missing: %s)" % ", ".join(no_shirt))
	var backend = Platform.backend
	var saved_path: String = backend.profile_path
	backend.profile_path = "user://test_result_profile.json"
	if FileAccess.file_exists(backend.profile_path):
		DirAccess.remove_absolute(backend.profile_path)
	var o: Dictionary = preload("res://ui/result_screen.gd").apply_result({"place": 1, "points": 30, "character": "netter"})
	var p: Dictionary = Platform.load_profile()
	check(int(o.earned) == 60 and int(p.pearls_total) == 60 and int(p.stats.wins) == 1 and int(p.mastery.netter.matches) == 1, "a win: 60 pearls, a win, netter mastery counted")
	for i in 2:
		o = preload("res://ui/result_screen.gd").apply_result({"place": 1, "points": 30, "character": "netter"})
	p = Platform.load_profile()
	check(int(p.pearls_total) == 180 and (p.unlocked_characters as Array) == ["netter"] and o.unlocked.size() == 1, "150 pearls unlock the netter")
	var Menu := preload("res://ui/main_menu.gd")
	check(Menu.next_character(p) == "netter" and Menu.next_character({"selected_character": "runner"}) == "runner", "the character button only offers what you have")
	DirAccess.remove_absolute(backend.profile_path)
	backend.profile_path = saved_path


## Friends room codes: what the SDK makes and what a typed code becomes.
func test_room_codes() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var ok := true
	for i in 50:
		var c := St33fClient.pvp_room_code(rng)
		ok = ok and c.length() == 4 and not (c.contains("O") or c.contains("0") or c.contains("I") or c.contains("1") or c.contains("L"))
	check(ok, "room codes: 4 characters, no look-alikes")
	var OS_ := preload("res://ui/online_screen.gd")
	check(OS_.clean_code("k7pq") == "K7PQ" and OS_.clean_code(" k-7 p q x") == "K7PQ" and OS_.clean_code("o1il") == "", "typed codes: capitals, look-alikes dropped, at most 4")


## White Glove (phase 2): teams, catching, picking up, bins (right and wrong), carrying, helpers, wind, tricks, the
## end, determinism, rollback and a light balance check.
func test_clean_sim() -> void:
	var m := CleanMatch.create(12, "runner", 6, "normal")
	var s := m.sim
	check(s.ents.map(func(h): return h.team) == [0, 1, 0, 1, 0, 1], "teams alternate by seat")
	check(s.crooks.size() == int(s.rules.crooks.start) and s.litter.size() == int(s.rules.litter.start), "the match starts with crooks and some litter")
	var idle: Array = []
	for i in 6:
		idle.append({})
	var me: CleanSim.Hero = s.ents[0]
	var act := idle.duplicate(true)
	act[0] = {"a": 0}
	# pick up: litter in reach goes into your hands
	s.litter.clear()
	for c in s.crooks:
		c.x = 20000
		c.y = 2500
		c.freeze = 100000
	var l := CleanSim.Litter.new()
	l.kind = 1
	l.x = me.x + 500
	l.y = me.y
	s.litter.append(l)
	s.step(act)
	check(me.carry_1 == 1 and s.litter.is_empty(), "the action picks up litter in reach")
	# bins: the right bin gives 2 per piece, a wrong one 1
	me.carry_0 = 2
	me.cooldown = 0
	var st: Array = s.stations[0]
	me.x = st[0] + 1 * CleanSim.TILE # the plastic bin
	me.y = st[1]
	var before := s.score_0
	s.step(act)
	check(s.score_0 - before == 2 * 1 + 1 * 2 and s.carried(me) == 0, "at the plastic bin: plastic 2 points, paper 1 (wrong bin), hands empty")
	# carrying has a limit
	me.carry_2 = int(s.rules.carry_max)
	me.cooldown = 0
	me.x = 20000
	me.y = 12500
	var l2 := CleanSim.Litter.new()
	l2.kind = 0
	l2.x = me.x + 300
	l2.y = me.y
	s.litter.append(l2)
	s.step(act)
	check(s.litter.size() == 1 and me.carry_0 == 0, "full hands pick up nothing")
	me.carry_2 = 0
	# catching: a crook in reach is caught, helps the team, then leaves
	var c: CleanSim.Crook = s.crooks[0]
	c.freeze = 0
	c.x = me.x + 600
	c.y = me.y
	me.cooldown = 0
	before = s.score_0
	s.step(act)
	check(c.state == CleanSim.HELP and c.team == 0 and me.catches == 1 and s.score_0 - before >= int(s.rules.points.catch), "a crook in reach is caught (+5) and helps blue (it may pick up right away)")
	var l3 := CleanSim.Litter.new()
	l3.kind = 2
	l3.x = c.x + 300
	l3.y = c.y
	s.litter.append(l3)
	before = s.score_0
	for i in 5:
		s.step(idle)
	check(s.score_0 > before, "the helping crook picks up litter for blue")
	c.timer = 1
	s.step(idle)
	check(c.state == CleanSim.AWAY, "after its help time the crook leaves for a while")
	# wind: paper moves, plastic stays
	s.litter.clear()
	var paper := CleanSim.Litter.new()
	paper.kind = 0
	paper.x = 20000
	paper.y = 12500
	var plastic := CleanSim.Litter.new()
	plastic.kind = 1
	plastic.x = 20000
	plastic.y = 12500
	s.litter.append(paper)
	s.litter.append(plastic)
	var px := paper.x
	var py := paper.y
	while s.tick % int(s.rules.litter.wind_every_ticks) != 0:
		s.step(idle)
	check((paper.x != px or paper.y != py) and plastic.x == 20000 and plastic.y == 12500, "the wind blows paper along, plastic stays")
	# tricks: the netter catches at a distance in the aimed direction, the whistler freezes crooks around
	var m2 := CleanMatch.create(5, "netter", 6, "normal")
	var s2 := m2.sim
	var n: CleanSim.Hero = s2.ents[0]
	var k: CleanSim.Crook = s2.crooks[0]
	n.x = 20000
	n.y = 12500
	k.x = 22500
	k.y = 12500
	k.freeze = 1000
	var trick := idle.duplicate(true)
	trick[0] = {"s": 0}
	s2.step(trick)
	check(k.state == CleanSim.HELP and n.catches == 1, "netter: the net catches a crook 2.5 tiles away")
	var m3 := CleanMatch.create(5, "whistler", 6, "normal")
	var s3 := m3.sim
	var w: CleanSim.Hero = s3.ents[0]
	var k3: CleanSim.Crook = s3.crooks[0]
	w.x = 20000
	w.y = 12500
	k3.x = 23000
	k3.y = 12500
	s3.step(trick)
	check(k3.freeze > 0, "whistler: crooks nearby freeze")
	# the end: after 3 minutes, places by team score
	s.tick = int(s.rules.match_ticks) - 1
	s.score_0 = 10
	s.score_1 = 4
	s.step(idle)
	var r := m.human_result()
	check(m.finished() and r.outcome == "won" and r.place == 1 and r.score == [10, 4], "after 3 minutes the higher team score wins (%s)" % str(r))

	# determinism and snapshot/restore
	var a := CleanMatch.create(77, "", 6, "normal")
	var b := CleanMatch.create(77, "", 6, "normal")
	for i in 2000:
		a.step()
		b.step()
	check(a.sim.state_hash() == b.sim.state_hash(), "White Glove: same seed -> same state")
	var snap := a.sim.snapshot()
	for i in 1500:
		a.step()
	var cm := CleanMatch.create(77, "", 6, "normal")
	cm.sim.restore(snap)
	for i in 1500:
		cm.step()
	check(a.sim.state_hash() == cm.sim.state_hash() and a.sim.score_0 == cm.sim.score_0, "White Glove: snapshot + restore continues identically")

	# rollback: 4 screens with lag end identical to the reference
	var heroes := ["runner", "netter", "whistler", "dogwalker"]
	var clients: Array = []
	for i in 4:
		clients.append(Rollback.new(CleanMatch.create_online(4242, heroes, 6, "normal"), i))
	var net := RandomNumberGenerator.new()
	net.seed = 11
	var flight: Array = []
	var ticks := 900
	var stp := 0
	while clients.any(func(cl): return cl.tick < ticks) and stp < ticks * 4:
		stp += 1
		for msg in flight.filter(func(x): return x[0] <= stp):
			clients[msg[1]].remote_input(msg[2], msg[3], msg[4])
		flight = flight.filter(func(x): return x[0] > stp)
		for i in 4:
			var cl: Rollback = clients[i]
			if cl.tick >= ticks or not cl.can_advance():
				continue
			cl.local_input([(stp * 61 + i * 900) % 4096, 0 if stp % 7 == 0 else -1, 0 if stp % 400 == 0 else -1, -1])
			for out in cl.outbox:
				for j in 4:
					if j != i:
						flight.append([stp + net.randi_range(1, 7), j, i, out[0], out[1]])
			cl.outbox.clear()
			cl.advance()
	for msg in flight:
		clients[msg[1]].remote_input(msg[2], msg[3], msg[4])
	var hashes: Array = clients.map(func(cl): return cl.settle())
	var inputs: Dictionary = clients[0].confirmed_inputs(ticks)
	var ref := CleanMatch.create_online(4242, heroes, 6, "normal")
	for t in ticks:
		var cmds := {}
		for st2 in ref.humans:
			cmds[st2] = inputs[st2][t]
		ref.step_many(cmds)
	var rbs: int = clients.reduce(func(acc, cl): return acc + cl.rollbacks, 0)
	check(hashes.all(func(h): return h == ref.sim.state_hash()), "White Glove rollback: 4 screens with lag end identical to the reference (%d rollbacks)" % rbs)
	check(rbs > 0, "White Glove rollback: predictions really were corrected")

	var bal := CleanBalanceRunner.run(6, "normal", 3)
	print("clean: light balance, 6 matches: blue %.0f %%, litter left %.0f %%" % [bal.blue_pct, bal.left_pct])
	check(bal.left_pct < 40.0, "bots keep the street fairly clean (%.0f %% left)" % bal.left_pct)


## The match screen starts, plays 3 s against bots and shows what the sim has (phase 3).
func test_clean_view() -> void:
	Boot.args["seed"] = "4242"
	var v: Node = load("res://view/clean_view.tscn").instantiate()
	add_child(v)
	await get_tree().process_frame
	for i in 90:
		v._process(1.0 / 30.0)
	var s: CleanSim = v.m.sim
	check(s.tick >= 85, "the match screen steps the sim (tick %d)" % s.tick)
	var shown: int = v._litter.filter(func(sp: Sprite2D) -> bool: return sp.visible).size()
	check(shown == s.litter.size() and v._heroes.size() == s.ents.size() and v._crooks.size() == s.crooks.size(), "one sprite per hero, crook and piece of litter")
	check(v.actors.get_children().size() >= s.stations.size() * 3 + s.ents.size(), "bins and heroes are on screen")
	var h: CleanSim.Hero = s.ents[0]
	var aim: int = v.trick_aim(s, h)
	check(aim >= 0 and aim < Fx.ANGLES, "the trick always gets an aim")
	v.queue_free()
	Boot.args.erase("seed")
	var R := preload("res://ui/result_screen.gd")
	check(R.headline({"outcome": "won"}) == TranslationServer.translate("RESULT_WON") and R.headline({"place": 2}).contains("2"), "the result says won/draw/lost, or the place")


## Your own street (phase 5): points, things at their counts, the season thing, merge, the screen.
func test_street() -> void:
	var nov := Time.get_unix_time_from_datetime_string("2026-11-12T12:00:00")
	var dec := Time.get_unix_time_from_datetime_string("2026-12-15T12:00:00")
	var p := {}
	var a := Street.add_points(p, 60, nov)
	check(int(p.street_points) == 60 and a.unlocked.size() == 1 and str(a.unlocked[0].id) == "bench" and (a.season_item as Dictionary).is_empty(), "60 street points: a bench, no season outside the dates")
	var b := Street.add_points(p, -5, nov)
	check(int(b.earned) == 0 and int(p.street_points) == 60, "never fewer street points")
	var c := Street.add_points(p, 70, dec)
	check(c.unlocked.size() == 1 and str(c.unlocked[0].id) == "tree" and str(c.season_item.id) == "snowman", "in winter: the tree at 120 and the snowman")
	var d := Street.add_points(p, 1, dec)
	check((d.season_item as Dictionary).is_empty(), "the season thing only once")
	var have := Street.owned(p).map(func(it: Dictionary) -> String: return str(it.id))
	check(have == ["bench", "tree", "snowman"], "owned: what the points reached plus the season thing (%s)" % str(have))
	var m := ProfileMerge.merge({"street_points": 300, "street_items": ["snowman"], "unlocked_characters": ["netter"], "updated_at": "2"},
		{"street_points": 500, "unlocked_characters": ["whistler"], "updated_at": "1"})
	check(int(m.street_points) == 500 and m.street_items == ["snowman"] and m.unlocked_characters == ["netter", "whistler"], "merge: street points max, things and heroes united")
	var day := Daily.today(nov)
	check(day == "2026-11-12" and Daily.seed_for(day) == Daily.seed_for("2026-11-12") and Daily.seed_for(day) != Daily.seed_for("2026-11-13") and Daily.seed_for(day) > 0, "daily: one seed per UTC day")
	var q := {}
	check(Daily.claim(q, day) == 50 and Daily.done(q, day) and Daily.claim(q, day) == 0 and Daily.claim(q, "") == 0, "daily bonus once per day, never for a normal match")
	check(int(Daily.plan(nov).seed) == Daily.seed_for(day) and str(Daily.plan(nov).daily) == day, "the daily plan carries the seed and the day")
	var S := preload("res://ui/my_street_screen.gd")
	check(S.summary({"street_points": 130}).contains("130") and S.summary({"street_points": 130}).contains("220"), "the street says your points and the next thing")
	check(S.summary({"street_points": 130}, dec).contains(TranslationServer.translate("STREET_SNOWMAN")) and not S.summary({"street_points": 130, "street_items": ["snowman"]}, dec).contains(TranslationServer.translate("STREET_SNOWMAN")), "in a season the street tells you what to play for, until you have it")
	var seasons := Season.all()
	var apart := true
	for i in range(1, seasons.size()):
		apart = apart and str(seasons[i].start) > str(seasons[i - 1].end)
	check(apart and seasons.all(func(s): return s.has("item") and FileAccess.file_exists("res://assets/props/deco_%s.svg" % str(s.item.id))), "seasons never overlap and each has its art")
	check(Street.items().all(func(it): return FileAccess.file_exists("res://assets/props/deco_%s.svg" % str(it.id))), "every street thing has its art")
	var v: Node = load("res://ui/my_street_screen.tscn").instantiate()
	add_child(v)
	await get_tree().process_frame
	check(v._street != null, "the street screen opens")
	v.queue_free()


## Android preset for Play (White Kit design 16): unsigned gradle AAB under the steefbeest package, icons from
## tools/android_icons.gd; the debug test app exists only in the CI checkout
func test_android_preset() -> void:
	var cfg := ConfigFile.new()
	check(cfg.load("res://export_presets.cfg") == OK, "export_presets.cfg loads")
	var found := {}
	var i := 0
	while cfg.has_section("preset.%d" % i):
		found[cfg.get_value("preset.%d" % i, "name", "")] = "preset.%d" % i
		i += 1
	check(found.has("Android") and found.has("Web"), "presets Android and Web exist")
	if not found.has("Android") or not found.has("Web"):
		return
	var p: String = found["Android"]
	var o := p + ".options"
	var want := {
		"gradle_build/use_gradle_build": true, "gradle_build/export_format": 1, "gradle_build/target_sdk": "36",
		"gradle_build/min_sdk": "", "package/unique_name": ANDROID_PACKAGE, "package/name": ProjectSettings.get_setting("application/config/name"),
		"package/signed": false, "version/code": 1, "version/name": "",
		"architectures/arm64-v8a": true, "architectures/armeabi-v7a": true,
		"architectures/x86": false, "architectures/x86_64": false, "permissions/internet": true,
		"launcher_icons/main_192x192": "res://export/android/icons/icon_192.png",
		"launcher_icons/adaptive_foreground_432x432": "res://export/android/icons/adaptive_foreground_432.png",
		"launcher_icons/adaptive_background_432x432": "res://export/android/icons/adaptive_background_432.png",
		"launcher_icons/adaptive_monochrome_432x432": "",
	}
	for key in want:
		var got = cfg.get_value(o, key, "<missing>")
		check(typeof(got) == typeof(want[key]) and got == want[key], "Android preset %s = %s (got %s)" % [key, want[key], got])
	check(cfg.get_value(p, "platform", "") == "Android", "Android preset platform")
	check(cfg.get_value(p, "export_path", "") == "build/android/%s.aab" % ProjectSettings.get_setting("application/config/name").to_lower().replace(" ", "-"), "Android preset exports white-<name>.aab")
	for key in ["export_filter", "include_filter", "exclude_filter"]:
		check(cfg.get_value(p, key, "") == cfg.get_value(found["Web"], key, "<missing>"), "Android preset %s equals Web" % key)
	# online game: internet only; any other permission is a Play data-safety question
	for key in cfg.get_section_keys(o):
		if key.begins_with("permissions/") and key != "permissions/internet":
			var v = cfg.get_value(o, key)
			check(v == false or (v is PackedStringArray and v.is_empty()), "Android preset asks no " + key)
	check(ProjectSettings.get_setting("display/window/handheld/orientation") == 4, "sensor landscape on phones (both sides)")
	# release route and ci rewrite by line: each option line exactly once in the file
	var lines := FileAccess.get_file_as_string("res://export_presets.cfg").split("\n")
	for key in want:
		var n := 0
		for line in lines:
			if line.begins_with(key + "="):
				n += 1
		check(n == 1, "export_presets.cfg has %s exactly once (%d)" % [key, n])
	var text := FileAccess.get_file_as_string("res://export_presets.cfg")
	check(not text.contains(".debug\""), "debug package never committed")
	check(FileAccess.get_file_as_string("res://.gitignore").split("\n").has("/android/"), ".gitignore has /android/")
	var Icons: Script = load("res://tools/android_icons.gd")
	var sizes := {Icons.MAIN: 192, Icons.FOREGROUND: 432, Icons.BACKGROUND: 432}
	var fresh: Dictionary = Icons.all()
	for path in sizes:
		var img := Image.new()
		var ok := img.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) == OK
		check(ok and img.get_size() == Vector2i(sizes[path], sizes[path]), "%s is %d px" % [path, sizes[path]])
		if ok:
			img.convert(Image.FORMAT_RGBA8)
			var want_img: Image = fresh[path]
			want_img.convert(Image.FORMAT_RGBA8)
			check(img.get_data() == want_img.get_data(), "%s matches icon.svg (rerun tools/android_icons.gd)" % path)
	for path in [Icons.MAIN, Icons.BACKGROUND]:
		var img: Image = fresh[path]
		check(not img.detect_alpha(), path + " is opaque")
	check(not Icons.layers().is_empty(), "icon.svg has the foreground marker")
	# foreground: logo inside the 264 px safe circle, transparent outside
	var fg: Image = fresh[Icons.FOREGROUND]
	var outside := 0
	for y in 432:
		for x in 432:
			if Vector2(x + 0.5 - 216, y + 0.5 - 216).length() > 132.5 and fg.get_pixel(x, y).a > 0.0:
				outside += 1
	check(outside == 0 and Icons.reach(fg) > 60.0, "adaptive foreground inside the safe circle (%d px outside)" % outside)
	check(fg.get_pixel(0, 0).a == 0.0 and fg.get_pixel(216, 216).a > 0.0, "adaptive foreground w/o background layer")
	# P5.1: no old package left in preset or ci
	var workflows := files_under("res://.github/workflows/", [".yml"])
	check(workflows.size() > 0, "workflows readable")
	for path in ["res://export_presets.cfg"] + workflows:
		check(not FileAccess.get_file_as_string(path).contains("com.st33f."), "no com.st33f. package in " + path)
	var ci := FileAccess.get_file_as_string("res://.github/workflows/ci.yml")
	check(ci.contains("--export-debug \"Android\" \"$apk\"") and ci.contains("\\1.debug\"") and ci.contains("\\1 test\""),
		"ci builds the test app as <package>.debug, label <name> test")
	# w/o gradle godot refuses the target sdk override, so ci resets it
	check(ci.contains("gradle_build\\/target_sdk=\"\""), "ci resets target sdk for the prebuilt apk")
	# aapt2 piped into grep -q dies of SIGPIPE under pipefail: flaky label check
	check(not ci.contains("dump badging \"$apk\" | grep -q"), "ci label check reads aapt2 output w/o pipe")


## Themed skin (white-kit design 16.9, family B): assets per theme, clean SVGs, colour tables, the profile choice,
## the layers on the match screen and the settings row.
func test_art() -> void:
	var keys: Array = Art.THEMES[Art.ids()[0]].colors.keys()
	check(Art.ids() == PackedStringArray(["golden_hour", "evening_round"]), "art: two themes, golden hour first")
	for id in Art.ids():
		Art.theme = id
		check(keys.all(func(k): return Art.THEMES[id].colors.has(k)), "art: %s has every colour of the default theme" % id)
		check(Art.theme_name(id) != "" and Art.theme_name(id) != "THEME_" + id.to_upper(), "art: %s has a name" % id)
		for name in Art.THEMES[id].assets:
			var tex: Texture2D = load(Art.path(name)) if ResourceLoader.exists(Art.path(name)) else null
			check(tex != null and tex.get_width() > 0 and tex.get_height() > 0 and maxi(tex.get_width(), tex.get_height()) <= 2048, "art: %s loads (%s)" % [Art.path(name), id])
		var chars: Array = Content.load_json("res://data/characters.json").characters
		check(chars.all(func(c): return ResourceLoader.exists(Art.person_path(str(c.id), 0)) and ResourceLoader.exists(Art.person_path(str(c.id), 1))), "art: every hero has both team shirts in %s" % id)
	# import scale 3.0: each themed texture is 3 times its SVG, drawn sizes stay as before (white-kit design 16.15 E)
	var dims := RegEx.create_from_string('<svg[^>]*\\swidth="([0-9.]+)"[^>]*\\sheight="([0-9.]+)"')
	var sized := true
	var bad_size := []
	for id in Art.ids():
		Art.theme = id
		var paths: Array = Art.THEMES[id].assets.map(func(n): return Art.path(n))
		for f in files_under("res://assets/people/%s/" % id, [".svg"]):
			paths.append(f)
		for path in paths:
			var m := dims.search(FileAccess.get_file_as_string(path))
			var tex: Texture2D = load(path)
			if m == null or tex == null or absf(tex.get_width() - 3.0 * float(m.get_string(1))) > 1.0 or absf(tex.get_height() - 3.0 * float(m.get_string(2))) > 1.0 or maxi(tex.get_width(), tex.get_height()) > 2048:
				sized = false
				bad_size.append(path)
	Art.theme = Art.ids()[0]
	check(Art.IMPORT_SCALE == 3.0 and sized, "art: every themed texture is 3 times its SVG and at most 2048 %s" % str(bad_size))
	var svgs := ["res://icon.svg"]
	for id in Art.ids():
		svgs += files_under("res://assets/props/%s/" % id, [".svg"]) + files_under("res://assets/people/%s/" % id, [".svg"])
	var dirty := []
	for path in svgs:
		var text := FileAccess.get_file_as_string(path)
		for bad in ["<filter", "filter=", "<use", "href=", "<text", "<style", "class=", "<image"]:
			if text.contains(bad):
				dirty.append("%s: %s" % [path, bad])
	check(svgs.size() > 30 and dirty.is_empty(), "art: no SVG uses filters, references, text, styles or images %s" % str(dirty))
	var Icons := preload("res://tools/ios_icons.gd")
	var icon := FileAccess.get_file_as_string("res://icon.svg")
	var split: Dictionary = Icons.layers(icon)
	check(icon.contains('viewBox="0 0 128 128"') and icon.count(Icons.MARKER) == 1 and not split.is_empty(), "art: icon.svg is 128 x 128 with the foreground marker once")
	check(not FileAccess.file_exists("res://art/icon_candidate.svg"), "art: no icon candidate is left")
	check(Icons.opaque(icon, 128) and Icons.opaque(icon, 1024), "art: icon.svg renders opaque at 128 and 1024")
	check(not split.is_empty() and Icons.opaque(split.background, 128), "art: the background layer renders opaque")
	check(not split.is_empty() and Icons.has_clear(split.foreground, 128), "art: the foreground layer has transparent pixels")
	for n in Icons.SIZES:
		var png := Image.load_from_file("%s/icon_%d.png" % [Icons.DIR, n])
		var want: Image = Icons.render(n)
		check(png != null and png.get_format() == Image.FORMAT_RGB8 and png.get_size() == Vector2i(n, n) and png.get_data() == want.get_data(), "art: iOS icon %d is opaque RGB8 and equals the render of icon.svg" % n)
	# menu text contrast (WCAG): sky ink against the whole sky gradient, both themes, at least 4.5:1
	for id in Art.ids():
		Art.theme = id
		var grad: Gradient = UiTheme.sky_gradient().gradient
		var worst := 99.0
		for i in 33:
			worst = minf(worst, contrast(Art.color("sky_ink"), grad.sample(i / 32.0)))
		check(worst >= 4.5, "art: sky text in %s has contrast %.2f on the menu sky (min 4.5)" % [id, worst])
	Art.theme = Art.ids()[0]
	# boot colour: every place equals the default theme's boot (white-kit design 16.13)
	var boot: Color = Art.THEMES[Art.ids()[0]].colors.boot
	check(Array(Art.ids()).all(func(id): return Art.THEMES[id].colors.has("boot")), "boot: every theme has the boot colour")
	var near := func(c: Color) -> bool: return absf(c.r - boot.r) <= 1.5 / 255.0 and absf(c.g - boot.g) <= 1.5 / 255.0 and absf(c.b - boot.b) <= 1.5 / 255.0
	check(near.call(ProjectSettings.get_setting("application/boot_splash/bg_color")) and near.call(ProjectSettings.get_setting("rendering/environment/defaults/default_clear_color")) and not ProjectSettings.get_setting("application/boot_splash/show_image"), "boot: project.godot splash and clear colour")
	var presets := ConfigFile.new()
	check(presets.load("res://export_presets.cfg") == OK, "boot: export presets load")
	var ios_ok := false
	var web_ok := false
	for i in 8:
		var sec := "preset.%d.options" % i
		if presets.has_section_key(sec, "storyboard/custom_bg_color"):
			ios_ok = presets.get_value(sec, "storyboard/use_custom_bg_color") and near.call(presets.get_value(sec, "storyboard/custom_bg_color"))
		if presets.has_section_key(sec, "html/head_include"):
			var inc := str(presets.get_value(sec, "html/head_include"))
			var hex := RegEx.create_from_string("(?i)#[0-9a-f]{6}")
			var found := hex.search_all(inc)
			web_ok = found.size() == 2 and found.all(func(m): return near.call(Color(m.get_string())))
	check(ios_ok, "boot: iOS launch screen colour")
	check(web_ok, "boot: web head include has exactly two colours, both the boot colour")
	# the choice: debug argument, then the profile, then the default; damaged profiles give the default
	var first := Art.ids()[0]
	var second := Art.ids()[1]
	for bad in [{}, {"settings": "x"}, {"settings": []}, {"settings": {"theme": 3}}, {"settings": {"theme": "nope"}}]:
		check(Art.choose(bad, {}) == first, "art: %s gives the default theme" % str(bad))
	check(Art.choose({"settings": {"theme": second}}, {}) == second and Art.choose({"settings": {"theme": second}}, {"theme": first}) == first and Art.choose({}, {"theme": "nope"}) == first, "art: the profile chooses, the debug argument wins, an unknown id falls back")
	Art.init({}, {})
	var kept := Art.set_theme(second, {"settings": {"controls": "mouse"}, "k": 1})
	check(Art.theme == second and kept.settings.theme == second and kept.settings.controls == "mouse" and kept.k == 1, "art: choosing a theme keeps the other settings")
	check(Art.set_theme("nope", kept).settings.theme == second and Art.theme == second, "art: an unknown theme is ignored")
	check(Art.next_id(first) == second and Art.next_id(second) == first, "art: the settings row cycles through the themes")
	Art.init({"theme": second, "shot": "x"}, {"settings": {"theme": first}})
	check(Art.theme == second and Art.still and Art.set_theme(first, {}).is_empty(), "art: under --shot the argument wins and nothing is stored")
	Art.init({"shot": "x"}, {"settings": {"theme": second}})
	check(Art.theme == first, "art: under --shot the profile is not read")
	Art.still = false
	Art.theme = first
	# the match screen: sea behind the street, light over it, frame behind the HUD; decor never on a house or road
	Boot.args["seed"] = "4242"
	var v: Node = load("res://view/clean_view.tscn").instantiate()
	add_child(v)
	await get_tree().process_frame
	check(v.backdrop is ArtBackdrop and v.backdrop.z_index < v.ground.z_index and v.light is ArtLight and v.light.z_index >= v.actors.z_index, "art: backdrop behind the street, light over it")
	check(v.hud.get_parent().get_child(0) is ArtFrame and (v.hud.get_parent().get_child(0) as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE, "art: the frame sits behind the HUD and takes no input")
	var hero: Sprite2D = v._heroes.values()[0]
	var crook: Sprite2D = v._sprite("crook", Vector2(0, -80), v.CROOK_SCALE)
	check(absf(hero.texture.get_width() * absf(hero.scale.x) - 140.0) < 1.0 and absf(hero.texture.get_height() * hero.scale.y - 168.0) < 1.0 and hero.offset == Vector2(0, -240), "art: a hero keeps its drawn size (140 x 168) and anchor at import scale 3")
	check(absf(crook.texture.get_width() * crook.scale.x - 128.0) < 1.0 and absf(crook.texture.get_height() * crook.scale.y - 153.6) < 1.0, "art: a crook keeps its drawn size (128 x 154)")
	crook.free()
	var s: CleanSim = v.m.sim
	var spots: Array = v.street_spots(s)
	check(spots.size() >= 4 and spots.all(func(p): return [2, 3].has(s.tiles[int(p.pos.y / v.TP) * s.width + int(p.pos.x / v.TP)])) and str(spots) == str(v.street_spots(s)), "art: %d lamps and trees, all on pavement or grass, same every time" % spots.size())
	v.queue_free()
	Boot.args.erase("seed")
	var st: Node = load("res://ui/settings_screen.tscn").instantiate()
	add_child(st)
	await get_tree().process_frame
	var btn := st.find_child("ThemeButton", true, false) as Button
	check(btn != null and btn.text == Art.theme_name(first), "art: the settings screen has the theme row")
	st.queue_free()


## Sensor landscape (4): iOS gets LandscapeLeft+Right, Android sensorLandscape; 0 locked one side. Insets are mirror-safe.
func test_orientation_both_landscapes() -> void:
	check(int(ProjectSettings.get_setting("display/window/handheld/orientation")) == 4, "orientation is sensor landscape (both sides)")
	var win := Vector2(2400, 1080)
	var vp := Vector2(1920, 1080)
	var left_notch := SafeArea.from_rects(Rect2(88, 0, 2312 - 88, 1017), win, vp)
	var right_notch := SafeArea.from_rects(Rect2(0, 0, 2312, 1017), win, vp)
	check(left_notch.left > 0.0 and right_notch.left == 0.0, "left inset only when the notch is on the left")
	check(right_notch.right > 0.0 and is_equal_approx(right_notch.right, left_notch.right), "right inset follows the right edge, same math")
