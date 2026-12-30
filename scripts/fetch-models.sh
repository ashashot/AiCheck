#!/bin/bash
# Prepares the built-in models in Models/ (about 300 MB; the download is about 1.1 GB, once).
# Needs uv: https://docs.astral.sh/uv/
set -euo pipefail
cd "$(dirname "$0")/.."

script=scripts/models/convert_ru.py
stamp="$(shasum -a 256 "$script" | cut -d' ' -f1)"
[[ "$(cat Models/ru/VERSION 2>/dev/null)" == "$stamp" ]] && exit 0

command -v uv >/dev/null || { echo "Install uv first: brew install uv" >&2; exit 1; }
rm -rf Models/ru
uv run --quiet --script "$script" Models/ru
echo "$stamp" > Models/ru/VERSION
echo "Prepared the Russian models"
