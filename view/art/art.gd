class_name Art
extends RefCounted
## Themed skin of the match and menus (white-kit design 16, family B): palette per theme, themed sprites, the
## player's choice in profile.settings.theme. Static only; the view reads colours and sprite paths from here.

const THEMES := { # first key is the default
	"golden_hour": {"colors": {
			"road": Color("8B8F98"), "pave": Color("EADFC8"), "pave2": Color("E2D4B8"), "kerb": Color("C6B99E"),
			"dash": Color("FFF8E8"), "grass": Color("A8C66C"), "grass2": Color("9DBF5A"), "square": Color("F2D49B"),
			"wall": Color("FBF0D9"), "door": Color("7A5A44"), "win": Color("9ED3EA"),
			"roof1": Color("C4553F"), "roof2": Color("D9825B"), "roof3": Color("7F93B0"), "roof4": Color("6F9E7F"),
			"tree": Color("6E9A3E"), "tree2": Color("9DBF5A"), "trunk": Color("8A6244"), "sea": Color("3E9FC8"),
			"foam": Color("F7FBF8"), "line": Color("5E4B3C"),
			"shadow": Color(0, 0, 0, 0.22), "side": Color(0, 0, 0, 0.13), "gloss": Color(1, 1, 1, 0.55),
			"light_a": Color("FFB24D", 0.42), "light_b": Color("FFB24D", 0.08), "light_c": Color("5B3A7A", 0.16),
			"sun": Color("FFE9A0", 0.45), "glow": Color("FFE9A0", 0.0),
			"wood": Color("B98552"), "wood2": Color("8A5F38"), "rope": Color("F4EEDC"), "gold": Color("FFC530"),
			"sign": Color("FFF6E3"), "ink": Color("2B3A4A"), "hud_line": Color("2B3A4A"),
			"blue": Color("3F8CFF"), "orange": Color("FF8A3D"), "alarm": Color("C42A1C"),
			"sky_ink": Color("2B3A4A"), "sky_top": Color("7FD8F0"), "sky_mid": Color("FFE7B0"), "sky_bottom": Color("FFC27A"),
			"boot": Color("7FD8F0")},
		"assets": ["bin_paper", "bin_plastic", "bin_rest", "crook", "crook_helper", "litter_paper", "litter_plastic",
			"litter_rest", "street_lamp", "street_tree"]},
	"evening_round": {"colors": {
			"road": Color("3C4160"), "pave": Color("7C7F9A"), "pave2": Color("6C6F8E"), "kerb": Color("555A7C"),
			"dash": Color("C9CCE6"), "grass": Color("3F5E5A"), "grass2": Color("4A7A7A"), "square": Color("8C7F8E"),
			"wall": Color("B9B4C9"), "door": Color("4E4263"), "win": Color("FFD77A"),
			"roof1": Color("8E4A5E"), "roof2": Color("A8674F"), "roof3": Color("56608F"), "roof4": Color("4F7F78"),
			"tree": Color("2F5560"), "tree2": Color("4A7A7A"), "trunk": Color("4B3F55"), "sea": Color("23306B"),
			"foam": Color("C9CCE6"), "line": Color("1B1F4E"),
			"shadow": Color(0, 0, 0, 0.32), "side": Color(0, 0, 0, 0.2), "gloss": Color(1, 1, 1, 0.35),
			"light_a": Color("F08A6B", 0.4), "light_b": Color("5A4A8A", 0.1), "light_c": Color("141A45", 0.35),
			"sun": Color("FFE9A0", 0.0), "glow": Color("FFE9A0", 0.55),
			"wood": Color("3A3F7A"), "wood2": Color("262B5C"), "rope": Color("F4EEDC"), "gold": Color("FFD77A"),
			"sign": Color("20244A"), "ink": Color("F4EEDC"), "hud_line": Color("8F94C4"),
			"blue": Color("5FA8FF"), "orange": Color("FF9A5C"), "alarm": Color("FF7A6B"),
			"sky_ink": Color("F4EEDC"), "sky_top": Color("1D2157"), "sky_mid": Color("5A4A8A"), "sky_bottom": Color("995844"),
			"boot": Color("1D2157")},
		"assets": ["bin_paper", "bin_plastic", "bin_rest", "crook", "crook_helper", "litter_paper", "litter_plastic",
			"litter_rest", "street_lamp", "street_tree"]},
}
const IMPORT_SCALE := 3.0 # themed SVGs import at this scale; everything that draws them divides by it
const TEAM_NAMES := ["blue", "orange"]

