# Notas para Claude

Cómo funciona el proyecto está en [`README.md`](README.md) y el despliegue en el VPS en
[`deploy/README.md`](deploy/README.md). Aquí solo va lo que está a medias y el contexto
que no se deduce leyendo el código.

## Estado a 29 de diciembre de 2026

En marcha una migración: el mapa de estaciones deja de publicarse en `gh-pages` y pasa a
servirse desde un VPS, que además se encarga de la actualización diaria completa en lugar
de GitHub Actions. Los ficheros del VPS ya están escritos en `deploy/`, pero **todavía no
se ha tocado nada en el servidor**.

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

1. **Seguir `deploy/README.md`** por SSH: pasos 3, 4, 5, 6, saltando el 7 (Nginx), luego
   10, 8 y 9 en ese orden. Él ejecuta los comandos; no tengo acceso al servidor. Hechos:
   pasos 1 y 2. Antes del 3 quedó en crearse un usuario propio con `sudo` y cerrar
   `PermitRootLogin`, para no seguir trabajando como root.
2. **Conseguir el token de Datawrapper** (paso 6). Es el único fallo silencioso del
   sistema: si falta, el script avisa y sigue, y los gráficos no se rompen al día
   siguiente sino que se congelan a los 30 días, cuando caduca el plazo de republicación.
3. **Comprobar dos o tres días** que el timer se dispara y que `gh-pages` se reescribe.
4. **Nada más.** El dominio, Nginx y el corte con GitHub dejan de ser pendientes: pasan a
   «Servir el mapa desde el VPS (más adelante)» en `deploy/README.md`.

## Datos que hacen falta y no tengo

- La IP del VPS. Ya sé que es **Debian 12 (bookworm) amd64, con `bookworm-backports`
  habilitado** (de ahí salió `tippecanoe`) y que Miguel entraba como root; el 29 de
  diciembre se le pasaron los comandos para crear un usuario propio con `sudo` y cerrar
  `PermitRootLogin`.
- El token de Datawrapper. El que está en el secret `DATAWRAPPER_TOKEN_GASOLINERAS` de
  GitHub **no se puede volver a leer**; si no lo tiene apuntado, hay que generar uno nuevo
  en Datawrapper con los permisos `chart:read`, `chart:write` y `theme:read`.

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
