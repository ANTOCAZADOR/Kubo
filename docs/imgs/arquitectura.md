# Arquitectura del sistema

Mini tienda en línea construida como **tres microservicios Laravel** independientes, desplegados en **Kubernetes** con **Istio** como malla de servicios. El objetivo del proyecto no es la lógica de negocio, sino demostrar una arquitectura de microservicios escalable, observable, segura y resiliente ante fallos.

## Visión general

```mermaid
flowchart LR
    C[Cliente] --> GW[Gateway<br/>Gateway API + Istio]

    subgraph K8S["Clúster Kubernetes · namespace tienda · mTLS STRICT"]
        GW -->|/api/register, /login, /logout, /user| AUTH[auth-service<br/>2–4 réplicas]
        GW -->|/api/products| CAT[catalog-service<br/>2–4 réplicas]
        GW -->|/api/orders| ORD[orders-service<br/>2–4 réplicas]

        CAT -->|valida token| AUTH
        ORD -->|valida token| AUTH
        ORD -->|consulta producto| CAT

        AUTH --> ADB[(auth-db<br/>Postgres)]
        CAT --> CDB[(catalog-db<br/>Postgres)]
        ORD --> ODB[(orders-db<br/>Postgres)]
    end

    K8S -. métricas .-> P[Prometheus] --> KI[Kiali]
```

Cada caja de servicio es una imagen Docker distinta, con su propio Deployment, su propio Service y su propia base de datos.

## Los servicios

| Servicio | Responsabilidad | Endpoints |
|---|---|---|
| **auth-service** | Usuarios, contraseñas y emisión de tokens (Laravel Sanctum). Es el único servicio que conoce las credenciales. | `POST /api/register`, `POST /api/login`, `POST /api/logout`, `GET /api/user` |
| **catalog-service** | Productos y stock. Solo lectura. | `GET /api/products`, `GET /api/products/{id}` |
| **orders-service** | Creación y consulta de pedidos. Cada usuario solo ve los suyos. | `POST /api/orders`, `GET /api/orders` |

Los tres exponen además `GET /api/health` (el proceso está vivo) y `GET /api/ready` (puede atender: su base de datos responde). Estos dos endpoints **no** se publican en el gateway; solo los usa Kubernetes.

## Comunicación entre servicios

La comunicación es **síncrona por APIs REST**. Los servicios se encuentran por nombre (`http://auth-service`, `http://catalog-service`), configurado mediante variables de entorno.

### Flujo de un pedido

```mermaid
sequenceDiagram
    participant C as Cliente
    participant G as Gateway
    participant O as orders-service
    participant A as auth-service
    participant K as catalog-service

    C->>G: POST /api/orders (Bearer token)
    G->>O: enruta por la ruta /api/orders
    O->>A: GET /api/user (¿token válido?)
    A-->>O: datos del usuario
    O->>K: GET /api/products/{id} (reenvía el token)
    K->>A: GET /api/user (¿token válido?)
    A-->>K: datos del usuario
    K-->>O: producto, precio y stock
    O->>O: valida stock y guarda el pedido en orders-db
    O-->>C: 201 Created
```

### Manejo de fallos

Cada llamada a otro servicio tiene **timeouts** (1 s para conectar, 3 s para responder) y cada falla se traduce a un código claro, nunca a un error 500 genérico:

| Situación | Respuesta al cliente |
|---|---|
| Sin token, o token inválido o revocado | `401` |
| Producto inexistente | `404` |
| Datos inválidos o stock insuficiente | `422` |
| auth-service caído o lento | `503` "Servicio de autenticación no disponible" |
| catalog-service caído o lento | `503` "Catálogo no disponible" |

La diferencia entre `401` y `503` es intencional: un token malo es culpa del cliente; un servicio caído es un fallo del sistema.

## Datos: una base de datos por servicio

Cada servicio tiene su **propia instancia de Postgres 16**, con su propio usuario y contraseña. Ningún servicio puede leer la base de otro: orders no tiene la tabla de productos y solo conoce el catálogo a través de su API.

- El pedido guarda una **copia** del nombre y precio del producto, para que los pedidos antiguos conserven lo que se pagó aunque el catálogo cambie.
- `user_id` en los pedidos no tiene llave foránea, porque los usuarios viven en otra base.
- Las bases corren como **StatefulSets** con volumen persistente, así que los datos sobreviven a reinicios.
- Las migraciones se ejecutan en **Jobs** de Kubernetes, no al arrancar cada réplica, para evitar que varias réplicas migren a la vez.

## Seguridad

| Capa | Mecanismo |
|---|---|
| Autenticación de usuarios | Tokens de **Laravel Sanctum** emitidos por auth-service. Catalog y orders los validan consultando a auth. |
| Cifrado entre servicios | **mTLS de Istio en modo STRICT** en el namespace `tienda`: todo el tráfico entre sidecars va cifrado y un pod sin sidecar es rechazado. |
| Superficie expuesta | El gateway solo publica las rutas de negocio; `/api/health` y `/api/ready` quedan internos. |
| Credenciales | Contraseñas de base de datos y `APP_KEY` en **Secrets** de Kubernetes, generados desde un `.env` que no se versiona. Las imágenes no contienen secretos. |

