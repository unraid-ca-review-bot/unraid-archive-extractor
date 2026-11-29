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

# Mensajes en el idioma del webGUI (lo pasa api.php): M clave [argumentos de printf]
UILANG=$(get lang)
declare -A MSG
if [[ "$UILANG" == es ]]; then
  MSG=([title]="Extraer archivos" [noarchive]="ERROR: no existe el archivo %s" [nobin]="ERROR: falta el binario de 7-Zip (%s). Reinstala el plugin."
    [testing]="Probando %s" [extracting]="Extrayendo %s" [dest]="Destino: %s" [nodest]="ERROR: no se pudo crear la carpeta de destino"
    [cancelled]="Cancelado por el usuario." [testok]="Prueba correcta: el archivo está bien." [ok]="Extracción terminada correctamente."
    [deleted]="Borrado: %s" [warn]="Terminado con avisos (revisa el log). No se ha borrado nada."
    [badpw]="ERROR: contraseña incorrecta." [needpw]="ERROR: el archivo tiene contraseña." [cleaned]="Quitada la carpeta a medias %s"
    [missing]="ERROR: falta alguna parte del archivo (¿descarga incompleta?)." [rc]="ERROR: 7-Zip terminó con código %s."
    [n_done]="Listo: %s" [n_test]="Prueba correcta" [n_to]="Extraído en %s" [n_warn]="Con avisos: %s"
    [n_warn_d]="Revisa el log en Herramientas > Extraer archivos" [n_err]="Error: %s" [n_pw]="Contraseña incorrecta o falta"
    [n_missing]="Falta alguna parte del archivo")
else
  MSG=([title]="Archive Extractor" [noarchive]="ERROR: the archive does not exist: %s" [nobin]="ERROR: the 7-Zip binary is missing (%s). Reinstall the plugin."
    [testing]="Testing %s" [extracting]="Extracting %s" [dest]="Destination: %s" [nodest]="ERROR: could not create the destination folder"
    [cancelled]="Cancelled by the user." [testok]="Test passed: the archive is OK." [ok]="Extraction finished successfully."
    [deleted]="Deleted: %s" [warn]="Finished with warnings (check the log). Nothing was deleted."
    [badpw]="ERROR: wrong password." [needpw]="ERROR: the archive is password protected." [cleaned]="Removed the incomplete folder %s"
    [missing]="ERROR: a part of the archive is missing (incomplete download?)." [rc]="ERROR: 7-Zip exited with code %s."
    [n_done]="Done: %s" [n_test]="Test passed" [n_to]="Extracted to %s" [n_warn]="Warnings: %s"
    [n_warn_d]="Check the log in Tools > Archive Extractor" [n_err]="Error: %s" [n_pw]="Wrong or missing password"
    [n_missing]="A part of the archive is missing")
fi
M() { local k=$1; shift; printf -- "${MSG[$k]}" "$@"; }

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
  log "$(M noarchive "$ARCHIVE")"
  echo 2 > exitcode; date +%s > ended; setstate error; exit 1
fi
if [[ ! -x "$BIN" ]]; then
  log "$(M nobin "$BIN")"
  echo 2 > exitcode; date +%s > ended; setstate error; exit 1
fi

if [[ "$MODE" == t ]]; then
  log "$(M testing "$ARCHIVE")"
  "$BIN" t -bb1 -bsp1 -bso1 -bse1 "$ARCHIVE" < "$PASSIN" 2>&1 | filter
  rc=${PIPESTATUS[0]}
else
  log "$(M extracting "$ARCHIVE")"
  log "$(M dest "$DEST")"
  if ! mkdir -p -- "$DEST"; then
    log "$(M nodest)"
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
  log "$(M cancelled)"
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
    log "$(M testok)"
  else
    log "$(M ok)"
    if [[ "$DELETE" == 1 && -s volumes ]]; then
      while IFS= read -r -d '' v; do
        rm -f -- "$v" && log "$(M deleted "$v")"
      done < volumes
    fi
  fi
elif (( rc == 1 )); then
  state=warning
  log "$(M warn)"
else
  state=error
  if [[ -n "$WRONGPW" ]]; then
    [[ -s "$DIR/hadpassword" ]] && log "$(M badpw)" || log "$(M needpw)"
    echo 1 > needpassword
    # Con la contraseña mal 7-Zip deja ficheros vacíos o a medias: si la carpeta
    # la hemos creado nosotros, la quitamos para no dejar basura.
    if [[ "$MODE" != t && "$(get created)" == 1 && -d "$DEST" ]]; then
      rm -rf -- "$DEST" && log "$(M cleaned "$DEST")"
    fi
  elif grep -qaiE 'missing volume|errno=2' log; then
    MISSING=1
    log "$(M missing)"
  else
    log "$(M rc "$rc")"
  fi
fi

date +%s > ended
setstate "$state"

if [[ "$DONOTIFY" == 1 && -x "$NOTIFY" ]]; then
  case $state in
    done)    "$NOTIFY" -e "$(M title)" -s "$(M n_done "$NAME")" -d "$([[ $MODE == t ]] && M n_test || M n_to "$DEST")" -i normal ;;
    warning) "$NOTIFY" -e "$(M title)" -s "$(M n_warn "$NAME")" -d "$(M n_warn_d)" -i warning ;;
    *)       "$NOTIFY" -e "$(M title)" -s "$(M n_err "$NAME")" -d "$(if [[ -n $WRONGPW ]]; then M n_pw; elif [[ -n $MISSING ]]; then M n_missing; else M rc "$rc"; fi)" -i alert ;;
  esac
fi
exit 0
