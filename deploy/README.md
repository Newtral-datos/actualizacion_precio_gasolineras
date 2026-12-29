# Despliegue en un VPS

Guía para montar en un VPS todo lo que antes hacía GitHub Actions: la descarga diaria
del Ministerio, el commit de los CSV que lee Datawrapper y la publicación del mapa de
estaciones.

**Lo que cambia es quién ejecuta, no dónde se publica.** El mapa se sigue sirviendo
desde GitHub Pages, que da la URL y el HTTPS hechos, y los gráficos de Datawrapper
siguen leyendo los CSV desde `main`. GitHub deja de *ejecutar* (Actions apagado) y pasa
a ser solo el sitio donde el VPS deja los ficheros.

Pensada para **Ubuntu 22.04 / 24.04 o Debian 12**. Todos los comandos se ejecutan
conectado por SSH al VPS.

## Resumen de la arquitectura

```
                  systemd timer (07:00 Madrid)
                             │
                             ▼
              /opt/gasolineras/repo/deploy/actualizar.sh
                             │
        ┌────────────────────┼────────────────────┐
        ▼                    ▼                    ▼
    run.py             git push main      pmtiles convert
 (API Ministerio)   (datos_mapa/ y        + push a gh-pages
                     datos_grafico/)       (rama huérfana)
                             │                    │
                             ▼                    ▼
                      Datawrapper lee       GitHub Pages
                      los CSV por URL     (mapa de estaciones)
```

Nginx y `/var/www/mapa` son **opcionales** (paso 7): no hacen falta mientras el mapa se
sirva desde GitHub Pages. Están en la guía porque dejan el servidor listo para el día que
haya dominio propio, y porque el script copia ahí también si la carpeta existe.

Piezas de este directorio:

| Archivo | Destino en el VPS |
|---|---|
| `actualizar.sh` | Se ejecuta desde el propio repositorio |
| `gasolineras.service` | `/etc/systemd/system/gasolineras.service` |
| `gasolineras.timer` | `/etc/systemd/system/gasolineras.timer` |
| `nginx-mapa.conf` | `/etc/nginx/sites-available/mapa` |

Rutas que se crean, siguiendo la convención de Debian (el FHS): la aplicación en `/opt`,
los datos que cambian en `/var`, la configuración en `/etc`.

| Ruta | Qué es | Por qué ahí |
|---|---|---|
| `/opt/gasolineras/repo` | El repositorio | `/opt` es para una aplicación de terceros autocontenida |
| `/opt/gasolineras/venv` | El entorno virtual de Python | Parte de la misma aplicación |
| `/var/lib/gasolineras/data` | Descargas del Ministerio, MBTiles, `stats.json` | Datos variables y regenerables. `data/` dentro del repositorio es un enlace a esta carpeta |
| `/var/www/mapa` | Lo que sirve Nginx | Donde los paquetes de Nginx y Apache esperan encontrar las webs |
| `/etc/default/gasolineras` | El token de Datawrapper | Donde Debian guarda las variables de entorno de un servicio |

Nginx no sirve el repositorio directamente: los ficheros se copian a `/var/www/mapa` al
final del script. Así la publicación es atómica (un fallo a media ejecución deja el mapa
anterior intacto) y el directorio `.git` no queda expuesto por HTTP.

## 1. Paquetes del sistema

```bash
sudo apt update
sudo apt install -y python3 python3-venv python3-pip git nginx tippecanoe

# El timer usa la hora local del servidor, que por defecto viene en UTC
sudo timedatectl set-timezone Europe/Madrid
```

Si `tippecanoe` no está en los repositorios de tu distribución, se compila:

```bash
sudo apt install -y build-essential libsqlite3-dev zlib1g-dev
git clone https://github.com/felt/tippecanoe /tmp/tippecanoe
cd /tmp/tippecanoe && make -j"$(nproc)" && sudo make install
```

## 2. La herramienta `pmtiles`

El workflow convertía el MBTiles con Docker. En el VPS basta el binario oficial:

