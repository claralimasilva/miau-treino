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
