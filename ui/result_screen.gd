extends Control
## After a session: place, points and pearls. Saves through Platform, so the cloud copy follows when signed in.


func _ready() -> void:
	theme = UiTheme.get_theme()
	Platform.entered("result")
	var bg := TextureRect.new()
	bg.texture = UiTheme.sky_gradient()
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var r: Dictionary = Boot.last_result if not Boot.last_result.is_empty() else {"place": 3, "points": 20, "character": "runner"}
	var outcome := apply_result(r)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 22)
	add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_child(_label(headline(r), UiTheme.heading(150)))
	if r.has("score"):
		box.add_child(_label(tr("RESULT_SCORE").format({"blue": int(r.score[0]), "orange": int(r.score[1])}), UiTheme.heading(56, UiTheme.sky_ink(), 0)))
	box.add_child(_label(tr("RESULT_POINTS").format({"points": int(r.get("points", 0))}), UiTheme.heading(56, UiTheme.sky_ink(), 0)))
	box.add_child(_label(tr("RESULT_PEARLS").format({"count": outcome.earned}), UiTheme.heading(44, UiTheme.GOLD, 8)))
	for rew in outcome.unlocked:
		box.add_child(_label(tr("RESULT_UNLOCKED").format({"name": tr(str(rew.name_key))}), UiTheme.heading(40, UiTheme.GOLD, 8)))
	var st: Dictionary = outcome.street
	var street_line := tr("RESULT_STREET_POINTS").format({"count": int(st.earned)})
	if int(st.daily_bonus) > 0:
		street_line += " · " + tr("RESULT_DAILY_BONUS").format({"count": int(st.daily_bonus)})
	box.add_child(_label(street_line, UiTheme.heading(40, UiTheme.sky_ink(), 0)))
	for it in st.unlocked + ([st.season_item] if not (st.season_item as Dictionary).is_empty() else []):
		box.add_child(_label(tr("RESULT_STREET_NEW").format({"name": tr(str(it.name_key))}), UiTheme.heading(40, UiTheme.GOLD, 8)))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 30)
	box.add_child(row)
	var again := Button.new()
	again.text = tr("RESULT_AGAIN")
	again.theme_type_variation = "PlayButton"
	again.pressed.connect(func() -> void: get_tree().change_scene_to_file(Boot.SCENES["game"]))
	row.add_child(again)
	var menu := Button.new()
	menu.text = tr("RESULT_MENU")
	menu.pressed.connect(func() -> void: get_tree().change_scene_to_file(Boot.SCENES["menu"]))
	row.add_child(menu)


## Won / draw / lost for a team match; the place for anything else (pure, tested).
static func headline(r: Dictionary) -> String:
	match str(r.get("outcome", "")):
		"won":
			return TranslationServer.translate("RESULT_WON")
		"draw":
			return TranslationServer.translate("RESULT_DRAW")
		"lost":
			return TranslationServer.translate("RESULT_LOST")
	return TranslationServer.translate("RESULT_PLACE").format({"place": r.get("place", 0)})


func _label(text: String, settings: LabelSettings) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.label_settings = settings
	return l


## Pure bookkeeping, also used by tests: pearls for the place, stats, mastery per character.
static func apply_result(r: Dictionary) -> Dictionary:
	var path: Dictionary = Content.load_json("res://data/path.json")
	var table: Array = path.pearls_for_place
	var earned := int(table[clampi(int(r.place), 1, table.size() - 1)])
	var p: Dictionary = Platform.load_profile()
	var before := int(p.get("pearls_total", 0))
	p["pearls_total"] = before + earned
	var stats: Dictionary = p.get("stats", {})
	stats["matches"] = int(stats.get("matches", 0)) + 1
	stats["wins"] = int(stats.get("wins", 0)) + (1 if int(r.place) == 1 else 0)
	p["stats"] = stats
	var mastery: Dictionary = p.get("mastery", {})
	var mine: Dictionary = mastery.get(str(r.get("character", "")), {})
	mine["matches"] = int(mine.get("matches", 0)) + 1
	mine["wins"] = int(mine.get("wins", 0)) + (1 if int(r.place) == 1 else 0)
	mastery[str(r.get("character", ""))] = mine
	p["mastery"] = mastery
	var w := Rewards.walk(path.rewards, before, before + earned)
	for rew in w.unlocked:
		Rewards.grant(p, rew)
	var bonus := Daily.claim(p, str(r.get("daily", "")))
	var street := Street.add_points(p, int(r.get("points", 0)) + bonus, Time.get_unix_time_from_system())
	street["daily_bonus"] = bonus
	Platform.save_profile(p)
	return {"earned": earned, "before": before, "after": before + earned, "unlocked": w.unlocked, "street": street}
