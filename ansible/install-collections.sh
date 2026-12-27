#!/bin/bash
# Installs the playbook's collections into ansible/collections. Galaxy first,
# three tries, since it now and then resets the connection; a failed try's
# collections go, or the next would skip a missing dependency. If Galaxy still
# fails (it answered 503 for hours on 2026-12-26), the same tags from GitHub,
# with --no-deps because requirements-github.yml lists every collection.
set -u
cd "$(dirname "$0")" || exit 1

for try in 1 2 3; do
  [ "$try" = 1 ] || sleep "${GALAXY_RETRY_DELAY:-10}"
  uv run --locked ansible-galaxy collection install -r requirements.yml && exit 0
  rm -rf collections || exit 1
done

echo "install-collections: Galaxy failed three times, installing from GitHub" >&2
uv run --locked ansible-galaxy collection install --no-deps -r requirements-github.yml
