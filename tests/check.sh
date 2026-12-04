#!/usr/bin/env bash
set -Eeuo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
while IFS= read -r -d '' script; do
  bash -n "$script"
done < <(find scripts modules tests -type f -name '*.sh' -print0)
bash -n install.sh
bash -n bootstrap.sh
python3 -B tests/test_setup.py

