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


assert 'views.setColorInt(id, method, light, dark)' in provider
assert 'views.setTextColor(id, light)' in provider
assert 'views.setInt(id, method, light)' in provider
assert '"flutter.miau_palette"' in provider
assert '"flutter.theme_mode"' in provider
assert 'theme.surfaces.control' in provider and 'theme.surfaces.action' in provider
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


# The generated colors and drawable aliases are the palette actually used
# at runtime; exercise every theme plus both launcher modes.
tokens = (ROOT / 'kotlin/com/clara/miautreino/WidgetThemeTokens.kt').read_text()
day_surfaces = ET.parse(RES / 'values/miau_widget_system_palette.xml').getroot()
night_surfaces = ET.parse(RES / 'values-night/miau_widget_system_palette.xml').getroot()
by_mode = {m: {node.attrib['name']: node.text.strip() for node in root.findall('item')
               if node.attrib['type'] == 'drawable'}
           for m, root in [('light', day_surfaces), ('dark', night_surfaces)]}
names = ['original', 'neutral', 'lavender', 'matcha', 'peach', 'sky']
roles = ['ink', 'muted', 'accent', 'on_accent', 'control_ink']
surfaces = ['panel', 'card', 'row', 'control', 'action']
for i, palette in enumerate(names):
    block = tokens.split(f'    "{palette}" to WidgetThemePair(', 1)[1].split(
        f'    "{names[i + 1]}" to WidgetThemePair(' if i + 1 < len(names) else '\n)', 1)[0]
    values = re.findall(r'0xFF([0-9A-F]{6})\.toInt\(\)', block)
    assert len(values) == 10, palette
    for mode, start in [('light', 0), ('dark', 5)]:
        active = {k: '#' + v for k, v in zip(roles, values[start:start + 5])}
        for surface in surfaces:
            system_name = f'miau_widget_{palette}_system_{surface}'
            drawable = f'miau_widget_{palette}_{mode}_{surface}'
            assert by_mode[mode][system_name] == '@drawable/' + drawable
            shape = ET.parse(RES / 'drawable' / (drawable + '.xml')).getroot()
            active[surface] = '#' + shape.find('solid').attrib[NS + 'color'][-6:]
        for a, b in [('ink', 'panel'), ('ink', 'card'), ('ink', 'row'),
                     ('muted', 'panel'), ('muted', 'card'), ('accent', 'card'),
                     ('control_ink', 'control'), ('on_accent', 'action')]:
            assert contrast(active, a, b) >= 4.5, (palette, mode, a, b)
print('Generated widget palettes: 6 × light/dark contrast and day/night aliases OK')
