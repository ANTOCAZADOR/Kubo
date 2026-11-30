#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== Experimento 1: pérdida de una réplica de catalog =="
echo "Hipótesis: con 2 réplicas, perder una de golpe no produce errores (o casi ninguno) para el cliente."
kubectl -n tienda rollout status deployment/catalog-service --timeout=60s >/dev/null

OUT=$(mktemp)
chaos/measure.sh 45 orders "$OUT" &
M=$!

sleep 15
POD=$(kubectl -n tienda get pod -l app=catalog-service -o name | head -1)
echo "[~15 s] Eliminando $POD sin periodo de gracia"
kubectl -n tienda delete "$POD" --grace-period=0 --force >/dev/null 2>&1

wait $M
echo
kubectl -n tienda get pods -l app=catalog-service
