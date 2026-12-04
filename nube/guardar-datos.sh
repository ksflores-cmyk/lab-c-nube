#!/usr/bin/env bash
# Guarda los datos de una corrida del experimento C en la rama "datos" del repo publico (decision de Kevin, 4 dic 2026:
# "Datos en rama"). Por cada AAAA-MM-DD.json de --origen copia el json y los ticks (comprimidos), sin pisar nada.
# Uso: bash guardar-datos.sh --origen <carpeta> --rama <checkout de la rama datos> --corrida <id> [--humo] [--sin-push]
# Corre en Linux (ubuntu-latest) y en Git Bash. Necesita node para validar el json. No imprime el contenido de los archivos
# ni variables de entorno. Cerrado por defecto: ante la duda, FALLO y no se publica nada (el repo es PUBLICO).
set -u

ORIGEN=''; RAMA=''; CORRIDA=''; HUMO=0; PUSH=1
while [ $# -gt 0 ]; do
  case "$1" in
    --origen) ORIGEN="${2:-}"; shift 2 ;;
    --rama) RAMA="${2:-}"; shift 2 ;;
    --corrida) CORRIDA="${2:-}"; shift 2 ;;
    --humo) HUMO=1; shift ;;
    --sin-push) PUSH=0; shift ;;
    *) echo "DATOS-EN-RAMA: FALLO argumento desconocido"; exit 1 ;;
  esac
done
# rutas de Windows (RUNNER_TEMP llega como D:\a\_temp): barras invertidas -> normales, para que el comodin funcione en Git Bash
ORIGEN="${ORIGEN//\\//}"
RAMA="${RAMA//\\//}"
fallo() { echo "DATOS-EN-RAMA: FALLO $1"; exit 1; }
[ -n "$RAMA" ] && [ -n "$CORRIDA" ] || fallo 'faltan --rama o --corrida'
[ -n "$ORIGEN" ] || [ "$HUMO" = 1 ] || fallo 'falta --origen'
[ -d "$RAMA" ] || fallo 'la carpeta de la rama no existe'
case "$CORRIDA" in *[!A-Za-z0-9_-]*) fallo 'id de corrida con caracteres raros' ;; esac

# la carpeta debe ser un repo git PROPIO (no una carpeta dentro de otro repo), con HEAD y con remoto origin
TOP="$(git -C "$RAMA" rev-parse --show-toplevel 2>/dev/null)" || fallo 'la carpeta de la rama no es un repo git'
[ "$(cd "$TOP" 2>/dev/null && pwd -P)" = "$(cd "$RAMA" && pwd -P)" ] || fallo 'la carpeta de la rama no es la raiz de su propio repo git'
git -C "$RAMA" rev-parse --verify -q HEAD >/dev/null 2>&1 || fallo 'el repo de la rama no tiene HEAD'
git -C "$RAMA" remote get-url origin >/dev/null 2>&1 || fallo 'el repo de la rama no tiene remoto origin'

if [ "$HUMO" != 1 ]; then
  command -v node >/dev/null 2>&1 || fallo 'no hay node para validar el json (cerrado por defecto)'
  [ -d "$ORIGEN" ] || fallo 'no hay registro del dia en la corrida'
  HAY=0
  for f in "$ORIGEN"/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].json; do [ -f "$f" ] && HAY=1; done
  [ "$HAY" = 1 ] || fallo 'no hay registro del dia en la corrida'
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/guardar-datos.XXXXXX")" || fallo 'no se pudo crear una carpeta temporal'
trap 'rm -rf "$TMP"' EXIT

