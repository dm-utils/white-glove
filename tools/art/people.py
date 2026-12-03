"""Builds the White Glove heroes as SVGs (stdlib only): one file per character in assets/people/, the same style
as the other game art (thick ink outline, flat colours, one highlight). The view bobs and tilts them while walking.

Every SVG is 200 x 240 with the feet at (100, 200): the view places that point on the character's position.
Colours come from data/characters.json: <id>.svg wears the hero's own colour (menus, matches its HUD colour);
<id>_blue.svg and <id>_orange.svg wear the team colour in a match. Headwear (and the dog) keep the hero's own colour,
so a hero stays recognisable in either team.
Themes (white-kit design 16): every theme in THEMES gets the team shirts again in assets/people/<theme>/, with its
own line colour and width, shadow and team colours (design graphics-2026-11-30-ronde2, skins f and v).
Usage: python -I tools/art/people.py
"""
import json
import os

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
OUT = os.path.join(ROOT, "assets", "people")
INK = "#2B3A4A"
SKIN = "#F2C9A0"
S = f'stroke="{INK}" stroke-width="7" stroke-linejoin="round" stroke-linecap="round"'
SHADOW = 0.18
THEMES = {
    "golden_hour": {"ink": "#5E4B3C", "lw": 5, "shadow": 0.22, "teams": ["3F8CFF", "FF8A3D"]},
    "evening_round": {"ink": "#1B1F4E", "lw": 5, "shadow": 0.32, "teams": ["5FA8FF", "FF9A5C"]},
}


def use(theme: dict) -> None:
    """Swaps the style globals the builders read."""
    global INK, S, SHADOW
    INK, SHADOW = theme["ink"], theme["shadow"]
    S = f'stroke="{INK}" stroke-width="{theme["lw"]}" stroke-linejoin="round" stroke-linecap="round"'


def darker(hex_color: str, f: float = 0.75) -> str:
    h = hex_color.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
    return "#%02X%02X%02X" % (int(r * f), int(g * f), int(b * f))


def body(shirt: str) -> list:
    return [
        f'<ellipse cx="100" cy="200" rx="44" ry="11" fill="#000" opacity="{SHADOW}"/>',
        f'<rect x="78" y="160" width="18" height="38" rx="8" fill="{INK}"/>',  # legs
        f'<rect x="104" y="160" width="18" height="38" rx="8" fill="{INK}"/>',
        f'<rect x="66" y="104" width="68" height="66" rx="20" fill="{shirt}" {S}/>',  # torso
        f'<rect x="50" y="112" width="20" height="44" rx="10" fill="{shirt}" {S}/>',  # arms
        f'<rect x="130" y="112" width="20" height="44" rx="10" fill="{shirt}" {S}/>',
        f'<circle cx="100" cy="76" r="32" fill="{SKIN}" {S}/>',  # head
        f'<circle cx="90" cy="76" r="4.5" fill="{INK}"/><circle cx="112" cy="76" r="4.5" fill="{INK}"/>',
        f'<path d="M92 92 Q101 99 110 92" fill="none" stroke="{INK}" stroke-width="4" stroke-linecap="round"/>',
        '<circle cx="80" cy="64" r="6" fill="#FFFFFF" opacity="0.5"/>',
    ]


HATS = {
    # runner: a cap with a white top and a dark peak
    "runner": lambda c: [f'<path d="M66 60 Q100 26 134 60 Z" fill="#FFFFFF" {S}/>',
                          f'<rect x="62" y="56" width="76" height="12" rx="6" fill="{darker(c, 0.6)}" {S}/>'],
    # whistler: a wide yellow rain hat
    "whistler": lambda c: [f'<path d="M58 66 Q100 18 142 66 Q100 58 58 66 Z" fill="#FFD23F" {S}/>'],
    # netter: a cap turned backwards in the shirt colour
    "netter": lambda c: [f'<path d="M70 58 Q100 30 130 58 Z" fill="{darker(c)}" {S}/>',
                      f'<rect x="120" y="52" width="26" height="9" rx="4" fill="{darker(c)}" {S}/>'],
    # dog walker: a bobble hat, and the dog on a lead next to them
    "dogwalker": lambda c: [f'<path d="M68 62 Q68 34 100 34 Q132 34 132 62 Z" fill="{darker(c)}" {S}/>',
                            f'<circle cx="100" cy="30" r="9" fill="#FFFFFF" {S}/>',
                            f'<path d="M54 152 Q36 160 34 176" fill="none" stroke="#E8503A" stroke-width="4"/>',
                            f'<ellipse cx="28" cy="190" rx="22" ry="13" fill="#C08A4E" stroke="{INK}" stroke-width="5"/>',
                            f'<circle cx="34" cy="174" r="12" fill="#C08A4E" stroke="{INK}" stroke-width="5"/>',
                            f'<ellipse cx="28" cy="168" rx="5" ry="9" fill="#8A5A2E" stroke="{INK}" stroke-width="3"/>',
                            f'<circle cx="38" cy="172" r="2.5" fill="{INK}"/>'],
}


TEAMS = ("blue", "orange")


def write(name: str, parts: list, out: str = OUT) -> None:
    svg = '<svg xmlns="http://www.w3.org/2000/svg" width="200" height="240" viewBox="0 0 200 240">' + "".join(parts) + "</svg>\n"
    with open(os.path.join(out, f"{name}.svg"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(svg)


def main() -> None:
    data = json.load(open(os.path.join(ROOT, "data", "characters.json"), encoding="utf-8"))
    chars = data["characters"]
    os.makedirs(OUT, exist_ok=True)
    for c in chars:
        own = "#" + c["color"]
        hat = HATS.get(c["id"], lambda _: [])(own)
        write(c["id"], body(own) + hat)
        for team, color in zip(TEAMS, data["team_colors"]):
            write(f"{c['id']}_{team}", body("#" + color) + hat)
    print("wrote", len(chars), "characters x", 1 + len(TEAMS), "shirts to", os.path.normpath(OUT))
    for theme, t in THEMES.items():  # after the flat set: use() swaps the style globals
        use(t)
        out = os.path.join(OUT, theme)
        os.makedirs(out, exist_ok=True)
        for c in chars:
            hat = HATS.get(c["id"], lambda _: [])("#" + c["color"])
            for team, color in zip(TEAMS, t["teams"]):
                write(f"{c['id']}_{team}", body("#" + color) + hat, out)
        print("wrote", len(chars), "characters x", len(TEAMS), "team shirts to", os.path.normpath(out))


if __name__ == "__main__":
    main()
