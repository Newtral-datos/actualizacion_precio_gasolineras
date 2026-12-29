# Despliegue en un VPS

Guía para montar en un VPS todo lo que antes hacía GitHub Actions: la descarga diaria
del Ministerio, el commit de los CSV que lee Datawrapper y el mapa de estaciones, que
pasa de publicarse en `gh-pages` a servirse con Nginx desde el propio servidor.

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
 (API Ministerio)   (datos_mapa/ y         + copia a /var/www/mapa
                     datos_grafico/)              │
                             │                    ▼
                             ▼                 Nginx :80
                      Datawrapper lee       (mapa de estaciones)
                      los CSV por URL
```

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
sudo mkdir -p /var/www/mapa /var/lib/gasolineras/data
sudo chown gasolineras:gasolineras /var/www/mapa /var/lib/gasolineras /var/lib/gasolineras/data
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

## 7. Nginx

```bash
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

Tarda unos minutos (la descarga del Ministerio y Tippecanoe son lo lento). Al terminar,
`/var/www/mapa` debe contener `estaciones.pmtiles`, `stats.json`, `index.html`,
`styles.css` y `app.js`, y el mapa debe verse en `http://IP_DEL_VPS`.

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

Una vez el VPS funcione dos o tres días seguidos, para que no se dupliquen los commits:
repositorio → **Actions** → *Build and Publish PMTiles + Site* → menú `···` →
**Disable workflow**. El archivo se queda en el repositorio por si hay que volver atrás.

## Independencia total de GitHub

El objetivo es que el repositorio de GitHub se pueda borrar. Hoy no se puede: los tres
gráficos de Datawrapper descargan sus CSV de
`raw.githubusercontent.com/.../main/datos_mapa/...`, y `actualizar.sh` hace `pull` y
`push` contra `main`. El orden importa, porque cada fase quita una dependencia:

1. **Despliegue completo** (pasos 1 a 9). GitHub sigue siendo la fuente de los gráficos.
2. **Dominio y HTTPS** (sección siguiente). Requisito previo: Datawrapper tiene que
   descargar los datos de una URL estable; una IP sin HTTPS no lo es.
3. **Repuntar los tres gráficos.** En Datawrapper, cada gráfico → *Add data* → *Link
   external dataset*, cambiando la URL de GitHub por la del VPS:

   | Gráfico | URL nueva |
   |---|---|
   | `DrrRr` evolución | `https://mapas.newtral.es/datos/evolucion_precios.csv` |
   | `ypEyM` gasolina | `https://mapas.newtral.es/datos/gasolina.csv` |
   | `2dQMs` diésel | `https://mapas.newtral.es/datos/gasoleo.csv` |

   Los metadatos van en la misma carpeta (`metadata_evolucion.json`,
   `metadata_gasolina.json`, `metadata_gasoleo.json`).
4. **Comprobar durante unos días** que los gráficos se actualizan tirando del VPS, con el
   repositorio todavía en pie por si hay que volver atrás.
5. **Quitar el `git pull` y el `git push`** de `actualizar.sh`.
6. **Borrar el repositorio**, y solo entonces.

Antes del paso 6 hay que resolver una cosa: el repositorio es la única copia del código y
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