AHORA="$(date -u '+%Y-%m-%d %H:%M:%S UTC')"
GIT=(git -C "$RAMA" -c core.autocrlf=false -c core.safecrlf=false -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com")
# csv de ticks: sin claves de json, asi que se rechaza la palabra suelta
PALABRAS_CSV='password|contrase|MT5_|login|servidor|server'

# Valida el registro del dia con node (no imprime el contenido): debe parsear; "cuenta" de primer nivel === "demo";
# toda clave "cuenta" de cualquier nivel debe valer "demo"; ninguna clave (cualquier nivel, sin mayusculas, comparacion
# EXACTA: "desfaseServidorSeg" pasa) puede ser login|servidor|server|clave|usuario|user|password|contrasena;
# ningun texto puede contener MT5_ ni password.
# Ronda 2 (Codex): tampoco puede traer ninguna barra invertida: una clave escrita con escape unicode ("cuent\\u0061")
# esconderia un duplicado al conteo de abajo. El asesor nunca escribe barras invertidas.
JS_VALIDAR='
const fs = require("fs");
let t; try { t = fs.readFileSync(process.argv[1], "utf8"); } catch (e) { process.exit(2); }
if (t.charCodeAt(0) === 0xFEFF) t = t.slice(1);
let j; try { j = JSON.parse(t); } catch (e) { process.exit(3); }
if (t.indexOf("\\") !== -1) process.exit(8);
if (j === null || typeof j !== "object" || Array.isArray(j) || j.cuenta !== "demo") process.exit(4);
if (/password|contrase|MT5_/i.test(t)) process.exit(5);
const prohibidas = new Set(["login", "servidor", "server", "clave", "usuario", "user", "password", "contrasena", "contrase\u00f1a"]);
let cuentas = 0, malo = 0;
(function rec(v) {
  if (v && typeof v === "object") {
    for (const k of Object.keys(v)) {
      if (prohibidas.has(k.toLowerCase())) malo = 6;
      if (k.toLowerCase() === "cuenta") { cuentas++; if (v[k] !== "demo") malo = 4; }
      rec(v[k]);
    }
  }
})(j);
if (malo) process.exit(malo);
if ((t.match(/"cuenta"\s*:/gi) || []).length !== cuentas) process.exit(7);
'
validar_json() { node -e "$JS_VALIDAR" "$1" >/dev/null 2>&1; }

# ---- nombres sin pisar: base, .corrida-<id>, .corrida-<id>.2, .3 ... (nunca se pisa un archivo con otro contenido)
cand() { # $1 prefijo, $2 sufijo, $3 n
  case "$3" in
    0) echo "$DEST/$1$2" ;;
    1) echo "$DEST/$1.corrida-$CORRIDA$2" ;;
    *) echo "$DEST/$1.corrida-$CORRIDA.$3$2" ;;
  esac
}
igual_json() { cmp -s "$1" "$2"; }
# gzip -t primero: un .gz con el CRC roto entrega los bytes y falla al final; sin esto cmp lo daria por bueno (ronda 2)
igual_ticks() { gzip -t "$1" 2>/dev/null && gzip -dc "$1" 2>/dev/null | cmp -s - "$2"; }
# elegir <prefijo> <sufijo> <comparador> <fuente>: deja en ELEGIDO la ruta libre, o vacio si ya esta guardado igual
elegir() {
  local n=0 d
  ELEGIDO=''
  while :; do
    d="$(cand "$1" "$2" "$n")"
    if [ ! -e "$d" ]; then ELEGIDO="$d"; return 0; fi
    if "$3" "$d" "$4"; then ELEGIDO=''; return 0; fi
    n=$((n + 1))
    [ "$n" -lt 1000 ] || fallo 'demasiadas variantes del mismo dia'
  done
}

asegurar_atributos() {
  local ga="$RAMA/.gitattributes" l
  touch "$ga" || fallo 'no se pudo escribir .gitattributes'
  for l in '* -text' 'calibracion-c/corridas.txt merge=union'; do
    grep -qxF -- "$l" "$ga" || printf '%s\n' "$l" >> "$ga"
  done
}