```bash
curl -s https://api.github.com/repos/protomaps/go-pmtiles/releases/latest \
  | grep -o 'https://[^"]*Linux_x86_64\.tar\.gz' | head -1 \
  | xargs curl -L -o /tmp/pmtiles.tar.gz
tar -xzf /tmp/pmtiles.tar.gz -C /tmp pmtiles
sudo install -m 755 /tmp/pmtiles /usr/local/bin/pmtiles
pmtiles version
```

## 3. Usuario propio

El proceso diario no necesita privilegios, así que no se ejecuta como root:

```bash
sudo useradd --system --create-home --home-dir /opt/gasolineras --shell /bin/bash gasolineras
sudo mkdir -p /var/lib/gasolineras/data
sudo chown gasolineras:gasolineras /var/lib/gasolineras /var/lib/gasolineras/data
```

`/var/www/mapa` **no se crea aquí**: solo hace falta si montas Nginx (paso 7, opcional).
El script comprueba si existe y, si no, se salta la copia local. Cuando llegue el día de
servir desde el VPS, se crea entonces:

```bash
# Solo si vas a hacer el paso 7
sudo mkdir -p /var/www/mapa && sudo chown gasolineras:gasolineras /var/www/mapa
```

## 4. Clave de despliegue para GitHub

El script hace `git push` de `datos_mapa/` y `datos_grafico/`, así que necesita una clave
con permiso de escritura:

```bash
sudo -u gasolineras ssh-keygen -t ed25519 -N "" -C "vps-gasolineras" \
  -f /opt/gasolineras/.ssh/id_ed25519
sudo -u gasolineras cat /opt/gasolineras/.ssh/id_ed25519.pub
```

Copia esa clave pública en GitHub: repositorio → **Settings** → **Deploy keys** →
*Add deploy key* → marca **Allow write access**.

Comprueba que funciona (la primera vez hay que aceptar la huella del servidor):

```bash
sudo -u gasolineras ssh -o StrictHostKeyChecking=accept-new -T git@github.com
```

Debe responder `Hi Newtral-datos/actualizacion_precio_gasolineras! You've successfully
authenticated...`.

## 5. Repositorio y entorno de Python

```bash
sudo -u gasolineras git clone git@github.com:Newtral-datos/actualizacion_precio_gasolineras.git \
  /opt/gasolineras/repo
# data/ está en .gitignore, así que apuntarlo a /var/lib no interfiere con git:
# run.py sigue escribiendo en "data/" sin enterarse de que es un enlace.
sudo -u gasolineras ln -sfn /var/lib/gasolineras/data /opt/gasolineras/repo/data

sudo -u gasolineras python3 -m venv /opt/gasolineras/venv
sudo -u gasolineras /opt/gasolineras/venv/bin/pip install -r /opt/gasolineras/repo/requirements.txt

# Autor de los commits automáticos
sudo -u gasolineras git -C /opt/gasolineras/repo config user.name "vps-gasolineras"
sudo -u gasolineras git -C /opt/gasolineras/repo config user.email "datos@newtral.es"
```

## 6. Token de Datawrapper

El mismo valor que tenía el secret `DATAWRAPPER_TOKEN_GASOLINERAS` en GitHub:

```bash
printf 'DATAWRAPPER_TOKEN_GASOLINERAS=%s\n' 'PEGA_AQUI_EL_TOKEN' | sudo tee /etc/default/gasolineras > /dev/null
sudo chmod 600 /etc/default/gasolineras
```

## 7. Nginx (opcional)

> Sáltate este paso si el mapa se sirve desde GitHub Pages, que es la situación actual.
> Solo hace falta cuando quieras servirlo desde el propio VPS, y para eso necesitas antes
> un dominio (ver «Servir el mapa desde el VPS» al final).


```bash
sudo mkdir -p /var/www/mapa && sudo chown gasolineras:gasolineras /var/www/mapa
sudo cp /opt/gasolineras/repo/deploy/nginx-mapa.conf /etc/nginx/sites-available/mapa
sudo ln -sf /etc/nginx/sites-available/mapa /etc/nginx/sites-enabled/mapa
sudo rm -f /etc/nginx/sites-enabled/default   # quita la página de bienvenida
sudo nginx -t && sudo systemctl reload nginx
```

