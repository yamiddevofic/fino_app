# Fino en el navegador: fino.yamid.dev

La versión web se sirve con nginx y se publica con Cloudflare Tunnel
(`cloudflared`): no hay que abrir puertos en el router ni tener IP fija.
Corre en cualquier equipo con Docker que esté encendido (un computador, un
mini PC o un servidor).

## Requisitos

- El dominio `yamid.dev` gestionado en Cloudflare (sus DNS en Cloudflare).
- Docker con Docker Compose.

## 1. Crear el túnel en Cloudflare

1. Cloudflare → **Zero Trust** → **Networks** → **Tunnels** → **Create a tunnel**.
2. Tipo **Cloudflared**, nombre `fino`.
3. En la pantalla de instalación elige **Docker** y copia solo el token (el
   texto largo después de `--token`).
4. En **Public hostnames** agrega:
   - Subdomain: `fino` · Domain: `yamid.dev`
   - Service: `HTTP` · URL: `web:80`

## 2. Arrancar el servicio

```bash
cd deploy
cp .env.example .env    # pega el token en CLOUDFLARE_TUNNEL_TOKEN
docker compose up -d --build
```

La primera compilación tarda unos minutos. Después abre
https://fino.yamid.dev.

## Actualizar a una versión nueva

```bash
git pull
docker compose up -d --build
```

## 3. Supabase

En Supabase → **Authentication** → **URL Configuration** pon
`https://fino.yamid.dev` como **Site URL**, para que el enlace de
confirmación de cuenta abra Fino en vez de `localhost`.

## Notas

- El archivo `.env` tiene el token del túnel: no lo subas al repositorio
  (está en `.gitignore`).
- `web` no publica puertos; solo `cloudflared` llega a él por la red
  interna de Docker.
- Para probar sin túnel: `docker compose build web` y
  `docker run --rm -p 8080:80 deploy-web`, luego http://localhost:8080.
