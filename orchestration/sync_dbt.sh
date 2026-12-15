#!/usr/bin/env bash
# Copy the dbt project (repo root) into include/, which Astro ships into every Airflow container.
# Run before `astro dev start` / `astro dev restart`, and after changing any dbt model.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
dest="$here/include/dbt/sf_bva"
mkdir -p "$dest"
rsync -a --delete \
  --exclude '.git' --exclude '.venv' --exclude 'orchestration' --exclude 'target' \
  --exclude 'logs' --exclude 'data/raw/*.csv' --exclude '*.duckdb*' \
  "$here/../" "$dest/"
echo "dbt project synced to $dest"