Si el VPS tiene cortafuegos:

```bash
sudo ufw allow 'Nginx Full' && sudo ufw allow OpenSSH
```

## 8. Primera ejecución

```bash
sudo -u gasolineras /opt/gasolineras/repo/deploy/actualizar.sh
```

Tarda unos minutos (la descarga del Ministerio y Tippecanoe son lo lento). Al terminar
debe haber pasado esto:

1. Un commit nuevo en `main` con los datos del día, visible en GitHub.
2. La rama `gh-pages` reescrita con un solo commit, `Mapa actualizado AAAA-MM-DD`, que
   contiene `estaciones.pmtiles`, `stats.json`, `index.html`, `styles.css` y `app.js`.
3. El mapa actualizado en la URL de GitHub Pages de siempre, en un par de minutos (Pages
   tarda un poco en publicar después del push).

**Antes de lanzarlo, apaga el workflow de Actions** (paso 10) o comprueba que no se vaya a
ejecutar a la vez. Los dos publican en `gh-pages` con un push forzado, así que si
coinciden, el último en terminar pisa al otro. No rompe nada permanente —a la mañana
siguiente se regenera—, pero puede dejar el mapa con los datos de la ejecución perdedora.

Si algo falla a mitad, el mapa anterior sigue publicado: el push a `gh-pages` es lo último
y solo ocurre si la conversión ha ido bien.

## 9. Timer diario

```bash
sudo cp /opt/gasolineras/repo/deploy/gasolineras.service /etc/systemd/system/
sudo cp /opt/gasolineras/repo/deploy/gasolineras.timer   /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now gasolineras.timer
systemctl list-timers gasolineras.timer
```

Lanzarlo a mano, como el *Run workflow* de Actions:

```bash
sudo systemctl start gasolineras.service
journalctl -u gasolineras.service -f
```

### Privilegios

La instalación (pasos 1 a 7) necesita root: instalar paquetes, crear el usuario y
escribir en `/etc`. La ejecución diaria, en cambio, no necesita ninguno. El service
arranca como `gasolineras` y además lleva restricciones que aplica el kernel: el
sistema de archivos queda en solo lectura salvo `/opt/gasolineras`,
`/var/lib/gasolineras` y `/var/www/mapa`, sin acceso a `/home` ni `/root`, con `/tmp`
propio y sin poder escalar privilegios.

Para verlas aplicadas:

```bash
systemd-analyze security gasolineras.service
```

Si algún día el script falla con `Read-only file system`, es que necesita escribir en
una ruta nueva: hay que añadirla a `ReadWritePaths` en lugar de quitar `ProtectSystem`.

## 10. Apagar GitHub Actions

**Esto va antes de la primera ejecución del paso 8, no después.** Los dos sistemas
publican en `gh-pages` con un push forzado y los dos commitean datos en `main`, así que
dejarlos conviviendo no es una red de seguridad: es una carrera por ver quién escribe
último.

Repositorio → **Actions** → *Build and Publish PMTiles + Site* → menú `···` →
**Disable workflow**.

La vuelta atrás no se pierde: el workflow sigue en el repositorio y se reactiva con
**Enable workflow** en un clic. Y como tiene `workflow_dispatch`, se puede lanzar a mano
desde *Run workflow* el día que el VPS falle y haga falta actualizar sin él.

## Servir el mapa desde el VPS (más adelante)

El estado actual —VPS ejecutando, GitHub sirviendo— no necesita nada de esto. Queda
documentado para el día que se quiera cortar del todo con GitHub, que exige antes un
dominio propio.

Lo que ata hoy el proyecto a GitHub son dos cosas: los tres gráficos de Datawrapper
descargan sus CSV de `raw.githubusercontent.com/.../main/datos_mapa/...`, y GitHub Pages
es quien sirve el mapa. El orden importa, porque cada fase quita una dependencia:

