# lab-c-nube

Experimento C del laboratorio de trading de Kevin (solo cuenta DEMO de Exness; nunca dinero real).
Un asesor de MetaTrader 5 vende 0.01 lote de oro a las 8:30 de Nueva York cada dia habil, durante 20 dias, para
comparar la demo contra un simulador. No busca ganar: mide si el simulador se parece a la demo.

- `asesor/CalibracionC.mq5`: el asesor. Se niega a operar si la cuenta no es la demo 480624987 en un servidor Trial.
- `nube/correr-c-nube.ps1`: lo corre en una maquina Windows de GitHub Actions y guarda el registro del dia.
- `nube/probar-c-nube.ps1`: pruebas sin MT5 ni red.
- `nube/guardar-datos.sh`: guarda en la rama `datos` los dos archivos de cada corrida (ver abajo).
- `.github/workflows/rescatar-datos.yml`: rescata a mano una corrida pasada (ver abajo).
- `.github/workflows/experimento-c.yml`: sin horario propio. Lo arranca un despachador (workflow_dispatch, humo=false)
  hacia las 7:55 de Nueva York en dias habiles; con humo=true es la prueba de humo.

## Rama `datos`

Cada corrida guarda en la rama `datos` de este repo, en `calibracion-c/`, el registro del dia (`AAAA-MM-DD.json`) y los
ticks de esos minutos (`AAAA-MM-DD_ticks.csv.gz`), mas `corridas.txt` (fecha, id de la corrida, hora UTC). Nunca pisa:
si el mismo dia llega con otro contenido, lo guarda como `AAAA-MM-DD.corrida-<id>.json` (y `.2`, `.3`... si esa variante
tambien existe). La prueba de humo solo escribe `humo/ultima-prueba.txt`.

`experimento-c.yml` tiene dos trabajos. `c` (Windows, con los secretos de la demo) solo tiene permiso de lectura y sube el
artefacto. `datos` (Linux, sin secretos, despues de `c`) es el unico con permiso de escritura: baja el artefacto y corre
`nube/guardar-datos.sh`, que valida el json con node antes de publicar nada. Si `datos` falla, la corrida no se pone en rojo
y el artefacto sigue ahi 7 dias.

Para rescatar una corrida pasada (mientras su artefacto exista): Actions > rescatar-datos > Run workflow, con el id de la
corrida de `experimento-c` (solo digitos, el numero al final de su direccion). Si el artefacto ya caduco o no trae ningun
registro del dia, el rescate termina en rojo (no en verde con "nada que guardar").

La clave de la demo vive solo en los secretos del repo (MT5_LOGIN, MT5_PASSWORD, MT5_SERVER). Nunca en un archivo.
