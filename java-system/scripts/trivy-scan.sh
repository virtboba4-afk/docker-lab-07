#!/usr/bin/env bash
# Задание 6: сканирование образов Trivy. Использование: scripts/trivy-scan.sh <образ>...
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
for img in "$@"; do
  docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache aquasec/trivy:0.58.1 \
    image --quiet --skip-db-update --scanners vuln --format json "$img" 2>/dev/null | python scripts/trivy-summary.py "$img"
done
