#!/bin/bash
# Archive Extractor for Unraid: runs one extraction, test or compression job.
# Usage: extract.sh <job-id>
# api.php leaves the parameters in /var/run/archive.extractor/jobs/<id>/params
# (one KEY=base64-value line per parameter).

PLUGIN=archive.extractor
BIN=/usr/local/emhttp/plugins/$PLUGIN/bin/7zz
NOTIFY=/usr/local/emhttp/webGui/scripts/notify

JOB="$1"
DIR="/var/run/$PLUGIN/jobs/$JOB"
[[ "$JOB" =~ ^[A-Za-z0-9-]+$ && -d "$DIR" ]] || exit 1
cd "$DIR" || exit 1

get() { grep -m1 "^$1=" params | cut -d= -f2- | base64 -d 2>/dev/null; }
log() { printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*" >> log; }
setstate() { printf '%s\n' "$1" > state.tmp && mv -f state.tmp state; }

ARCHIVE=$(get archive)
DEST=$(get dest)
MODE=$(get mode)            # x = extract, t = test, c = compress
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
    [n_missing]="Falta alguna parte del archivo"
    [compressing]="Comprimiendo en %s" [source]="Origen: %s" [c_ok]="Compresión terminada: %s (%s)"
    [c_removed]="Quitado el archivo a medias." [n_c_to]="Creado %s")
else
  MSG=([title]="Archive Extractor" [noarchive]="ERROR: the archive does not exist: %s" [nobin]="ERROR: the 7-Zip binary is missing (%s). Reinstall the plugin."
    [testing]="Testing %s" [extracting]="Extracting %s" [dest]="Destination: %s" [nodest]="ERROR: could not create the destination folder"
    [cancelled]="Cancelled by the user." [testok]="Test passed: the archive is OK." [ok]="Extraction finished successfully."
    [deleted]="Deleted: %s" [warn]="Finished with warnings (check the log). Nothing was deleted."
    [badpw]="ERROR: wrong password." [needpw]="ERROR: the archive is password protected." [cleaned]="Removed the incomplete folder %s"
    [missing]="ERROR: a part of the archive is missing (incomplete download?)." [rc]="ERROR: 7-Zip exited with code %s."
    [n_done]="Done: %s" [n_test]="Test passed" [n_to]="Extracted to %s" [n_warn]="Warnings: %s"
    [n_warn_d]="Check the log in Tools > Archive Extractor" [n_err]="Error: %s" [n_pw]="Wrong or missing password"
    [n_missing]="A part of the archive is missing"
    [compressing]="Compressing into %s" [source]="Source: %s" [c_ok]="Compression finished: %s (%s)"
    [c_removed]="Removed the incomplete archive." [n_c_to]="Created %s")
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

