#!/bin/bash
# Archive Extractor for Unraid: runs one extraction or test job.
# Usage: extract.sh <job-id>
# api.php leaves the parameters in /tmp/archive.extractor/jobs/<id>/params
# (one KEY=base64-value line per parameter).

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
MODE=$(get mode)            # x = extract, t = test
OVERWRITE=$(get overwrite)  # skip | overwrite | rename
CHOWN=$(get chown)          # 1 = set owner nobody:users
DELETE=$(get delete)        # 1 = delete the archive and its parts if all went well
DONOTIFY=$(get notify)      # 1 = Unraid notification when finished
TARPIPE=$(get tarpipe)      # 1 = .tar.gz/.tar.xz/... in a single pass
NAME=$(basename "$ARCHIVE")

# Messages in the webGUI language (passed by api.php): M key [printf arguments]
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

# Splits the 7-Zip progress ("NN% ..." lines, redrawn with \b) from the rest of the output.
filter() {
  # gawk splits on \b, \r and \n itself (piping through tr would buffer the progress).
  awk -v RS='[\b\r\n]+' -v P="$DIR/progress" -v L="$DIR/log" '
    /^[ \t]*[0-9]+%/ { print > P; close(P); next }
    /^[ \t]*$/ { next }
    { print >> L; fflush(L) }'
}

# The password never goes on the command line (ps would show it): 7-Zip asks
# for it on stdin and we feed it from the "password" file.
# With no password we feed an empty line, so an encrypted archive fails at
# once with "Wrong password" instead of waiting forever.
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
    # Decompress and unpack the .tar at the same time (no intermediate .tar left behind).
    "$BIN" x -so -bsp2 -bse2 "$ARCHIVE" < "$PASSIN" 2> >(filter) \
      | "$BIN" x -si -ttar -y -bb1 -bsp0 -bso1 -bse1 $AO -o"$DEST" 2>&1 | filter
    st=("${PIPESTATUS[@]}")
    rc=${st[0]}; (( st[1] > rc )) && rc=${st[1]}
  else
    "$BIN" x -y -bb1 -bsp1 -bso1 -bse1 $AO -o"$DEST" "$ARCHIVE" < "$PASSIN" 2>&1 | filter
    rc=${PIPESTATUS[0]}
  fi
fi
sleep 0.3   # let the filter finish writing

rm -f password
echo "$rc" > exitcode

if (( cancelled )) || [[ -f cancel ]]; then
  log "$(M cancelled)"
  date +%s > ended; setstate cancelled; exit 0
fi

# Owner nobody:users, as Unraid expects on shares.
if [[ "$MODE" != t && "$CHOWN" == 1 && $rc -le 1 ]]; then
  if [[ "$(get subfolder)" == 1 || "$(get created)" == 1 ]]; then
    chown -R nobody:users -- "$DEST" 2>/dev/null
  else
    # Only what came out of the archive (top level of each extracted path).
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
    # With a wrong password 7-Zip leaves empty or partial files: if we created
    # the folder ourselves, remove it so no junk is left behind.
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
