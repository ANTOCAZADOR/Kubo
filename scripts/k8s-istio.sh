#!/usr/bin/env bash
set -e
cd "$(dirname "$0")/.."

command -v istioctl >/dev/null || { echo "Falta istioctl (ver README)"; exit 1; }

CUR=$(kubectl get crd gateways.gateway.networking.k8s.io \
  -o jsonpath='{.metadata.annotations.gateway\.networking\.k8s\.io/bundle-version}' 2>/dev/null || true)
case "$CUR" in
  v1.5.*) echo "CRDs de Gateway API $CUR ya instalados" ;;
  *) kubectl apply -k "github.com/kubernetes-sigs/gateway-api/config/crd?ref=v1.5.1" ;;
esac

istioctl install -f istio/istio-operator.yaml -y
kubectl -n istio-system rollout status deployment/istiod --timeout=180s
