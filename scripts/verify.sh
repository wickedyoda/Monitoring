#!/usr/bin/env bash
# Validate every configuration file in this stack with the real parsers.
# Nothing is started; each check runs in a throwaway container.
#
#   ./scripts/verify.sh
#
# Requires: docker, curl (for envsubst use), and a .env file.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

fail=0
note() { printf '\n\033[1m== %s\033[0m\n' "$1"; }
ok()   { printf '   OK   %s\n' "$1"; }
bad()  { printf '   FAIL %s\n' "$1"; fail=1; }

[ -f .env ] || { echo "no .env — copy .env.example first" >&2; exit 1; }

note "compose"
if docker compose config -q; then ok "docker-compose.yml"; else bad "docker-compose.yml"; fi

note "prometheus"
if docker run --rm -v "$root/prometheus":/p --entrypoint promtool \
     prom/prometheus:v2.53.0 check config /p/prometheus.yml >/dev/null 2>&1; then
  ok "prometheus.yml"
else
  bad "prometheus.yml"
fi
for f in prometheus/rules/*.yml; do
  [ -e "$f" ] || continue
  if docker run --rm -v "$root/prometheus":/p --entrypoint promtool \
       prom/prometheus:v2.53.0 check rules "/p/${f#prometheus/}" >/dev/null 2>&1; then
    ok "$f"
  else
    bad "$f"
  fi
done

note "targets"
for f in prometheus/targets/*.yml.example; do
  python3 -c "import sys,yaml,sys; yaml.safe_load(open('$f'))" 2>/dev/null \
    && ok "$f" || bad "$f"
done

note "alertmanager"
if command -v envsubst >/dev/null 2>&1; then
  set -a; . ./.env; set +a
  envsubst < alertmanager/alertmanager.yml > /tmp/am-rendered.yml
  if docker run --rm -v /tmp:/t --entrypoint amtool prom/alertmanager:v0.27.0 \
       check-config /t/am-rendered.yml >/dev/null 2>&1; then
    ok "alertmanager.yml"
  else
    bad "alertmanager.yml"
  fi
else
  printf '   SKIP alertmanager.yml (envsubst missing)\n'
fi

note "blackbox"
if docker run --rm -v "$root/blackbox":/b --entrypoint blackbox_exporter \
     prom/blackbox-exporter:v0.25.0 --config.file=/b/blackbox.yml --config.check \
     >/dev/null 2>&1; then
  ok "blackbox.yml"
else
  bad "blackbox.yml"
fi

note "loki"
if docker run --rm -v "$root/loki":/etc/loki grafana/loki:3.2.0 \
     -config.file=/etc/loki/loki.yml -verify-config >/dev/null 2>&1; then
  ok "loki.yml"
else
  bad "loki.yml"
fi

note "json"
for f in $(find grafana -name '*.json'); do
  python3 -c "import json;json.load(open('$f'))" 2>/dev/null \
    && ok "$f" || bad "$f"
done

rm -f /tmp/am-rendered.yml
printf '\n'
if [ "$fail" -eq 0 ]; then
  printf '\033[32mall configuration valid\033[0m\n'
else
  printf '\033[31mone or more checks failed\033[0m\n'
  exit 1
fi
