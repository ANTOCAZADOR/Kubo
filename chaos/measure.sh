#!/usr/bin/env bash
# Uso: chaos/measure.sh <segundos> <orders|products> [archivo_resultados]
set -euo pipefail
cd "$(dirname "$0")/.."

DUR="${1:-30}"
TARGET="${2:-orders}"
OUT="${3:-$(mktemp)}"
PORT="${PORT:-18081}"
BASE="http://localhost:$PORT"
BODYF=$(mktemp)
ERRF=$(mktemp)
H=(-H "Accept: application/json" -H "Content-Type: application/json")

kubectl -n tienda port-forward svc/tienda-gateway-istio "$PORT:80" >/dev/null 2>&1 &
PF=$!
trap 'kill $PF 2>/dev/null || true; rm -f "$BODYF" "$ERRF"' EXIT
for i in $(seq 1 30); do curl -s -o /dev/null "$BASE/" && break; sleep 1; done

curl -s -o /dev/null "${H[@]}" -X POST "$BASE/api/register" \
  -d '{"name":"Chaos","email":"chaos@test.com","password":"secret123","password_confirmation":"secret123"}' || true
TOKEN=$(curl -s "${H[@]}" -X POST "$BASE/api/login" \
  -d '{"email":"chaos@test.com","password":"secret123"}' | sed -E 's/.*"token":"([^"]+)".*/\1/')
[ "${#TOKEN}" -gt 20 ] || { echo "No se pudo obtener un token"; exit 1; }

: > "$OUT"
START=$(date +%s)
while [ $(( $(date +%s) - START )) -lt "$DUR" ]; do
  T=$(( $(date +%s) - START ))
  : > "$BODYF"
  if [ "$TARGET" = products ]; then
    R=$(curl -s -o "$BODYF" -w "%{http_code} %{time_total}" --max-time 10 "${H[@]}" \
      -H "Authorization: Bearer $TOKEN" "$BASE/api/products" || true)
  else
    R=$(curl -s -o "$BODYF" -w "%{http_code} %{time_total}" --max-time 10 "${H[@]}" \
      -H "Authorization: Bearer $TOKEN" -X POST "$BASE/api/orders" -d '{"product_id":2,"quantity":1}' || true)
  fi
  R="${R:-000 10}"
  echo "$T $R" >> "$OUT"
  CODE="${R%% *}"
  if [[ ! "$CODE" =~ ^2 ]]; then
    echo "HTTP $CODE $(head -c 200 "$BODYF")" >> "$ERRF"
  fi
  sleep 0.2
done

echo
echo "Resumen ($TARGET, ${DUR}s):"
awk '{n++; c[$2]++; s+=$3; if ($3>m) m=$3}
     END {printf "  peticiones: %d\n", n
          for (k in c) printf "  HTTP %s: %d\n", k, c[k]
          printf "  latencia media: %.3f s   máxima: %.3f s\n", s/n, m}' "$OUT"
if [ -s "$ERRF" ]; then
  echo "  respuestas de error:"
  sort "$ERRF" | uniq -c | sort -rn | sed 's/^/   /'
fi
echo "Línea de tiempo (cada 5 s):"
awk '{b=int($1/5)*5; tot[b]++; if ($2>=200 && $2<300) ok[b]++}
     END {for (b in tot) printf "  %3d-%3d s   %3d ok   %3d error\n", b, b+4, ok[b]+0, tot[b]-ok[b]}' "$OUT" | sort -n