## Despliegue en Kubernetes

| Recurso | Uso |
|---|---|
| **Namespace** `tienda` | Aísla el proyecto; tiene la inyección de sidecars de Istio activada. |
| **Deployment** por servicio | 2 réplicas iniciales, actualización continua sin cortes (`maxUnavailable: 0`, `maxSurge: 1`, `preStop` de 5 s). |
| **Service** por servicio | Nombre estable (`auth-service`, etc.) en el puerto 80. |
| **StatefulSet** por base de datos | Postgres con volumen persistente de 1 Gi. Sin sidecar. |
| **Job** por servicio | Migraciones; el de catalog además siembra los productos. Sin sidecar. |
| **ConfigMap** común y por servicio | Configuración no sensible (URLs, nombre de la app, host de la base). |
| **Secret** por servicio | `APP_KEY` y contraseña de la base. |
| **HorizontalPodAutoscaler** | Escala de 2 a 4 réplicas cuando la CPU del contenedor supera el 60 % de lo solicitado. |
| **Gateway** y **HTTPRoute** | Entrada única al clúster con Gateway API, implementada por Istio. |
| **PeerAuthentication** | mTLS en modo STRICT. |

### Probes

| Probe | Endpoint | Si falla |
|---|---|---|
| Startup | `/api/health` | Da hasta 150 s para arrancar antes de vigilar el pod. |
| Readiness | `/api/ready` (verifica la base) | El pod sale del balanceo, **sin reiniciarse**. |
| Liveness | `/api/health` (no toca la base) | Se reinicia el contenedor. |

La liveness no consulta la base a propósito: si Postgres cae, los pods dejan de recibir tráfico pero no se reinician en cadena.

## Observabilidad

- **Istio en modo sidecar**: cada pod lleva un proxy que mide todas las peticiones y registra logs de acceso, sin cambiar el código.
- **Prometheus** recopila las métricas de los proxies.
- **Kiali** dibuja el grafo de tráfico en tiempo real, con tasa de éxito, errores y el estado del mTLS (candados).
- **metrics-server** alimenta los HPA con el uso de CPU.
- Los logs de las aplicaciones salen por `stderr`, visibles con `kubectl logs`.

## CI/CD

Cada pull request ejecuta en GitHub Actions:

1. **Tests**: 28 pruebas de feature (auth 9, catalog 8, orders 11), con las llamadas entre servicios simuladas.
2. **Imágenes**: construye la imagen de cada servicio; en `main` las publica en GHCR con las etiquetas `sha-<commit>` y `latest`.
3. **E2E en kind**: crea un clúster efímero, instala Istio, despliega todo y ejecuta una prueba de humo a través del gateway, incluida la verificación del mTLS.

La rama `main` está protegida: solo se integra un cambio si los tres pasos terminan en verde.

## Escalabilidad y resiliencia

- **Escalado horizontal** automático con HPA; cada servicio escala por separado.
- **Sin punto único de fallo** en los servicios: siempre hay al menos 2 réplicas.
- **Autorreparación**: Kubernetes recrea pods eliminados y reinicia contenedores que dejan de responder.
- **Degradación controlada**: si una dependencia cae, los demás servicios responden `503` en vez de colgarse.
- **Actualizaciones sin cortes** gracias a la estrategia de despliegue y al `preStop`.

## Limitaciones conocidas

- El pedido verifica el stock pero **no lo descuenta**; dos pedidos simultáneos podrían superar el stock real.
- Cada petición protegida consulta a auth-service: añade latencia y lo convierte en una dependencia crítica.
- La conexión de cada servicio con su Postgres va **sin cifrar**, porque las bases no están en la malla. En producción se activaría SSL en Postgres.
- Los Secrets de Kubernetes solo están codificados en base64, no cifrados.
- No hay autorización entre servicios (`AuthorizationPolicy`): mTLS da cifrado e identidad, pero cualquier servicio de la malla puede llamar a cualquier otro.
- Prometheus y Kiali son los addons de demostración de Istio: sin persistencia ni alta disponibilidad. Grafana no se instala.
- metrics-server usa `--kubelet-insecure-tls`, aceptable solo en un clúster local.

## Tecnologías

| Componente | Tecnología |
|---|---|
| Servicios | PHP 8.4, Laravel, Apache |
| Base de datos | PostgreSQL 16 |
| Contenedores | Docker (build en dos etapas) |
| Orquestación | Kubernetes con kind (Docker Desktop en local) |
| Malla de servicios | Istio 1.30 en modo sidecar |
| Entrada | Gateway API |
| Observabilidad | Prometheus, Kiali, metrics-server |
| CI/CD | GitHub Actions y GitHub Container Registry |