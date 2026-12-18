#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Same SDK as GitHub Actions. Keep SDK and venv outside web output.
sdk="$PWD/.vercel-flutter"
if [[ ! -x "$sdk/bin/flutter" ]]; then
  git clone --depth 1 --branch 3.50.3 https://github.com/flutter/flutter.git "$sdk"
fi
export PATH="$sdk/bin:$PATH"
flutter --version
flutter config --no-analytics
python3 -m venv /tmp/miau-treino-python
source /tmp/miau-treino-python/bin/activate
python -m pip install 'Pillow==12.1.1'
flutter pub get
python scripts/prepare_web.py icons
flutter build web --release --base-href / --no-web-resources-cdn \
  --dart-define="MIAU_WEB_BUILD=$(git rev-parse --short HEAD)" \
  --dart-define="MIAU_OAUTH_ENABLED=${MIAU_OAUTH_ENABLED:-false}"
# Metadata is optional: never fabricate an APK version when GitHub is unavailable.
releases="$(mktemp)"
if curl --fail --silent --show-error --connect-timeout 10 --max-time 25 \
  'https://api.github.com/repos/claralimasilva/miau-treino/releases?per_page=100' > "$releases"; then
  python - "$releases" <<'PY'
import json, sys
from pathlib import Path
p = Path(sys.argv[1])
data = json.loads(p.read_text())
p.write_text(json.dumps([data] if isinstance(data, list) else []))
PY
else
  printf '[]' > "$releases"
fi
python scripts/android_version_manifest.py published --releases "$releases" --output build/web/version.json
rm -f "$releases"
python scripts/prepare_web.py manifest
node --check build/web/miau-sw.js
node --check build/web/pwa-register.js
node --check build/web/gymiau-media.js
node --check build/web/miau-push.js
node scripts/test_web_worker.cjs
node scripts/test_pwa_install.cjs