# ---------------------------------------------------------------- compression
# ARCHIVE is the file to create; "sources" holds the names (NUL separated)
# relative to BASE. api.php has already made sure ARCHIVE does not exist.
if [[ "$MODE" == c ]]; then
  OUT="$ARCHIVE"; BASE=$(get base); FORMAT=$(get format); LEVEL=$(get level); SPLIT=$(get split)
  mapfile -d '' SRC < sources
  fail() { echo 2 > exitcode; date +%s > ended; setstate error; exit 1; }
  [[ -x "$BIN" ]] || { log "$(M nobin "$BIN")"; fail; }
  [[ -d "$BASE" ]] || { log "$(M noarchive "$BASE")"; fail; }
  log "$(M compressing "$OUT")"
  for s in "${SRC[@]}"; do log "$(M source "$BASE/$s")"; done
  mkdir -p -- "$(dirname -- "$OUT")" || { log "$(M nodest)"; fail; }
  case "$LEVEL" in store) MX=0 ;; fast) MX=1 ;; max) MX=9 ;; *) MX=5 ;; esac

  case "$FORMAT" in
    7z|zip)
      opts=(-t"$FORMAT" -mx"$MX" -bb1 -bsp1 -bso1 -bse1 -y)
      [[ -n "$SPLIT" ]] && opts+=(-v"$SPLIT")
      if [[ -s hadpassword ]]; then
        opts+=(-p)   # 7-Zip reads it (twice) from stdin
        [[ "$FORMAT" == 7z && "$(get encnames)" == 1 ]] && opts+=(-mhe=on)
        [[ "$FORMAT" == zip ]] && opts+=(-mem=AES256)
      fi
      ( cd "$BASE" && exec "$BIN" a "${opts[@]}" -- "$OUT" "${SRC[@]}" ) < "$PASSIN" 2>&1 | filter
      rc=${PIPESTATUS[0]}
      ;;
    tar*)
      case "$FORMAT:$LEVEL" in
        tar:*)          COMP=(cat) ;;
        tar.gz:max)     COMP=(gzip -9) ;;
        tar.gz:normal)  COMP=(gzip -6) ;;
        tar.gz:*)       COMP=(gzip -1) ;;
        tar.zst:max)    COMP=(zstd -T0 -q -19) ;;
        tar.zst:normal) COMP=(zstd -T0 -q -3) ;;
        tar.zst:*)      COMP=(zstd -T0 -q -1) ;;
        tar.xz:max)     COMP=(xz -T0 -9) ;;
        tar.xz:normal)  COMP=(xz -T0 -6) ;;
        tar.xz:*)       COMP=(xz -T0 -1) ;;
        *) log "$(M rc 7)"; fail ;;
      esac
      # GNU tar has no percentage: it reports a checkpoint every 512 records
      # (5 MiB) and we turn that into "NN%" against the total size.
      TOTAL=$(cd "$BASE" && du -scb -- "${SRC[@]}" 2>/dev/null | tail -1 | cut -f1)
      ( while sleep 1; do
          cp=$(cat "$DIR/tarcp" 2>/dev/null)
          if [[ -n "$cp" && "${TOTAL:-0}" -gt 0 ]]; then
            p=$(( cp * 5242880 * 100 / TOTAL )); (( p > 99 )) && p=99
            echo " $p%" > "$DIR/progress"
          fi
        done ) &
      PROG=$!
      tar -C "$BASE" --checkpoint=512 --checkpoint-action=exec="echo \$TAR_CHECKPOINT > $DIR/tarcp" \
          -cf - -- "${SRC[@]}" 2>> log | "${COMP[@]}" > "$OUT"
      st=("${PIPESTATUS[@]}")
      kill "$PROG" 2>/dev/null
      rc=${st[0]}; (( st[1] != 0 )) && rc=2
      ;;
  esac
  sleep 0.3
  rm -f password
  echo "$rc" > exitcode

  if (( cancelled )) || [[ -f cancel ]] || (( rc >= 2 )); then
    rm -f -- "$OUT" "$OUT".[0-9][0-9][0-9]
    if (( cancelled )) || [[ -f cancel ]]; then
      log "$(M cancelled)"; state=cancelled
    else
      log "$(M rc "$rc")"; log "$(M c_removed)"; state=error
    fi
  else
    [[ "$CHOWN" == 1 ]] && chown nobody:users -- "$OUT" "$OUT".[0-9][0-9][0-9] 2>/dev/null
    SIZE=$(du -chb -- "$OUT" "$OUT".[0-9][0-9][0-9] 2>/dev/null | tail -1 | cut -f1 | numfmt --to=iec 2>/dev/null)
    if (( rc == 0 )); then state=done; log "$(M c_ok "$OUT" "$SIZE")"; else state=warning; log "$(M warn)"; fi
  fi
  date +%s > ended
  setstate "$state"
  if [[ "$DONOTIFY" == 1 && -x "$NOTIFY" ]]; then
    case $state in
      done)      "$NOTIFY" -e "$(M title)" -s "$(M n_done "$NAME")" -d "$(M n_c_to "$OUT")" -i normal ;;
      warning)   "$NOTIFY" -e "$(M title)" -s "$(M n_warn "$NAME")" -d "$(M n_warn_d)" -i warning ;;
      error)     "$NOTIFY" -e "$(M title)" -s "$(M n_err "$NAME")" -d "$(M rc "$rc")" -i alert ;;
    esac
  fi
  exit 0
fi

# ---------------------------------------------------------------- extraction / test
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
    # The names come from the archive: skip "." and "..", and only chown a
    # path that really is inside DEST.
    REALDEST=$(realpath -- "$DEST")
    grep -a '^- ' log | cut -c3- | cut -d/ -f1 | sort -u | while IFS= read -r top; do
      [[ -n "$top" && "$top" != . && "$top" != .. && -e "$DEST/$top" ]] || continue
      [[ "$(realpath -- "$DEST/$top")" == "$REALDEST"/* ]] || continue
      chown -R nobody:users -- "$DEST/$top" 2>/dev/null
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
