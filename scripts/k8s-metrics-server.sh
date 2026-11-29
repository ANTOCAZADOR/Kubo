#!/usr/bin/env bash
set -e

VERSION=v0.8.0

if kubectl -n kube-system get deployment metrics-server >/dev/null 2>&1; then
  echo "metrics-server ya existe, no se instala de nuevo"
else
  kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/$VERSION/components.yaml
fi

# kind usa certificados autofirmados en el kubelet: solo para desarrollo local
if ! kubectl -n kube-system get deployment metrics-server \
     -o jsonpath='{.spec.template.spec.containers[0].args}' | grep -q kubelet-insecure-tls; then
  kubectl -n kube-system patch deployment metrics-server --type=json \
    -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
fi

kubectl -n kube-system rollout status deployment/metrics-server --timeout=120s
