#!/bin/bash
# Archive Extractor para Unraid: ejecuta un trabajo de extracción o prueba.
# Uso: extract.sh <id-del-trabajo>
# Los parámetros los deja api.php en /tmp/archive.extractor/jobs/<id>/params
# (una línea CLAVE=valor-en-base64 por parámetro).

PLUGIN=archive.extractor
BIN=/usr/local/emhttp/plugins/$PLUGIN/bin/7zz
NOTIFY=/usr/local/emhttp/webGui/scripts/notify

JOB="$1"
DIR="/tmp/$PLUGIN/jobs/$JOB"
[[ "$JOB" =~ ^[A-Za-z0-9-]+$ && -d "$DIR" ]] || exit 1
cd "$DIR" || exit 1

get() { grep -m1 "^$1=" params | cut -d= -f2- | base64 -d 2>/dev/null; }
log() { printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*" >> log; }
setstate() { printf '%s\n' "$1" > state.tmp && mv -f state.tmp state; }

ARCHIVE=$(get archive)
DEST=$(get dest)
MODE=$(get mode)            # x = extraer, t = probar
OVERWRITE=$(get overwrite)  # skip | overwrite | rename
CHOWN=$(get chown)          # 1 = dejar como nobody:users
DELETE=$(get delete)        # 1 = borrar el archivo y sus volúmenes si todo va bien
DONOTIFY=$(get notify)      # 1 = notificación de Unraid al terminar
TARPIPE=$(get tarpipe)      # 1 = .tar.gz/.tar.xz/... en un solo paso
NAME=$(basename "$ARCHIVE")

echo $$ > pid
date +%s > started
setstate running
: > progress

cancelled=0
on_term() { cancelled=1; }
trap on_term TERM INT

# Separa el progreso de 7-Zip (líneas "NN% ...", reescritas con \b) del resto.
filter() {
  # gawk corta él mismo por \b, \r y \n (con tr delante el progreso llegaría a bloques).
  awk -v RS='[\b\r\n]+' -v P="$DIR/progress" -v L="$DIR/log" '
    /^[ \t]*[0-9]+%/ { print > P; close(P); next }
    /^[ \t]*$/ { next }
    { print >> L; fflush(L) }'
}

# La contraseña nunca va en la línea de órdenes (se vería con ps): 7-Zip la
# pide por la entrada estándar y se la damos desde el fichero "password".
# Sin contraseña le damos una línea vacía: si el archivo está cifrado falla
# enseguida con "Wrong password" en vez de quedarse esperando.
[[ -s password ]] || printf '\n' > password
PASSIN="$DIR/password"

case "$OVERWRITE" in
  overwrite) AO=-aoa ;;
  rename)    AO=-aou ;;
  *)         AO=-aos ;;
esac

if [[ ! -f "$ARCHIVE" ]]; then
  log "ERROR: no existe el archivo $ARCHIVE"
  echo 2 > exitcode; date +%s > ended; setstate error; exit 1
fi
if [[ ! -x "$BIN" ]]; then
  log "ERROR: falta el binario de 7-Zip ($BIN). Reinstala el plugin."
  echo 2 > exitcode; date +%s > ended; setstate error; exit 1
fi

if [[ "$MODE" == t ]]; then
  log "Probando $ARCHIVE"
  "$BIN" t -bb1 -bsp1 -bso1 -bse1 "$ARCHIVE" < "$PASSIN" 2>&1 | filter
  rc=${PIPESTATUS[0]}
