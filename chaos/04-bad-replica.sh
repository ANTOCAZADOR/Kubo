#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

BAD=""
restaurar() {
  kubectl -n tienda delete virtualservice catalog-retries --ignore-not-found >/dev/null
  if [ -n "$BAD" ]; then
    kubectl -n tienda delete "$BAD" --ignore-not-found >/dev/null
    kubectl -n tienda rollout status deployment/catalog-service --timeout=120s >/dev/null
  fi
}
trap restaurar EXIT

echo "== Experimento 4: una réplica defectuosa de catalog =="
kubectl -n tienda delete virtualservice catalog-retries --ignore-not-found >/dev/null
kubectl -n tienda rollout status deployment/catalog-service --timeout=60s >/dev/null

BAD=$(kubectl -n tienda get pod -l app=catalog-service -o name | head -1)
echo "Rompiendo $BAD: GET /api/products/{id} responde 500 (sus probes siguen sanas)"
kubectl -n tienda exec "$BAD" -c app -- sed -i \
  's/return response()->json(Product::findOrFail($id));/abort(500);/' \
  app/Http/Controllers/ProductController.php
kubectl -n tienda exec "$BAD" -c app -- grep -c "abort(500)" app/Http/Controllers/ProductController.php >/dev/null \
  || { echo "No se pudo modificar el controlador"; exit 1; }
sleep 3

echo
echo "-- Fase A: sin mitigación --"
echo "Hipótesis: cerca del 50 % de los pedidos fallan con 503."
chaos/measure.sh 25 orders

echo
echo "-- Fase B: con reintentos de Istio (2 intentos ante 5xx) --"
echo "Hipótesis: los errores bajan a casi 0, porque el reintento va a la réplica sana."
kubectl apply -f chaos/04-retries.yaml >/dev/null
sleep 5
chaos/measure.sh 25 orders

echo
echo "Restaurando: se elimina la réplica defectuosa y se quitan los reintentos"
