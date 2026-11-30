#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

CACHE_ON=0
restaurar() {
  kubectl -n tienda scale deployment/auth-service --replicas=2 >/dev/null
  if [ "$CACHE_ON" = 1 ]; then
    kubectl -n tienda set env deployment/catalog-service deployment/orders-service AUTH_CACHE_TTL- >/dev/null
    kubectl -n tienda rollout status deployment/catalog-service --timeout=180s >/dev/null
    kubectl -n tienda rollout status deployment/orders-service --timeout=180s >/dev/null
  fi
  kubectl -n tienda rollout status deployment/auth-service --timeout=180s >/dev/null
}
trap restaurar EXIT

caida_de_auth() {
  chaos/measure.sh 50 orders &
  local M=$!
  sleep 15
  echo "[~15 s] Escalando auth-service a 0 réplicas"
  kubectl -n tienda scale deployment/auth-service --replicas=0 >/dev/null
  sleep 20
  echo "[~35 s] Restaurando auth-service a 2 réplicas"
  kubectl -n tienda scale deployment/auth-service --replicas=2 >/dev/null
  wait $M
}

echo "== Experimento 5: auth-service caído =="
for d in auth catalog orders; do
  kubectl -n tienda rollout status deployment/$d-service --timeout=60s >/dev/null
done

echo
echo "-- Fase A: sin caché de validación --"
echo "Hipótesis: mientras auth está caído, todos los pedidos fallan con 503 controlado."
caida_de_auth
kubectl -n tienda rollout status deployment/auth-service --timeout=180s >/dev/null

echo
echo "-- Fase B: con caché de validación de 60 s (AUTH_CACHE_TTL=60) --"
echo "Hipótesis: los tokens ya validados siguen en caché y no hay errores durante la caída."
echo "Activando la caché en catalog y orders (reinicio sin cortes)..."
CACHE_ON=1
kubectl -n tienda set env deployment/catalog-service deployment/orders-service AUTH_CACHE_TTL=60 >/dev/null
kubectl -n tienda rollout status deployment/catalog-service --timeout=180s >/dev/null
kubectl -n tienda rollout status deployment/orders-service --timeout=180s >/dev/null
caida_de_auth

echo
echo "Restaurando: se desactiva la caché y se espera a que todo vuelva a su estado normal..."
