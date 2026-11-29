#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

PORT="${PORT:-18080}"
BASE="http://localhost:$PORT"
BODY=$(mktemp)

ok()    { echo "OK    $1"; }
fallo() { echo "FALLO $1"; echo "Respuesta: $(cat "$BODY")"; exit 1; }
code()  { curl -s -o "$BODY" -w "%{http_code}" -H "Accept: application/json" -H "Content-Type: application/json" "$@"; }

kubectl -n tienda wait --for=condition=Programmed gateway/tienda-gateway --timeout=180s
kubectl -n tienda rollout status deployment/tienda-gateway-istio --timeout=180s

kubectl -n tienda port-forward svc/tienda-gateway-istio "$PORT:80" >/dev/null 2>&1 &
PF=$!
trap 'kill $PF 2>/dev/null || true; kubectl delete namespace smoke-legacy --ignore-not-found --wait=false >/dev/null 2>&1 || true' EXIT
for i in $(seq 1 30); do curl -s -o /dev/null "$BASE/" && break; sleep 1; done

# 1. Registro (con reintentos mientras el gateway termina de configurarse)
EMAIL="smoke-$(date +%s)@test.com"
for i in $(seq 1 20); do
  c=$(code -X POST "$BASE/api/register" -d "{\"name\":\"Smoke\",\"email\":\"$EMAIL\",\"password\":\"secret123\",\"password_confirmation\":\"secret123\"}")
  case "$c" in 000|502|503|504) sleep 3 ;; *) break ;; esac
done
[ "$c" = 201 ] && ok "register 201" || fallo "register devolvió $c"

# 2. Login
c=$(code -X POST "$BASE/api/login" -d "{\"email\":\"$EMAIL\",\"password\":\"secret123\",\"password_confirmation\":\"secret123\"}")
[ "$c" = 200 ] || fallo "login devolvió $c"
TOKEN=$(sed -E 's/.*"token":"([^"]+)".*/\1/' "$BODY")
[ "${#TOKEN}" -gt 20 ] && ok "login 200 con token" || fallo "token vacío"

# 3. Sin token
c=$(code "$BASE/api/products")
[ "$c" = 401 ] && ok "products sin token 401" || fallo "products sin token devolvió $c"

# 4. Productos (catalog valida contra auth)
c=$(code "$BASE/api/products" -H "Authorization: Bearer $TOKEN")
n=$(grep -o '"stock"' "$BODY" | wc -l)
[ "$c" = 200 ] && [ "$n" -ge 5 ] && ok "products 200 con $n productos" || fallo "products devolvió $c con $n productos"

# 5. Pedido (orders -> catalog -> auth)
c=$(code -X POST "$BASE/api/orders" -H "Authorization: Bearer $TOKEN" -d '{"product_id":2,"quantity":2}')
[ "$c" = 201 ] && grep -q '"total":"699.00"' "$BODY" && ok "orders 201 total 699.00" || fallo "orders devolvió $c"

# 6. Producto inexistente
c=$(code -X POST "$BASE/api/orders" -H "Authorization: Bearer $TOKEN" -d '{"product_id":999,"quantity":1}')
[ "$c" = 404 ] && ok "orders producto inexistente 404" || fallo "producto inexistente devolvió $c"

# 7. Health no se expone por el gateway
c=$(code "$BASE/api/health")
[ "$c" = 404 ] && ok "/api/health no expuesto (404)" || fallo "/api/health devolvió $c"

# 8. mTLS STRICT: un pod sin sidecar es rechazado
kubectl create namespace smoke-legacy >/dev/null
kubectl -n smoke-legacy run plain --image=tienda/catalog-service:dev --image-pull-policy=IfNotPresent \
  --restart=Never --command -- sleep 300 >/dev/null
kubectl -n smoke-legacy wait --for=condition=Ready pod/plain --timeout=120s >/dev/null
r=$(kubectl -n smoke-legacy exec plain -- php -r '$c=stream_context_create(["http"=>["timeout"=>3]]); echo @file_get_contents("http://catalog-service.tienda.svc.cluster.local/api/health",false,$c)===false ? "RECHAZADO" : "ACEPTADO";')
[ "$r" = RECHAZADO ] && ok "mTLS rechaza tráfico sin sidecar" || fallo "un pod sin sidecar pudo llamar a catalog"

echo "Prueba de humo superada"
