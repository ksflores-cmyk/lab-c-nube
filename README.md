# Rama `datos`: registros del experimento C

Aquí cada corrida real de `experimento-c` guarda, en `calibracion-c/`, dos archivos por día:

- `AAAA-MM-DD.json`: el registro de la operación de la cuenta **demo** (precios, tiempos y resultado; nunca el número de cuenta ni el servidor).
- `AAAA-MM-DD_ticks.csv.gz`: los ticks del servidor de esos minutos, comprimidos.

`calibracion-c/corridas.txt` dice qué corrida guardó cada día. `humo/ultima-prueba.txt` lo escribe la prueba de humo para comprobar los permisos.

Los guarda `nube/guardar-datos.sh` desde el flujo. Una corrida vieja se recupera con el flujo `rescatar-datos` mientras su artefacto exista (7 días). Esta rama sólo tiene datos: el código vive en `main`.