1. **Dominio y HTTPS** (sección siguiente). Requisito previo de todo lo demás: Datawrapper
   tiene que descargar los datos de una URL estable, y una IP sin HTTPS no lo es.
2. **Montar Nginx** (paso 7, que ahora está marcado como opcional).
3. **Repuntar los tres gráficos.** En Datawrapper, cada gráfico → *Add data* → *Link
   external dataset*, cambiando la URL de GitHub por la del VPS:

   | Gráfico | URL nueva |
   |---|---|
   | `DrrRr` evolución | `https://mapas.newtral.es/datos/evolucion_precios.csv` |
   | `ypEyM` gasolina | `https://mapas.newtral.es/datos/gasolina.csv` |
   | `2dQMs` diésel | `https://mapas.newtral.es/datos/gasoleo.csv` |

   Los metadatos van en la misma carpeta (`metadata_evolucion.json`,
   `metadata_gasolina.json`, `metadata_gasoleo.json`).
4. **Cambiar el `index.html` embebido** en los artículos a la URL nueva del VPS.
5. **Comprobar durante unos días** que los gráficos y el mapa se actualizan tirando del
   VPS, con el repositorio todavía en pie por si hay que volver atrás.
6. **Quitar de `actualizar.sh`** el `git pull`, el `git push` a `main` y el bloque 4b de
   publicación en `gh-pages`.
7. **Borrar el repositorio**, y solo entonces.

Antes del paso 7 hay que resolver una cosa: el repositorio es la única copia del código y
del histórico de precios desde 2021 que vive fuera del servidor. Sin él, el `git` local de
`/opt/gasolineras/repo` conserva el historial, pero un fallo del disco se lo lleva todo.
Conviene una copia periódica de `/opt/gasolineras/repo` y `/var/lib/gasolineras` fuera del
VPS, o dejar el repositorio en privado en vez de borrarlo.

## Dominio y HTTPS

Mientras solo haya IP, el mapa se sirve por `http://` y **no se puede embeber en una
página `https://`**: el navegador bloquea el contenido mixto. En cuanto exista un
registro DNS de tipo `A` apuntando al VPS (por ejemplo `mapas.newtral.es`):

```bash
# 1. Pon el nombre real en la configuración
sudo sed -i 's/server_name _;/server_name mapas.newtral.es;/' /etc/nginx/sites-available/mapa
sudo nginx -t && sudo systemctl reload nginx

# 2. Certificado gratuito, con renovación automática
sudo apt install -y certbot python3-certbot-nginx
sudo certbot --nginx -d mapas.newtral.es
```

Certbot reescribe la configuración para escuchar en el 443 y deja un temporizador de
renovación. Después hay que cambiar las dos URL del principio de `app.js` al nuevo
dominio.

## Mantenimiento

| Qué | Comando |
|---|---|
| Ver la última ejecución | `journalctl -u gasolineras.service -n 50` |
| Ver qué se publicó en el mapa | `git -C /opt/gasolineras/repo ls-remote origin gh-pages` |
| Ver si el timer está activo | `systemctl list-timers gasolineras.timer` |
| Ejecutar ahora | `sudo systemctl start gasolineras.service` |
| Espacio ocupado | `du -sh /opt/gasolineras /var/lib/gasolineras /var/www/mapa` |
| Errores de Nginx | `tail -f /var/log/nginx/mapa.error.log` |

El script conserva solo los siete últimos `.xlsx` de `data/`; el resto se borra en cada
ejecución para que el disco no crezca sin límite.

### Si un día falla

`Persistent=true` en el timer hace que, si el VPS estaba apagado a las 07:00, la
actualización se lance en cuanto arranque. Un día perdido se puede recuperar después con
`historico_precios.py`, que descarga del histórico del Ministerio los días que falten en
`datos_grafico/evolucion_precios.csv`:

```bash
cd /opt/gasolineras/repo && sudo -u gasolineras /opt/gasolineras/venv/bin/python historico_precios.py
```
