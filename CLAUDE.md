# Notas para Claude

Cómo funciona el proyecto está en [`README.md`](README.md) y el despliegue en el VPS en
[`deploy/README.md`](deploy/README.md). Aquí solo va lo que está a medias y el contexto
que no se deduce leyendo el código.

## Estado a 29 de diciembre de 2026

En marcha una migración: el mapa de estaciones deja de publicarse en `gh-pages` y pasa a
servirse desde un VPS, que además se encarga de la actualización diaria completa en lugar
de GitHub Actions. Los ficheros del VPS ya están escritos en `deploy/`, pero **todavía no
se ha tocado nada en el servidor**.

El reparto acordado con Miguel: el VPS lo hace todo por cron (systemd timer), Actions se
apaga al final. Datawrapper sigue leyendo los CSV por URL desde `main`, así que el VPS
necesita permiso de escritura en el repositorio.

Ya hecho: los datos hasta el 29 de diciembre y `deploy/` están en `main`, y las dos URL
del principio de `app.js` se resuelven contra `location.href` en vez de apuntar a
`Newtral-datos.github.io`, así que valen igual en gh-pages y en el VPS. Si algún día hay
dominio propio se pueden volver a poner absolutas.

## Pendientes, en orden

1. **Paso 0 del despliegue**: falta la salida de los comandos de diagnóstico del VPS
   (distribución, usuario, si el puerto 80 está libre). Sin eso los comandos de
   instalación son una suposición: `deploy/README.md` asume Ubuntu/Debian con `apt`.
2. **Seguir `deploy/README.md`** del paso 1 al 9, guiando a Miguel paso a paso por SSH.
   Él ejecuta los comandos; no tengo acceso al servidor.
3. **Desactivar el workflow** `.github/workflows/daily.yml` desde la pestaña Actions, pero
   solo después de dos o tres días con el VPS funcionando. Si se apaga antes y el VPS
   falla, no actualiza nadie. Mientras los dos estén activos habrá commits duplicados de
   datos: es molesto, no rompe nada.
4. **Dominio y HTTPS**: pendiente de que alguien cree un registro DNS `A` hacia el VPS
   (se habló de algo tipo `mapas.newtral.es`). Hasta entonces el mapa se sirve por
   `http://IP` y **no se puede embeber en un artículo `https://`**: contenido mixto.

## Datos que hacen falta y no tengo

- La IP del VPS, su distribución y si Miguel entra como root.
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
