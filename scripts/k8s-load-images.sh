#!/usr/bin/env bash
set -e
NODE=desktop-control-plane

for s in auth catalog orders; do
  echo "Importando tienda/$s-service:dev ..."
  docker save --platform linux/amd64 tienda/$s-service:dev \
    | docker exec -i $NODE ctr -n k8s.io images import -
done

docker exec $NODE crictl images | grep tienda
