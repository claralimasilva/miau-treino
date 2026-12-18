#!/usr/bin/env bash
set -euo pipefail

# Run after dependency resolution. Only the quality workflow may push fixes.
if ! dart format --output=none --set-exit-if-changed lib test tool; then
  echo '::error::Dart formatting check failed. Run dart format lib test tool.'
  exit 1
fi

if ! git ls-files --error-unmatch -- pubspec.lock >/dev/null ||
   ! git diff --exit-code HEAD -- pubspec.lock; then
  echo '::error::pubspec.lock must be tracked and match the result of flutter pub get.'
  exit 1
fi
