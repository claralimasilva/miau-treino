"""Check RemoteViews resource contracts without pretending to test launcher rendering."""
from pathlib import Path
import re
import xml.etree.ElementTree as ET

ROOT = Path("android/app/src/main")
NS = "{http://schemas.android.com/apk/res/android}"
provider = (ROOT / "kotlin/com/clara/miautreino/WorkoutWidgetProvider.kt").read_text()
ids = set(re.findall(r"R\.id\.(\w+)", provider))
names = ["workout_widget", "workout_widget_wide", "workout_widget_square",
         "workout_widget_tall", "workout_widget_legacy"]
allowed = {"LinearLayout", "TextView", "ImageView", "Chronometer"}
for name in names:
    root = ET.parse(ROOT / "res/layout" / (name + ".xml")).getroot()
    views = {}
    for element in root.iter():
        assert element.tag in allowed, (name, element.tag)
        ident = element.get(NS + "id")
        if ident:
            key = ident.split("/")[-1]
            assert key not in views, (name, key, "duplicate")
            views[key] = element
    assert ids <= views.keys(), (name, ids - views.keys())
    assert views["widget_primary"].tag == "LinearLayout"
    assert views["widget_current_name"].tag == "TextView"
    assert views["widget_rest"].tag == "Chronometer"
    assert views["widget_action"].get(NS + "background") == "@drawable/widget_primary_button"
    assert views["widget_current_name"].get(NS + "maxLines") is not None
    assert views["widget_detail"].get(NS + "maxLines") is not None
    print(f"{name}: {len(views)} IDs, RemoteViews contract OK")

# In API 26–30, fixed drawables and literal text must use the same palette.
# In API 31+, the launcher resolves both resources with its own day/night mode.
RES = ROOT / "res"


def entries(folder):
    return {c.attrib["name"]: c.text.strip()
            for file in (RES / folder).glob("*widget*.xml")
            for c in ET.parse(file).getroot().findall("color")}


day = entries("values")
night_overrides = entries("values-night-v31")
night = {**day, **night_overrides}


def rgb(colors, name):
    value = colors[name]
    if value.startswith("@color/"):
        return rgb(colors, value.removeprefix("@color/"))
    assert re.fullmatch(r"#[0-9a-fA-F]{6}", value), value
    return [int(value[i:i + 2], 16) / 255 for i in (1, 3, 5)]


def luminance(colors, name):
    linear = (v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4
              for v in rgb(colors, name))
    return sum(v * w for v, w in zip(linear, (.2126, .7152, .0722)))


def contrast(colors, left, right):
    low, high = sorted(luminance(colors, n) for n in (left, right))
    return (high + .05) / (low + .05)


assert 'views.setColor(id, method, color)' in provider
assert 'Configuration.UI_MODE_NIGHT_MASK' in provider
for neutral in ("", "neutral_"):
    day_prefix = "widget_" + neutral
    fixed_prefix = "widget_night_" + neutral
    for part in ("ink", "muted", "accent", "on_accent", "background", "control",
                 "row", "primary_surface", "primary_outline", "control_outline"):
        assert night_overrides[day_prefix + part] == "@color/" + fixed_prefix + part
        assert all(day_prefix + part not in entries(d.name)
                   for d in RES.glob("values-night*") if d.name != "values-night-v31")
    for mode, colors, prefix in (("day", day, day_prefix), ("night", night, day_prefix),
                                  ("legacy-night", day, fixed_prefix)):
        pairs = (("ink", "background"), ("ink", "row"), ("ink", "primary_surface"),
                 ("ink", "control"), ("muted", "background"), ("muted", "primary_surface"),
                 ("accent", "primary_surface"), ("on_accent", "accent"))
        for foreground, background in pairs:
            ratio = contrast(colors, prefix + foreground, prefix + background)
            assert ratio >= 4.5, (mode, neutral, foreground, background, ratio)
        if mode != "day":
            for outline, surface in (("control_outline", "control"),
                                     ("primary_outline", "primary_surface")):
                assert contrast(colors, prefix + outline, prefix + surface) >= 3
        print(f"{neutral or 'original'} {mode}: text and control contrast OK")

    panels = ("neutral_background", "neutral_button", "neutral_primary_button",
              "neutral_primary_card", "neutral_row") if neutral else (
                  "background", "button", "primary_button", "primary_card", "row_background")
    for panel in panels:
        drawable = ET.parse(RES / "drawable" / f"widget_night_{panel}.xml").getroot()
        for element in drawable.iter():
            color = element.get(NS + "color")
            if color:
                assert color.startswith("@color/" + fixed_prefix), (panel, color)
