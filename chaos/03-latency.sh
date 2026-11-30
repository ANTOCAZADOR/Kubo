#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

restaurar() { kubectl -n tienda delete virtualservice catalog-chaos --ignore-not-found >/dev/null; }
trap restaurar EXIT

echo "== Experimento 3: latencia de 5 s en catalog =="
echo "Hipótesis: orders corta a los 3 s (su timeout) y responde 503 controlado,"
echo "sin quedarse colgado los 5 s que tarda catalog."
restaurar
kubectl -n tienda rollout status deployment/catalog-service --timeout=60s >/dev/null

OUT=$(mktemp)
chaos/measure.sh 60 orders "$OUT" &
M=$!

sleep 15
echo "[~15 s] Inyectando 5 s de retraso en las llamadas a catalog-service"
kubectl apply -f chaos/03-latency.yaml >/dev/null

sleep 25
echo "[~40 s] Quitando el retraso"
restaurar

wait $M
echo
echo "Latencias de los pedidos fallidos:"
awk '$2 !~ /^2/ {printf "  t=%2ds  HTTP %s  %.2f s\n", $1, $2, $3}' "$OUT"
