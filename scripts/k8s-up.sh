#!/usr/bin/env bash
set -e
cd "$(dirname "$0")/.."

echo "Contexto: $(kubectl config current-context)"

kubectl apply -f k8s/00-namespace.yaml
./scripts/k8s-secrets.sh

kubectl -n tienda delete job --all --ignore-not-found
kubectl apply -f k8s/

kubectl -n tienda wait --for=condition=complete job --all --timeout=240s
for s in auth catalog orders; do
  kubectl -n tienda rollout status deployment/$s-service --timeout=120s
done

kubectl -n tienda get pods