else
  log "Extrayendo $ARCHIVE"
  log "Destino: $DEST"
  if ! mkdir -p -- "$DEST"; then
    log "ERROR: no se pudo crear la carpeta de destino"
    echo 2 > exitcode; date +%s > ended; setstate error; exit 1
  fi
  if [[ "$TARPIPE" == 1 ]]; then
    # Descomprime y desempaqueta el .tar a la vez (sin dejar el .tar intermedio).
    "$BIN" x -so -bsp2 -bse2 "$ARCHIVE" < "$PASSIN" 2> >(filter) \
      | "$BIN" x -si -ttar -y -bb1 -bsp0 -bso1 -bse1 $AO -o"$DEST" 2>&1 | filter
    st=("${PIPESTATUS[@]}")
    rc=${st[0]}; (( st[1] > rc )) && rc=${st[1]}
  else
    "$BIN" x -y -bb1 -bsp1 -bso1 -bse1 $AO -o"$DEST" "$ARCHIVE" < "$PASSIN" 2>&1 | filter
    rc=${PIPESTATUS[0]}
  fi
fi
sleep 0.3   # deja que el filtro termine de escribir

rm -f password
echo "$rc" > exitcode

if (( cancelled )) || [[ -f cancel ]]; then
  log "Cancelado por el usuario."
  date +%s > ended; setstate cancelled; exit 0
fi

# Propietario nobody:users, como espera Unraid en los shares.
if [[ "$MODE" != t && "$CHOWN" == 1 && $rc -le 1 ]]; then
  if [[ "$(get subfolder)" == 1 || "$(get created)" == 1 ]]; then
    chown -R nobody:users -- "$DEST" 2>/dev/null
  else
    # Solo lo que ha salido del archivo (primer nivel de cada ruta extraída).
    grep -a '^- ' log | cut -c3- | cut -d/ -f1 | sort -u | while IFS= read -r top; do
      [[ -n "$top" && -e "$DEST/$top" ]] && chown -R nobody:users -- "$DEST/$top" 2>/dev/null
    done
  fi
fi

if grep -qaiE 'wrong password|can not open encrypted archive' log; then
  WRONGPW=1
fi

if (( rc == 0 )); then
  state=done
  if [[ "$MODE" == t ]]; then
    log "Prueba correcta: el archivo está bien."
  else
    log "Extracción terminada correctamente."
    if [[ "$DELETE" == 1 && -s volumes ]]; then
      while IFS= read -r -d '' v; do
        rm -f -- "$v" && log "Borrado: $v"
      done < volumes
    fi
  fi
elif (( rc == 1 )); then
  state=warning
  log "Terminado con avisos (revisa el log). No se ha borrado nada."
else
  state=error
  if [[ -n "$WRONGPW" ]]; then
    [[ -s "$DIR/hadpassword" ]] && log "ERROR: contraseña incorrecta." || log "ERROR: el archivo tiene contraseña."
    echo 1 > needpassword
    # Con la contraseña mal 7-Zip deja ficheros vacíos o a medias: si la carpeta
    # la hemos creado nosotros, la quitamos para no dejar basura.
    if [[ "$MODE" != t && "$(get created)" == 1 && -d "$DEST" ]]; then
      rm -rf -- "$DEST" && log "Quitada la carpeta a medias $DEST"
    fi
  elif grep -qaiE 'missing volume|errno=2' log; then
    log "ERROR: falta alguna parte del archivo (¿descarga incompleta?)."
  else
    log "ERROR: 7-Zip terminó con código $rc."
  fi
fi

date +%s > ended
setstate "$state"

if [[ "$DONOTIFY" == 1 && -x "$NOTIFY" ]]; then
  case $state in
    done)    "$NOTIFY" -e "Extraer archivos" -s "Listo: $NAME" -d "$([[ $MODE == t ]] && echo 'Prueba correcta' || echo "Extraído en $DEST")" -i normal ;;
    warning) "$NOTIFY" -e "Extraer archivos" -s "Con avisos: $NAME" -d "Revisa el log en Herramientas > Extraer archivos" -i warning ;;
    *)       "$NOTIFY" -e "Extraer archivos" -s "Error: $NAME" -d "$([[ -n $WRONGPW ]] && echo 'Contraseña incorrecta o falta' || echo "7-Zip terminó con código $rc")" -i alert ;;
  esac
fi
exit 0