# Copia lo de ORIGEN a la rama y hace commit. Pone FECHAS, ARCHIVOS, HUBO_FALLO y MENSAJE; devuelve 0 si hizo commit, 1 si no habia nada.
copiar_y_commitear() {
  FECHAS=(); ARCHIVOS=(); HUBO_FALLO=0
  asegurar_atributos
  if [ "$HUMO" = 1 ]; then
    mkdir -p "$RAMA/humo" || fallo 'no se pudo crear humo/'
    echo "$CORRIDA $AHORA" > "$RAMA/humo/ultima-prueba.txt"
    FECHAS=(humo); ARCHIVOS=('humo/ultima-prueba.txt')
    MENSAJE="Prueba de humo (corrida $CORRIDA)"
  else
    DEST="$RAMA/calibracion-c"
    local f nombre fecha csv dj dt cambio reg tg
    for f in "$ORIGEN"/*.json; do
      [ -f "$f" ] || continue
      nombre="$(basename "$f")"
      fecha="${nombre%.json}"
      case "$fecha" in
        [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
        *) continue ;;
      esac
      csv="$ORIGEN/${fecha}_ticks.csv"
      if ! validar_json "$f"; then
        echo "DATOS-EN-RAMA: FALLO $nombre no es un registro valido de la demo (json, cuenta o claves prohibidas)"
        HUBO_FALLO=1; continue
      fi
      if [ -f "$csv" ] && grep -qaiE -- "$PALABRAS_CSV" "$csv"; then
        echo "DATOS-EN-RAMA: FALLO $nombre trae ticks con una palabra prohibida"
        HUBO_FALLO=1; continue
      fi
      mkdir -p "$DEST" || fallo 'no se pudo crear calibracion-c/'
      elegir "$fecha" .json igual_json "$f"; dj="$ELEGIDO"
      dt=''
      if [ -f "$csv" ]; then elegir "${fecha}_ticks" .csv.gz igual_ticks "$csv"; dt="$ELEGIDO"; fi
      # ticks: se comprime a un temporal y se comprueba antes de mover; si falla, ese dia no se guarda (ni su json)
      if [ -n "$dt" ]; then
        tg="$TMP/$fecha.csv.gz"
        if ! { gzip -9 -n -c "$csv" > "$tg" && [ -s "$tg" ] && gzip -t "$tg" && igual_ticks "$tg" "$csv"; }; then
          rm -f "$tg"
          echo "DATOS-EN-RAMA: FALLO $nombre no se pudieron comprimir los ticks"
          HUBO_FALLO=1; continue
        fi
      fi
      cambio=0
      if [ -n "$dj" ]; then
        case "$dj" in *.corrida-*) echo "aviso: $fecha.json ya existe con otro contenido; se guarda como $(basename "$dj")" ;; esac
        if cp "$f" "$dj.tmp" && mv "$dj.tmp" "$dj"; then cambio=1; ARCHIVOS+=("calibracion-c/$(basename "$dj")")
        else rm -f "$dj.tmp"; echo "DATOS-EN-RAMA: FALLO $nombre no se pudo copiar"; HUBO_FALLO=1; continue; fi
      fi
      if [ -n "$dt" ]; then
        case "$dt" in *.corrida-*) echo "aviso: ${fecha}_ticks.csv.gz ya existe con otro contenido; se guarda como $(basename "$dt")" ;; esac
        if mv "$tg" "$dt"; then cambio=1; ARCHIVOS+=("calibracion-c/$(basename "$dt")")
        else rm -f "$tg" "$dt"; echo "DATOS-EN-RAMA: FALLO $nombre no se pudieron mover los ticks"; HUBO_FALLO=1; continue; fi
      fi
      if [ "$cambio" = 1 ]; then
        FECHAS+=("$fecha")
        reg="$DEST/corridas.txt"
        touch "$reg"
        if ! grep -q "^$fecha $CORRIDA " "$reg"; then echo "$fecha $CORRIDA $AHORA" >> "$reg"; fi
      fi
    done
    MENSAJE="Datos de C: ${FECHAS[*]:-} (corrida $CORRIDA)"
    [ "${#FECHAS[@]}" -gt 0 ] || MENSAJE="Ajustes de la rama datos (corrida $CORRIDA)"
  fi
  "${GIT[@]}" add -A || fallo 'git add fallo'
  if "${GIT[@]}" diff --cached --quiet; then return 1; fi
  "${GIT[@]}" commit -q -m "$MENSAJE" || fallo 'git commit fallo'
  return 0
}

INTENTO=0
PENDIENTE=0
while :; do
  INTENTO=$((INTENTO + 1))
  if ! copiar_y_commitear; then
    # Ronda 2 (Codex): sin cambios nuevos NO basta para decir "nada que guardar": si el remoto no apunta a nuestro HEAD
    # (queda un commit local de un intento rechazado, o el remoto avanzo) se sigue al push y, si falla, al realineado.
    if [ "$PUSH" = 1 ] && [ "$("${GIT[@]}" ls-remote origin refs/heads/datos 2>/dev/null | cut -f1)" != "$("${GIT[@]}" rev-parse HEAD)" ]; then
      PENDIENTE=1
    else
      if [ "$HUBO_FALLO" = 1 ]; then exit 1; fi
      echo 'DATOS-EN-RAMA: nada que guardar'
      exit 0
    fi
  fi
  [ "$PUSH" = 1 ] || break
  if "${GIT[@]}" push -q origin HEAD:datos 2>/dev/null; then
    # comprobar de verdad: el remoto apunta a nuestro HEAD y los archivos estan en ese arbol
    REMOTO="$("${GIT[@]}" ls-remote origin refs/heads/datos 2>/dev/null | cut -f1)"
    [ -n "$REMOTO" ] && [ "$REMOTO" = "$("${GIT[@]}" rev-parse HEAD)" ] || fallo 'el push dijo bien pero el remoto no apunta a nuestro commit'
    for a in "${ARCHIVOS[@]:-}"; do
      [ -z "$a" ] || "${GIT[@]}" cat-file -e "HEAD:$a" 2>/dev/null || fallo "falta $a en el commit publicado"
    done
    break
  fi
  # el remoto avanzo: se descarta lo local, se baja lo nuevo y se vuelve a copiar y commitear (sin rebase ni conflictos)
  [ "$INTENTO" -lt 3 ] || fallo 'el push a la rama datos fallo tras 3 intentos'
  "${GIT[@]}" fetch -q origin datos 2>/dev/null || fallo 'no se pudo bajar origin/datos'
  "${GIT[@]}" reset -q --hard FETCH_HEAD || fallo 'no se pudo alinear con origin/datos'
done
HASH="$("${GIT[@]}" rev-parse --short HEAD)"
if [ "$HUBO_FALLO" = 1 ]; then
  echo "DATOS-EN-RAMA: FALLO algun dia no se guardo (los demas quedaron en $HASH: ${FECHAS[*]:-})"
  exit 1
fi
if [ "${#FECHAS[@]}" -eq 0 ] && [ "$PENDIENTE" = 1 ]; then echo "DATOS-EN-RAMA: guardado pendiente-de-un-intento-anterior $HASH"; exit 0; fi
echo "DATOS-EN-RAMA: guardado ${FECHAS[*]:-ajustes} $HASH"
