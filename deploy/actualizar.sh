#!/usr/bin/env bash
# Actualización diaria completa, ejecutada en el VPS por el timer de systemd.
#
# Hace lo mismo que hacía el workflow de GitHub Actions:
#   1. Trae los últimos cambios del repositorio.
#   2. Ejecuta run.py: descarga del Ministerio, geometrías (data/), precio por
#      provincia (datos_mapa/) y evolución diaria (datos_grafico/).
#   3. Hace commit y push de datos_mapa/ y datos_grafico/ en main, porque los
#      gráficos de Datawrapper leen esos CSV por URL desde GitHub.
#   4. Convierte el MBTiles a PMTiles y publica el sitio en el directorio web.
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
# El PMTiles se genera en un temporal y se mueve al final: mv dentro del mismo
# sistema de archivos es atómico, así que nadie llega a descargar un archivo a medias.
log "Convirtiendo MBTiles a PMTiles…"
TMP_PMTILES="$WEB/.estaciones.pmtiles.tmp"
rm -f "$TMP_PMTILES"
pmtiles convert data/estaciones.mbtiles "$TMP_PMTILES"
mv -f "$TMP_PMTILES" "$WEB/estaciones.pmtiles"

log "Copiando el frontend y stats.json…"
install -m 644 data/stats.json "$WEB/stats.json"
install -m 644 index.html styles.css app.js "$WEB/"

# Los CSV y los metadatos que leen los gráficos de Datawrapper. Se publican aquí
# para que puedan dejar de descargarlos de raw.githubusercontent.com.
log "Publicando los datos de Datawrapper en $WEB/datos/…"
install -d -m 755 "$WEB/datos"
install -m 644 datos_mapa/*.csv datos_mapa/*.json \
               datos_grafico/*.csv datos_grafico/*.json "$WEB/datos/"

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
