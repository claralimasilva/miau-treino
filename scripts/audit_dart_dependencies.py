"""Check exact resolved pub versions in OSV. No secrets or user data."""
import json
import pathlib
import urllib.request

data = json.loads(pathlib.Path("build/dependency-review/dart-deps.json").read_text())
queries = [
    {"package": {"name": p["name"], "ecosystem": "Pub"}, "version": p["version"]}
    for p in data["packages"]
    if p.get("source") == "hosted"
]
report = []
for i in range(0, len(queries), 50):
    batch = queries[i:i + 50]
    req = urllib.request.Request(
        "https://api.osv.dev/v1/querybatch",
        data=json.dumps({"queries": batch}).encode(),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=30) as response:
        results = json.load(response)["results"]
    if len(results) != len(batch):
        raise RuntimeError("Incomplete OSV response")
    for query, result in zip(batch, results):
        report.append({"package": query["package"]["name"], "version": query["version"],
                       "advisories": result.get("vulns", [])})
if not report:
    raise RuntimeError("No hosted packages found")
print(json.dumps(report, indent=2))