static var theme := "" # active theme id; "" until init
static var still := false # true under --shot: no ambient animation, profile neither read nor written
static var _tex := {}


## Debug argument first (--theme=<id>), then the profile, then the default; --shot reads and writes nothing.
static func init(args: Dictionary, profile: Dictionary = {}) -> void:
	still = args.has("shot")
	theme = choose({} if still else profile, args)


static func choose(profile: Dictionary, args: Dictionary) -> String:
	if THEMES.has(str(args.get("theme", ""))):
		return str(args.theme)
	var chosen := str(profile.get("settings", {}).get("theme", "")) if profile.get("settings") is Dictionary else ""
	return chosen if THEMES.has(chosen) else ids()[0]


static func ids() -> PackedStringArray:
	return PackedStringArray(THEMES.keys())


## Active theme id; first use inits from Boot.args and the profile (autoloads are ready by then).
static func active() -> String:
	if theme == "":
		init(Boot.args, Platform.load_profile())
	return theme if THEMES.has(theme) else ids()[0]


static func color(key: String) -> Color:
	var c: Dictionary = THEMES[active()].colors
	if not c.has(key):
		push_error("art: no colour %s in %s" % [key, active()])
		return Color.MAGENTA
	return c[key]


## Name in the current language, from i18n/strings.csv (THEME_<ID>).
static func theme_name(id: String) -> String:
	return TranslationServer.translate("THEME_" + (id if THEMES.has(id) else ids()[0]).to_upper())


## Next theme in the list, wrapping round (the settings row cycles on tap).
static func next_id(id: String) -> String:
	var all := ids()
	return all[(all.find(id) + 1) % all.size()]


## Selects a theme and stores it in the profile (unless still); an unknown id is ignored.
static func set_theme(id: String, profile: Dictionary) -> Dictionary:
	if not THEMES.has(id):
		return profile
	theme = id
	if not still:
		var s: Dictionary = profile.get("settings", {}) if profile.get("settings") is Dictionary else {}
		s["theme"] = id
		profile["settings"] = s
	return profile


static func path(name: String) -> String:
	return "res://assets/props/%s/%s.svg" % [active(), name]


static func person_path(id: String, team: int) -> String:
	return "res://assets/people/%s/%s_%s.svg" % [active(), id, TEAM_NAMES[clampi(team, 0, TEAM_NAMES.size() - 1)]]


## Themed prop texture, cached per path.
static func tex(name: String) -> Texture2D:
	var p := path(name)
	if not _tex.has(p):
		_tex[p] = load(p)
	return _tex[p]


static func team(t: int) -> Color:
	return color("blue" if t == 0 else "orange")


## Shadow under a round thing standing on the ground (16.4): flat ellipse, soft edge from a second larger pass.
static func draw_ground_shadow(ci: CanvasItem, at: Vector2, rx: float, ry: float) -> void:
	var c := color("shadow")
	ci.draw_set_transform(at, 0.0, Vector2(1.0, ry / rx))
	ci.draw_circle(Vector2.ZERO, rx * 1.12, Color(c, c.a * 0.5))
	ci.draw_circle(Vector2.ZERO, rx, c)
	ci.draw_set_transform(Vector2.ZERO)


## Wood sign style for HUD panels: theme sign colour, hud line border, drop shadow below.
static func sign_box(radius: int = 22) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color("sign")
	s.border_color = color("hud_line")
	s.set_border_width_all(4)
	s.set_corner_radius_all(radius)
	s.shadow_color = Color(0, 0, 0, 0.22)
	s.shadow_size = 2
	s.shadow_offset = Vector2(4, 8)
	s.content_margin_left = 24
	s.content_margin_right = 24
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s
