# Kubo

Mini tienda en línea construida como **tres microservicios Laravel** (auth, catalog y orders), desplegados en **Kubernetes** con **Istio** como malla de servicios. El proyecto demuestra una arquitectura tolerante a fallas: réplicas, timeouts, errores controlados, mTLS, observabilidad, CI/CD y experimentos de ingeniería del caos.

- **Arquitectura detallada:** [`docs/arquitectura.md`](docs/arquitectura.md)
- **Presentación:** [`docs/presentacion.pptx`](docs/presentacion.pptx)

**Equipo:** Luis Arturo Perez Cabrera y Brian Antonio Gaytan Salazar
**Materia:** Computación tolerante a fallas · Profesor: Michel Emanuel Lopez Franco · Universidad de Guadalajara, CUCEI

---

## Contenido

1. [Requisitos](#1-requisitos)
2. [Preparar el proyecto](#2-preparar-el-proyecto)
3. [Opción A: probar con Docker Compose](#3-opción-a-probar-con-docker-compose)
4. [Opción B: desplegar en Kubernetes](#4-opción-b-desplegar-en-kubernetes)
5. [Usar la API](#5-usar-la-api)
6. [Observabilidad con Kiali](#6-observabilidad-con-kiali)
7. [Experimentos de ingeniería del caos](#7-experimentos-de-ingeniería-del-caos)
8. [CI/CD](#8-cicd)
9. [Solución de problemas](#9-solución-de-problemas)
10. [Limpiar todo](#10-limpiar-todo)

---

## 1. Requisitos

El proyecto se probó en **Windows con WSL2 (Ubuntu)** y **Docker Desktop**.

| Herramienta | Versión probada | Notas |
|---|---|---|
| Docker Desktop | 4.x con backend WSL2 | Con la integración de WSL activada para tu distro de Ubuntu |
| Kubernetes de Docker Desktop | Modo **kind**, v1.36 | Ver la sección siguiente |
| kubectl | El que instala Docker Desktop | No hace falta instalar otro |
| istioctl | 1.30.3 | Se instala en el paso 4.2 |
| git | Cualquiera reciente | |

**Recursos:** al menos 4 CPU y unos 8 GB de RAM asignados a WSL. Todo el sistema (servicios, bases de datos, Istio, Prometheus y Kiali) usa alrededor de 4 GB.

> No necesitas PHP ni Composer instalados en tu máquina: todo se construye dentro de contenedores.

### Activar Kubernetes en Docker Desktop

1. En *Settings → General*, confirma que esté activado **Use containerd for pulling and storing images** (requisito de kind).
2. En *Settings → Kubernetes*, activa **Enable Kubernetes** y elige el método **kind** con 1 nodo.
3. Espera a que el clúster aparezca en **Running** y comprueba desde Ubuntu:

```bash
kubectl config current-context   # debe decir docker-desktop
kubectl get nodes                # desktop-control-plane en Ready
```

> Usa **kind** y no **kubeadm**: en WSL2, kubeadm puede quedarse en *Failed to start* por el error `cgroup ["kubepods"] has some missing controllers: cpuset`. Ver [Solución de problemas](#9-solución-de-problemas).

---

## 2. Preparar el proyecto

Trabaja dentro del sistema de archivos de WSL (por ejemplo `~/`), no en `/mnt/c/`: es más rápido y evita problemas de permisos.

```bash
git clone https://github.com/<usuario>/Kubo.git
cd Kubo
./scripts/init-env.sh
```

`init-env.sh` crea un archivo `.env` en la raíz con una `APP_KEY` y una contraseña de base de datos aleatorias para cada servicio. Ese archivo **no se sube a Git**; `.env.example` documenta las variables.

Construye las tres imágenes:

```bash
docker compose build
```

La primera vez tarda unos minutos, porque compila la extensión de Postgres para PHP.

### Estructura del repositorio

```
Kubo/
├── services/
│   ├── auth-service/        Laravel: usuarios y tokens (Sanctum)
│   ├── catalog-service/     Laravel: productos y stock
│   └── orders-service/      Laravel: pedidos
├── k8s/                     Manifiestos de Kubernetes
├── istio/                   Configuración de instalación de Istio
├── chaos/                   Experimentos de ingeniería del caos
├── scripts/                 Scripts de despliegue y prueba
├── docs/                    Arquitectura y presentación
├── .github/workflows/ci.yml Pipeline de CI/CD
└── docker-compose.yml       Entorno local con Docker Compose
```

---

## 3. Opción A: probar con Docker Compose

Es la forma más rápida de ver los tres servicios funcionando juntos, sin Kubernetes.

```bash
docker compose up -d
sleep 30
docker compose ps
```

Deben aparecer seis contenedores en estado `healthy`: tres servicios y tres bases de datos Postgres. Las migraciones corren solas al arrancar. Siembra el catálogo (se puede repetir sin duplicar productos):

```bash
docker compose exec -u www-data catalog-service php artisan db:seed --force
```

Los servicios quedan publicados en:

| Servicio | URL |
|---|---|
| auth-service | `http://localhost:8000` |
| catalog-service | `http://localhost:8001` |
| orders-service | `http://localhost:8002` |

Para probarlo, sigue la sección [Usar la API](#5-usar-la-api) usando el puerto de cada servicio en lugar del gateway.

Para detenerlo (los datos se conservan en los volúmenes):

```bash
docker compose down
```

> Compose y Kubernetes usan los mismos puertos para probar. Detén Compose antes de pasar a la opción B.

---

## 4. Opción B: desplegar en Kubernetes

### 4.1 Cargar las imágenes en el nodo

El nodo de kind no ve automáticamente las imágenes construidas en tu máquina. Impórtalas:

```bash
./scripts/k8s-load-images.sh
```

Debe terminar listando `docker.io/tienda/auth-service`, `catalog-service` y `orders-service` con la etiqueta `dev`.

> Repite este paso cada vez que reconstruyas una imagen, y después reinicia el Deployment correspondiente con `kubectl -n tienda rollout restart deployment/<servicio>`.

### 4.2 Instalar istioctl

```bash
mkdir -p ~/tools && cd ~/tools
curl -L https://istio.io/downloadIstio | ISTIO_VERSION=1.30.3 sh -
echo 'export PATH=$HOME/tools/istio-1.30.3/bin:$PATH' >> ~/.bashrc
export PATH=$HOME/tools/istio-1.30.3/bin:$PATH
istioctl version --remote=false
cd -
```

### 4.3 Instalar metrics-server e Istio

```bash
./scripts/k8s-metrics-server.sh
./scripts/k8s-istio.sh
```

- `k8s-metrics-server.sh` instala metrics-server (necesario para el autoescalado) si no existe.
- `k8s-istio.sh` instala los CRDs de Gateway API v1.5 si hacen falta e instala Istio en modo sidecar con el perfil `minimal`.

Comprueba:

```bash
kubectl top nodes                       # muestra CPU y memoria del nodo
kubectl -n istio-system get pods        # istiod en Running
kubectl get gatewayclass                # aparece la clase istio
```

### 4.4 Desplegar la aplicación

```bash
./scripts/k8s-up.sh
```

El script:

1. Crea el namespace `tienda` (con inyección de sidecars de Istio).
2. Crea los Secrets a partir de tu `.env`.
3. Aplica todos los manifiestos de `k8s/`: bases de datos, servicios, Jobs de migración, autoescaladores, Gateway y mTLS en modo STRICT.
4. Espera a que terminen las migraciones y a que los servicios estén listos.

La primera vez tarda uno o dos minutos. Al final deben verse:

- Tres bases (`*-db-0`) en `1/1 Running`.
- Seis réplicas de servicios en `2/2 Running` (la aplicación y su proxy de Istio).
- Tres Jobs de migración en `Completed`. Es normal que muestren algunos reinicios: reintentan hasta que su base está lista.
- El pod del gateway (`tienda-gateway-istio-...`) en `Running`.

### 4.5 Instalar Prometheus y Kiali

```bash
ISTIO_DIR=$HOME/tools/istio-1.30.3
kubectl apply -f $ISTIO_DIR/samples/addons/prometheus.yaml
kubectl apply -f $ISTIO_DIR/samples/addons/kiali.yaml
kubectl -n istio-system rollout status deployment/prometheus --timeout=360s
kubectl -n istio-system rollout status deployment/kiali --timeout=360s
```

> La primera vez puede tardar unos 5 minutos por la descarga de la imagen de Prometheus. Grafana no se instala: Kiali mostrará un aviso de que no lo encuentra, y es esperado.

### 4.6 Verificar el despliegue

```bash
./scripts/smoke-test.sh
```

Recorre la aplicación de punta a punta a través del gateway. Debe terminar con ocho líneas `OK` y `Prueba de humo superada`:

```
OK    register 201
OK    login 200 con token
OK    products sin token 401
OK    products 200 con 5 productos
OK    orders 201 total 699.00
OK    orders producto inexistente 404
OK    /api/health no expuesto (404)
OK    mTLS rechaza tráfico sin sidecar
Prueba de humo superada
```

---

## 5. Usar la API

En Kubernetes, todo entra por el gateway. Ábrelo en una terminal:

```bash
kubectl -n tienda port-forward svc/tienda-gateway-istio 8080:80
```

En otra terminal:

```bash
H='-H Accept:application/json -H Content-Type:application/json'

# Registro
curl -s -X POST localhost:8080/api/register $H \
  -d '{"name":"Anton","email":"anton@test.com","password":"secret123","password_confirmation":"secret123"}'

# Login: guarda el token en una variable
TOKEN=$(curl -s -X POST localhost:8080/api/login $H \
  -d '{"email":"anton@test.com","password":"secret123"}' | sed -E 's/.*"token":"([^"]+)".*/\1/')

# Productos
curl -s localhost:8080/api/products $H -H "Authorization: Bearer $TOKEN"

# Crear un pedido
curl -s -X POST localhost:8080/api/orders $H -H "Authorization: Bearer $TOKEN" \
  -d '{"product_id":2,"quantity":2}'

# Ver mis pedidos
curl -s localhost:8080/api/orders $H -H "Authorization: Bearer $TOKEN"
```

Envía siempre el header `Accept: application/json`: sin él, Laravel responde con una redirección en lugar de un `401`.

### Endpoints

| Servicio | Método y ruta | Descripción |
|---|---|---|
| auth | `POST /api/register` | Crea un usuario y devuelve un token |
| auth | `POST /api/login` | Devuelve un token |
| auth | `POST /api/logout` | Revoca el token actual |
| auth | `GET /api/user` | Datos del usuario del token |
| catalog | `GET /api/products` | Lista de productos |
| catalog | `GET /api/products/{id}` | Un producto |
| orders | `POST /api/orders` | Crea un pedido (`product_id`, `quantity`) |
| orders | `GET /api/orders` | Pedidos del usuario |

### Códigos de respuesta

| Situación | Código |
|---|---|
| Sin token, o token inválido o revocado | `401` |
| Producto inexistente | `404` |
| Datos inválidos o stock insuficiente | `422` |
| auth-service caído o lento | `503` "Servicio de autenticación no disponible" |
| catalog-service caído o lento | `503` "Catálogo no disponible" |

Los endpoints `/api/health` y `/api/ready` existen en los tres servicios, pero solo los usa Kubernetes y no se exponen en el gateway.

---

## 6. Observabilidad con Kiali

```bash
kubectl -n istio-system port-forward svc/kiali 20001:20001
```

Abre `http://localhost:20001` y ve a **Traffic Graph**, namespace `tienda`, rango **Last 1m**. Activa **Display → Security** para ver los candados de mTLS.

Kiali solo dibuja tráfico reciente, así que genera algunas peticiones mientras lo miras (por ejemplo, repitiendo los comandos de la sección anterior o con `chaos/measure.sh 60 orders`).

Si el túnel se cae, ábrelo en un bucle que lo reabre solo:

```bash
while true; do kubectl -n istio-system port-forward svc/kiali 20001:20001; sleep 1; done
```

---

## 7. Experimentos de ingeniería del caos

Cada experimento inyecta un fallo mientras manda pedidos por el gateway, muestra cuántos salieron bien, los mensajes de error y una línea de tiempo cada 5 segundos, y **al terminar deja el sistema como estaba**.

| Script | Fallo inyectado | Qué demuestra |
|---|---|---|
| `chaos/01-pod-kill.sh` | Borra una réplica de catalog de golpe | Réplicas y autorreparación: 0 errores |
| `chaos/02-service-down.sh` | Escala catalog a 0 durante 20 s | `503` controlado y rápido, recuperación sola |
| `chaos/03-latency.sh` | Istio retrasa 5 s las llamadas a catalog | El timeout de orders corta a los 3 s |
| `chaos/04-bad-replica.sh` | Una réplica de catalog responde `500` | Reintentos de Istio: de ~50 % de errores a 0 % |
| `chaos/05-auth-down.sh` | Apaga auth durante 20 s, sin y con caché | Caché de validación: de 100 % de errores a 0 % |
| `chaos/06-db-down.sh` | Apaga la base de catalog durante 25 s | Readiness saca los pods sin reiniciarlos |

Medir el estado estable antes de empezar:

```bash
chaos/measure.sh 20 orders
```

Ejecutar un experimento:

```bash
chaos/01-pod-kill.sh
```

Si un experimento se interrumpe (por ejemplo, con `Ctrl+C` o porque se cerró Docker Desktop), restaura el estado inicial:

```bash
chaos/reset.sh
```

Recomendaciones:

- Corre un experimento a la vez.
- Antes de cada uno, `kubectl -n tienda get virtualservice` debe decir `No resources found`.
- El experimento 5 tarda 3 o 4 minutos porque reinicia catalog y orders para activar y desactivar la caché.

---

## 8. CI/CD

Cada pull request ejecuta en GitHub Actions (`.github/workflows/ci.yml`):

1. **Tests:** 28 pruebas de feature (auth 9, catalog 8, orders 11) con SQLite en memoria y las llamadas entre servicios simuladas.
2. **Imágenes:** construye la imagen de cada servicio. En `main` las publica en GHCR como `ghcr.io/<usuario>/tienda-<servicio>`, con las etiquetas `sha-<commit>` y `latest`.
3. **E2E en kind:** crea un clúster desechable, instala Istio, despliega todo y ejecuta `scripts/smoke-test.sh`.

La rama `main` está protegida: un cambio solo se integra si los tres pasos terminan en verde.

Para correr los tests de un servicio en tu máquina:

```bash
cd services/auth-service
docker run --rm -u $(id -u):$(id -g) -e DB_CONNECTION=sqlite -e DB_DATABASE=:memory: \
  -v "$PWD":/app -w /app composer:2 php artisan test
```

---

## 9. Solución de problemas

**Kubernetes se queda en *Failed to start* con kubeadm.**
En WSL2 el kubelet puede fallar con `cgroup ["kubepods"] has some missing controllers: cpuset`. Cambia a **kind** en *Settings → Kubernetes*, pulsa **Reset cluster** y espera a que aparezca **Running**.

**`kubectl: command not found` en Ubuntu.**
El `kubectl` lo pone Docker Desktop. Abre Docker Desktop, revisa en *Settings → Resources → WSL Integration* que tu distro esté activada y abre una terminal nueva. No lo instales con `snap`.

**Pods de servicios en `ErrImagePull` o `ImagePullBackOff`.**
El nodo no tiene las imágenes locales. Ejecuta `./scripts/k8s-load-images.sh` y `kubectl -n tienda rollout restart deployment`.

**Un pod de servicio en `CreateContainerConfigError`.**
Falta un Secret. Ejecuta `./scripts/k8s-secrets.sh` y revisa `kubectl -n tienda describe pod <nombre>`.

**`k8s-up.sh` se detiene esperando los Jobs.**
Revisa `kubectl -n tienda logs job/auth-migrate`. Si la base aún no estaba lista, el Job reintenta solo; si se agotó el tiempo, vuelve a ejecutar `./scripts/k8s-up.sh`.

**Pods de servicios en `1/1` en lugar de `2/2`.**
No recibieron el sidecar de Istio. Comprueba la etiqueta con `kubectl get ns tienda --show-labels` (debe tener `istio-injection=enabled`) y reinicia con `kubectl -n tienda rollout restart deployment`.

**`Unable to listen on port ...: address already in use`.**
Quedó un `port-forward` abierto. Revisa con `pgrep -fa "kubectl.*port-forward"` y ciérralos con `pkill -f "kubectl.*port-forward"`.

**La prueba de humo falla en `orders` con `503` "Catálogo no disponible", pero `products` funciona.**
Quedó un fallo de un experimento interrumpido. Ejecuta `chaos/reset.sh`.

**`password authentication failed` en Docker Compose.**
Postgres solo lee la contraseña al crear el volumen. Si cambiaste el `.env` después, borra los volúmenes con `docker compose down -v` y vuelve a levantar.

**Reinicios de pods sin motivo aparente.**
Si la laptop se queda sin recursos unos segundos, las probes pueden fallar por timeout. Cierra aplicaciones pesadas y revisa la carga con `uptime`.

---

## 10. Limpiar todo

Quitar la aplicación de Kubernetes (borra también los datos de las bases):

```bash
kubectl delete namespace tienda
```

Quitar Prometheus, Kiali e Istio:

```bash
ISTIO_DIR=$HOME/tools/istio-1.30.3
kubectl delete -f $ISTIO_DIR/samples/addons/kiali.yaml -f $ISTIO_DIR/samples/addons/prometheus.yaml
istioctl uninstall --purge -y
kubectl delete namespace istio-system
```

Quitar el entorno de Docker Compose y sus volúmenes:

```bash
docker compose down -v
```

> metrics-server y los CRDs de Gateway API son de todo el clúster y pueden usarlos otros proyectos, por eso no se incluyen aquí.
