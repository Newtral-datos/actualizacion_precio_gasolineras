# Notas para Claude

Cómo funciona el proyecto está en [`README.md`](README.md) y el despliegue en el VPS en
[`deploy/README.md`](deploy/README.md). Aquí solo va lo que está a medias y el contexto
que no se deduce leyendo el código.

## Estado a 29 de diciembre de 2026

En marcha una migración: el mapa de estaciones deja de publicarse en `gh-pages` y pasa a
servirse desde un VPS, que además se encarga de la actualización diaria completa en lugar
de GitHub Actions. Los ficheros del VPS ya están escritos en `deploy/`, pero **todavía no
se ha tocado nada en el servidor**.

El objetivo que fijó Miguel el 29 de diciembre es **independencia total: borrar el
repositorio de GitHub** y que todo viva en el VPS. Eso es más que apagar Actions, porque
los tres gráficos de Datawrapper descargan sus CSV de `raw.githubusercontent.com`
(`README.md:68`) y `actualizar.sh` hace `pull` y `push` contra `main`. El orden de fases
está en la sección «Independencia total de GitHub» de `deploy/README.md`; la clave es que
**el dominio con HTTPS pasa a ser requisito previo**, no un extra: Datawrapper necesita
una URL estable de la que descargar, y `http://IP` no lo es.

Mientras tanto el VPS sigue necesitando permiso de escritura en el repositorio, porque
hasta la fase 5 los gráficos siguen leyendo de `main`.

Ya hecho: los datos hasta el 29 de diciembre y `deploy/` están en `main`, y las dos URL
del principio de `app.js` se resuelven contra `location.href` en vez de apuntar a
`Newtral-datos.github.io`, así que valen igual en gh-pages y en el VPS. Si algún día hay
dominio propio se pueden volver a poner absolutas.

## Pendientes, en orden

1. **Pedir el registro DNS `A`** hacia la IP del VPS (algo tipo `mapas.newtral.es`). Lo
   tiene que crear quien administre `newtral.es`, así que es lo que más va a tardar y
   bloquea las fases 3 a 6. Miguel quedó en lanzar la petición el 29 de diciembre.
2. **Seguir `deploy/README.md`** del paso 1 al 9, guiando a Miguel paso a paso por SSH.
   Él ejecuta los comandos; no tengo acceso al servidor. Hechos: pasos 1 y 2.
3. **Desactivar el workflow** `.github/workflows/daily.yml` desde la pestaña Actions, pero
   solo después de dos o tres días con el VPS funcionando. Si se apaga antes y el VPS
   falla, no actualiza nadie. Mientras los dos estén activos habrá commits duplicados de
   datos: es molesto, no rompe nada.
4. **Fases 2 a 6 de «Independencia total de GitHub»** (`deploy/README.md`): HTTPS,
   repuntar los tres gráficos de Datawrapper al VPS, comprobar unos días, quitar el
   `pull`/`push` de `actualizar.sh` y borrar el repositorio.
5. **Decidir la copia de seguridad** antes de borrar nada. El repositorio es hoy la única
   copia fuera del servidor del código y del histórico desde 2021.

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
