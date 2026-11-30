#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

restaurar() {
  kubectl -n tienda scale statefulset/catalog-db --replicas=1 >/dev/null
  kubectl -n tienda rollout status statefulset/catalog-db --timeout=180s >/dev/null
  kubectl -n tienda rollout status deployment/catalog-service --timeout=180s >/dev/null
}
trap restaurar EXIT

reinicios() {
  kubectl -n tienda get pods -l app=catalog-service \
    -o jsonpath='{range .items[*]}{.metadata.name}{" reinicios="}{range .status.containerStatuses[?(@.name=="app")]}{.restartCount}{end}{"\n"}{end}'
}

echo "== Experimento 6: base de datos de catalog caída =="
echo "Hipótesis: los pods de catalog salen del balanceo (0/1) pero no se reinician,"
echo "orders responde 503 controlado, y al volver la base todo se recupera solo y sin perder datos."
kubectl -n tienda rollout status deployment/catalog-service --timeout=60s >/dev/null

echo
echo "Reinicios antes:"
reinicios

OUT=$(mktemp)
chaos/measure.sh 75 orders "$OUT" &
M=$!

sleep 15
echo "[~15 s] Apagando catalog-db (StatefulSet a 0 réplicas)"
kubectl -n tienda scale statefulset/catalog-db --replicas=0 >/dev/null

sleep 18
echo "[~33 s] Estado de catalog con la base caída:"
kubectl -n tienda get pods -l app=catalog-service

sleep 7
echo "[~40 s] Restaurando catalog-db"
kubectl -n tienda scale statefulset/catalog-db --replicas=1 >/dev/null

wait $M
kubectl -n tienda rollout status deployment/catalog-service --timeout=180s >/dev/null

echo
echo "Reinicios después:"
reinicios
echo
echo "Productos en la base tras la recuperación:"
kubectl -n tienda exec catalog-db-0 -- psql -U catalog -d catalog -tAc "select count(*) from products"
