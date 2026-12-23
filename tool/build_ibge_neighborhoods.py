"""Generate the bundled Censo 2022 neighborhood index from the IBGE ZIP."""

import argparse
import hashlib
import io
import json
from pathlib import Path
import zipfile

import shapefile
from shapely.geometry import shape

SOURCE_SHA256 = "e46b35e755bdf634a550760e34afee01df354f29cfcea48f739705367f98323b"
STATE_CODES = (
    "11 RO 12 AC 13 AM 14 RR 15 PA 16 AP 17 TO "
    "21 MA 22 PI 23 CE 24 RN 25 PB 26 PE 27 AL 28 SE 29 BA "
    "31 MG 32 ES 33 RJ 35 SP 41 PR 42 SC 43 RS 50 MS 51 MT 52 GO 53 DF"
).split()
STATES = dict(zip(STATE_CODES[::2], STATE_CODES[1::2], strict=True))


def build(source):
    if hashlib.sha256(source.read_bytes()).hexdigest() != SOURCE_SHA256:
        raise ValueError("Expected the pinned national IBGE 2022 neighborhood ZIP.")
    municipalities = {}
    neighborhoods = {}
    with zipfile.ZipFile(source) as archive:
        with shapefile.Reader(
            shp=io.BytesIO(archive.read("BR_bairros_CD2022.shp")),
            shx=io.BytesIO(archive.read("BR_bairros_CD2022.shx")),
            dbf=io.BytesIO(archive.read("BR_bairros_CD2022.dbf")),
            encoding="utf-8",
        ) as reader:
            for item in reader.iterShapeRecords():
                row = item.record
                name = row["NM_BAIRRO"].strip()
                municipality = row["CD_MUN"]
                if not name or not municipality or not row["CD_BAIRRO"]:
                    continue
                geometry = shape(item.shape.__geo_interface__)
                if geometry.is_empty:
                    continue
                if geometry.geom_type == "MultiPolygon":
                    geometry = max(geometry.geoms, key=lambda polygon: polygon.area)
                point = geometry.representative_point()
                municipalities[municipality] = [
                    row["NM_MUN"].strip(),
                    STATES[row["CD_UF"]],
                ]
                neighborhoods[row["CD_BAIRRO"]] = [
                    name, round(point.y, 3), round(point.x, 3)
                ]
    return {"cities": municipalities, "neighborhoods": neighborhoods}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    data = build(args.source)
    args.output.write_text(
        json.dumps(data, ensure_ascii=False, separators=(",", ":"), sort_keys=True)
        + "\n",
        encoding="utf-8",
    )
    print(f'{len(data["neighborhoods"])} neighborhoods in {len(data["cities"])} municipalities')


if __name__ == "__main__":
    main()
