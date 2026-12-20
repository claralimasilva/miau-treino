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
# Vercel serves the canonical Android manifest by an exact external rewrite.
# Do not leave a static snapshot that could shadow the rewrite.
rm -f build/web/version.json
python scripts/prepare_web.py manifest
node --check build/web/miau-sw.js
node --check build/web/pwa-register.js
node --check build/web/gymiau-media.js
node --check build/web/miau-push.js
node scripts/test_web_worker.cjs
node scripts/test_pwa_install.cjs
