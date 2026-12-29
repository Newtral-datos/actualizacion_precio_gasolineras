#!/usr/bin/env bash
# Actualización diaria completa, ejecutada en el VPS por el timer de systemd.
#
# Hace lo mismo que hacía el workflow de GitHub Actions:
#   1. Trae los últimos cambios del repositorio.
#   2. Ejecuta run.py: descarga del Ministerio, geometrías (data/), precio por
#      provincia (datos_mapa/) y evolución diaria (datos_grafico/).
#   3. Hace commit y push de datos_mapa/ y datos_grafico/ en main, porque los
#      gráficos de Datawrapper leen esos CSV por URL desde GitHub.
#   4. Convierte el MBTiles a PMTiles y publica el mapa en la rama gh-pages, que
#      es desde donde GitHub Pages lo sirve (igual que antes; lo único que cambia
#      es que ahora los ficheros los sube el VPS y no Actions).
#   5. Republica los gráficos de Datawrapper para reiniciar el plazo de 30 días.
#
# Los logs van a journalctl: journalctl -u gasolineras.service
set -euo pipefail

BASE="/opt/gasolineras"
REPO="$BASE/repo"
VENV="$BASE/venv"
WEB="/var/www/mapa"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

cd "$REPO"

# ---------- 1. Código al día ----------
# --autostash por si algún archivo generado quedó modificado en el árbol de trabajo.
log "Actualizando el repositorio…"
git pull --rebase --autostash origin main

# ---------- 2. Datos ----------
log "Ejecutando run.py…"
"$VENV/bin/python" run.py

# ---------- 3. Commit de los datos que lee Datawrapper ----------
# Si el Ministerio no ha cambiado nada, no hay nada que commitear y seguimos.
log "Publicando datos_mapa/ y datos_grafico/ en main…"
git add datos_mapa datos_grafico
if git diff --cached --quiet; then
  log "  Sin cambios en los datos, no se hace commit."
else
  git commit -m "Datos actualizados $(date -u +%Y-%m-%d)"
  git push origin main
  log "  Commit y push hechos."
fi

# ---------- 4. Mapa de estaciones ----------
log "Convirtiendo MBTiles a PMTiles…"
# En /var/lib y no en /tmp: con PrivateTmp el /tmp del servicio va en memoria, y el
# .pmtiles pesa varios MB.
SITIO="$(mktemp -d /var/lib/gasolineras/sitio.XXXXXX)"
trap 'rm -rf "$SITIO"' EXIT
pmtiles convert data/estaciones.mbtiles "$SITIO/estaciones.pmtiles"
install -m 644 data/stats.json "$SITIO/stats.json"
install -m 644 index.html styles.css app.js "$SITIO/"

# ---------- 4b. Publicación en gh-pages ----------
# El mapa se sigue sirviendo desde GitHub Pages, que da el HTTPS y la URL hechos.
# Lo único que cambia respecto a GitHub Actions es quién sube los ficheros.
#
# Se publica como rama huérfana de un solo commit, igual que hacía el workflow con
# force_orphan: true. Es importante: el .pmtiles pesa varios MB y se regenera a
# diario, así que conservar la historia haría crecer el repositorio sin límite.
# Por eso se construye un repositorio nuevo en un temporal y se fuerza el push,
# en vez de tocar las ramas del repositorio de trabajo.
log "Publicando el mapa en gh-pages…"
ORIGIN="$(git remote get-url origin)"
git -C "$SITIO" init -q
git -C "$SITIO" checkout -q -b gh-pages
git -C "$SITIO" add -A
git -C "$SITIO" -c user.name="vps-gasolineras" -c user.email="datos@newtral.es" \
  commit -q -m "Mapa actualizado $(date -u +%Y-%m-%d)"
git -C "$SITIO" push -q --force "$ORIGIN" gh-pages
log "  Publicado."

# Copia local, solo si se ha montado Nginx en el VPS (ver deploy/README.md). No es
# necesaria mientras el mapa se sirva desde GitHub Pages, pero deja el servidor
# listo para el día que haya dominio propio.
if [ -d "$WEB" ]; then
  log "Copiando también a $WEB…"
  install -m 644 "$SITIO"/* "$WEB/"
  install -d -m 755 "$WEB/datos"
  install -m 644 datos_mapa/*.csv datos_mapa/*.json \
                 datos_grafico/*.csv datos_grafico/*.json "$WEB/datos/"
fi

# run.py deja un .xlsx por día en data/; conservamos solo los 7 últimos.
# -L porque data/ es un enlace a /var/lib/gasolineras/data y find, por defecto, no
# entra en los enlaces simbólicos que recibe como punto de partida.
find -L data -name 'estaciones_carburantes_*.xlsx' -type f -printf '%T@ %p\n' \
  | sort -rn | tail -n +8 | cut -d' ' -f2- | xargs -r rm -f

# ---------- 5. Datawrapper ----------
# El token se inyecta desde /etc/default/gasolineras (ver deploy/README.md).
if [ -n "${DATAWRAPPER_TOKEN_GASOLINERAS:-}" ]; then
  log "Republicando los gráficos de Datawrapper…"
  "$VENV/bin/python" publicar_datawrapper.py
else
  log "AVISO: no hay DATAWRAPPER_TOKEN_GASOLINERAS, los gráficos no se republican."
fi

log "Listo."
