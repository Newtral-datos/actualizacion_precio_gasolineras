# Notas para Claude

Cómo funciona el proyecto está en [`README.md`](README.md) y el despliegue en el VPS en
[`deploy/README.md`](deploy/README.md). Aquí solo va lo que está a medias y el contexto
que no se deduce leyendo el código.

## Estado a 29 de diciembre de 2026 (despliegue terminado)

La actualización diaria ya no la hace GitHub Actions, sino un VPS de Miguel (Debian 12
bookworm amd64, con `bookworm-backports`). El workflow `daily.yml` está desactivado desde
la pestaña Actions, no borrado.

**El objetivo, fijado por Miguel el 29 de diciembre, es: el VPS ejecuta, GitHub sirve.**
Llegó ahí después de considerar la independencia total y descartarla de momento, porque
exige un dominio propio y el registro DNS depende de terceros. Así que:

- El VPS hace la actualización diaria entera por systemd timer.
- El mapa se sigue publicando en `gh-pages` y lo sirve **GitHub Pages**, que da la URL y
  el HTTPS hechos. Lo único que cambia es que el push lo hace el VPS, no Actions.
- Datawrapper sigue leyendo los CSV desde `main`, sin tocar nada.
- Actions se apaga, y **se apaga antes de la primera ejecución del VPS**, no después: los
  dos hacen push forzado a `gh-pages`, así que convivir no es una red de seguridad sino
  una carrera. La vuelta atrás es reactivar el workflow, que sigue en el repositorio y
  tiene `workflow_dispatch`.
- Nginx y `/var/www/mapa` quedan como **opcionales** (paso 7). No hacen falta ahora; el
  script copia ahí también si la carpeta existe.

Por tanto el VPS necesita permiso de escritura en el repositorio para las dos ramas:
`main` (datos) y `gh-pages` (mapa).

El corte total con GitHub queda documentado en «Servir el mapa desde el VPS (más
adelante)» de `deploy/README.md`, por si se retoma.

Ya hecho: los datos hasta el 29 de diciembre y `deploy/` están en `main`, y las dos URL
del principio de `app.js` se resuelven contra `location.href` en vez de apuntar a
`Newtral-datos.github.io`, así que valen igual en gh-pages y en el VPS. Si algún día hay
dominio propio se pueden volver a poner absolutas.

## Pendientes, en orden

**El despliegue está terminado.** Los nueve pasos de `deploy/README.md` se completaron el
29 de diciembre de 2026, saltando el 7 (Nginx, innecesario mientras sirva GitHub Pages).
La primera ejecución por systemd fue a las 17:04 y tardó 22 segundos; el timer quedó
activo y dispara entre las 07:00 y las 07:10 (`RandomizedDelaySec=10min`).

Queda:

1. **Repasar el VPS buscando basura** de la instalación. Quedó acordado para el 30 de
   diciembre. Sitios donde mirar: `/tmp/pmtiles.tar.gz`, los `sitio.XXXXXX` que el script
   crea en `/var/lib/gasolineras` (los borra con `trap`, pero una ejecución matada puede
   dejar alguno), y los paquetes instalados y no usados.
2. **Vigilar dos o tres días** que el timer se dispara y que `gh-pages` se reescribe.
3. **Confirmar los permisos del token** de Datawrapper. El mensaje de error de
   `publicar_datawrapper.py:44` menciona `chart:read`, `chart:write` y `theme:read`, pero
   el script solo hace `POST /charts/{id}/publish`: `chart:read` sobra seguro. Hay una
   pregunta abierta a Miguel en un comentario del documento de resumen.
4. **Dejar de entrar como root** en el VPS. Se le pasaron los comandos el 29 de diciembre
   (usuario propio con `sudo`, `PermitRootLogin no`) y no los ejecutó. No bloquea nada.

El dominio, Nginx y el corte total con GitHub ya no son pendientes: pasan a «Servir el
mapa desde el VPS (más adelante)» en `deploy/README.md`.

Documento de resumen para Miguel:
https://claude.ai/artifact/PKYz214aJkfQrZX5em42HW

## Datos que hacen falta y no tengo

- La IP del VPS. Nunca me la ha dado y no ha hecho falta: él ejecuta todos los comandos.
- Los permisos exactos del token de Datawrapper que generó el 29 de diciembre. Funciona,
  pero no sé con qué combinación (ver pendiente 3).

Datos del servidor que sí tengo: 7,7 GB de RAM, 237 GB de disco, Python 3.11.2, git
2.39.5, `tippecanoe` 2.52.0, `pmtiles` 1.31.2, zona horaria `Europe/Madrid`. La clave de
despliegue en GitHub es la número `174891476`, con permiso de escritura.

## Cosas que ya han dado problemas

- **El host de la API cambió.** El antiguo (`sedeaplicaciones.minetur.gob.es`) devuelve
  503 desde el 2 de diciembre de 2026; ahora es `energia.serviciosmin.gob.es`, con las
  mismas rutas. Si un día vuelve a fallar en bloque, sospechar de esto antes que del
  código.
- **El 21 y el 22 de mayo de 2025 no existen en el histórico del Ministerio.** Son los
  dos únicos huecos de `datos_grafico/evolucion_precios.csv` y no se van a rellenar;
  `historico_precios.py` los reintenta cada vez y los informa como «sin datos». No es un
  fallo que haya que arreglar.
- **Huecos del histórico.** Si el VPS pasa días sin actualizar, `historico_precios.py`
  rellena los que falten (descarga solo los días ausentes del CSV). Así se recuperó el
  tramo del 15 al 27 de diciembre de 2026.
- **`run.py` también escribe en el histórico**, no solo `historico_precios.py`: añade el
  día en curso a `datos_grafico/evolucion_precios.csv` y reescribe
  `metadata_evolucion.json`. Al ejecutar los dos seguidos, el día de hoy lo pone `run.py`.

## Preferencias de trabajo

- Comentarios y mensajes de commit **en español**, como el resto del repositorio.
- Los commits de datos siguen el formato `Datos actualizados AAAA-MM-DD`.
- Miguel no administra servidores: las explicaciones de la parte de sistemas van paso a
  paso y diciendo qué hace cada comando y por qué, no solo el comando.
