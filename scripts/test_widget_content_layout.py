"""Static test of action order, provider aliases and preservation of rest controls."""
from pathlib import Path
import xml.etree.ElementTree as ET

root = Path("android/app/src/main")
ns = "{http://schemas.android.com/apk/res/android}"
resources = root / "res"
provider = (root / "kotlin/com/clara/miautreino/WorkoutWidgetProvider.kt").read_text()

for suffix, grid in (("", (2, 2)), ("_wide", (4, 2)), ("_square", (4, 4)), ("_tall", (4, 6))):
    name = f"workout_widget{suffix}"
    info = ET.parse(resources / "xml" / (name + "_info.xml")).getroot()
    assert tuple(int(info.attrib[ns + a]) for a in ("targetCellWidth", "targetCellHeight")) == grid
    widget = ET.parse(resources / "layout" / (name + ".xml")).getroot()
    views = {element.get(ns + "id", "").split("/")[-1]: element for element in widget.iter()}
    assert views["widget_primary"].find(".//*[@{0}id='@+id/widget_rest']".format(ns)) is not None
    action = views["widget_action"]
    assert action.get(ns + "maxLines") == "2"
    assert action.get(ns + "autoSizeTextType") == "uniform"
    assert views["widget_minus"].get(ns + "visibility") == "gone"
    assert views["widget_minus"].get(ns + "layout_width") == "0dp"
    assert views["widget_minus"].get(ns + "text") is None
    assert views["widget_plus"].get(ns + "text") == "+15 s"
    for action_key in ("widget_action", "widget_open_session", "widget_minus", "widget_plus"):
        assert views[action_key] in widget[-1], (name, action_key, "action not in fixed footer")
    print(name, grid, "geometry and action order OK")

assert 'canDone -> "Concluir exercício"' in provider
assert 'canSkip -> "Pular descanso"' in provider
assert 'active == null && raw == null -> "Começar treino"' in provider
assert 'control(R.id.widget_minus' not in provider
assert 'control(R.id.widget_plus, canSkip && resting && secondaryActions' in provider
assert 'if (canSkip) "skip" else "done"' in provider
assert 'WidgetSessionCommands.canWrite(context)' in provider
