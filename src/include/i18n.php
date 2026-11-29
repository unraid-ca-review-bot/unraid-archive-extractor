<?php
/* Archive Extractor: English and Spanish texts.
 * The Unraid webGUI language is used (es_* -> Spanish, anything else -> English).
 * To add a language: copy the 'en' block, translate it and add its code in ae_lang(). */

/* Plugin settings, stored on the flash drive so they survive reboots. */
const AE_CFG = '/boot/config/plugins/archive.extractor/archive.extractor.cfg';
function ae_cfg() {
  $c = is_file(AE_CFG) ? (@parse_ini_file(AE_CFG) ?: []) : [];
  return ['CONTEXT_MENU' => ($c['CONTEXT_MENU'] ?? 'yes') === 'no' ? 'no' : 'yes'];
}
function ae_cfg_save($cfg) {
  $txt = '';
  foreach ($cfg as $k => $v) $txt .= $k . '="' . preg_replace('/[^a-z0-9]/i', '', $v) . "\"\n";
  @mkdir(dirname(AE_CFG), 0777, true);
  return file_put_contents(AE_CFG, $txt) !== false;
}

function ae_lang($locale = null) {
  if ($locale === null) $locale = $GLOBALS['locale'] ?? ($_SESSION['locale'] ?? '');
  $l = strtolower(substr((string)$locale, 0, 2));
  return in_array($l, ['es'], true) ? $l : 'en';
}

function ae_strings($lang) {
  static $S = [
    'en' => [
      'title' => 'Archive Extractor',
      'no7z' => '7-Zip is missing.', 'no7z_hint' => 'Reinstall the plugin from Plugins to download it.',
      'up' => 'Up', 'go' => 'Go', 'refresh' => 'Refresh', 'only_arch' => 'Only folders and archives',
      'col_name' => 'Name', 'col_size' => 'Size', 'col_date' => 'Date', 'loading' => 'Loading…',
      'jobs' => 'Jobs', 'clear' => 'Clear finished',
      'no_jobs' => 'No jobs yet. Click “Extract here” or “Extract…” on an archive.',
      'multipart' => 'multipart', 'volume' => 'part',
      'extract_here' => 'Extract here', 'extract_here_tip' => 'Extract into a subfolder next to the archive',
      'extract_opts' => 'Extract…', 'contents_tip' => 'View contents',
      'too_many' => 'Too many items: only the first 20,000 are shown.',
      'empty_dir' => 'No folders or archives here.',
      'st_queued' => 'Queued', 'st_running' => 'Extracting', 'st_testing' => 'Testing', 'st_done' => 'Finished',
      'st_test_ok' => 'Test passed', 'st_warning' => 'Finished with warnings', 'st_error' => 'Error', 'st_cancelled' => 'Cancelled',
      'integrity' => 'Integrity test',
      'cancel' => 'Cancel', 'set_password' => 'Enter password', 'log' => 'Log', 'hide_log' => 'Hide log', 'remove_tip' => 'Remove from list',
      'dlg_title' => 'Extract “%s”', 'dest' => 'Destination', 'choose' => 'Browse…',
      'subfolder' => 'Create a subfolder named after the archive', 'will_extract' => 'Will extract to: %s',
      'password' => 'Password', 'pw_placeholder' => 'Only if the archive has one', 'show' => 'Show',
      'exists' => 'If a file already exists', 'ow_skip' => 'Keep it (skip)', 'ow_overwrite' => 'Overwrite it',
      'ow_rename' => 'Save the new one under another name',
      'options' => 'Options', 'opt_chown' => 'Set owner to nobody:users (the usual for shares)',
      'opt_notify' => 'Send an Unraid notification when finished',
      'opt_delete' => 'Delete the archive (and all its parts) if extraction succeeds',
      'parts' => 'Archive with %s parts: all of them will be read automatically.',
      'test' => 'Test', 'test_tip' => 'Check the archive without extracting anything', 'extract' => 'Extract',
      'confirm_delete' => 'When it finishes without errors, the original archive and all its parts will be deleted. Continue?',
      'no_subfolders' => 'No subfolders',
      'contents_title' => 'Contents of “%s”', 'reading' => 'Reading…', 'close' => 'Close',
      'contents_summary' => '%s files, %s in total', 'first1000' => ' (only the first 1000 are listed)',
      'encrypted' => 'Encrypted', 'view' => 'View', 'comm_error' => 'Communication error (%s)',
      'section' => 'Archive', 'extracting' => 'Extracting…', 'extracting_to' => 'Extracting to<br><b>%s</b>',
      'view_progress' => 'View progress',
      'opt_context' => 'Show in the right-click menu of the Unraid file browser',
      'compress' => 'Compress…', 'compress_sel' => 'Compress selected', 'compress_tip' => 'Create an archive with this',
      'c_title' => 'Compress “%s”', 'c_title_n' => 'Compress %s items', 'c_name' => 'Archive name', 'c_dest' => 'Save in',
      'c_format' => 'Format', 'c_level' => 'Compression', 'lv_store' => 'None (store only)', 'lv_fast' => 'Fast',
      'lv_normal' => 'Normal', 'lv_max' => 'Maximum (slow)', 'c_split' => 'Split into parts', 'sp_none' => 'No',
      'sp_custom' => 'Other size (e.g. 2g, 500m)', 'c_encnames' => 'Also hide the file names (7z only)',
      'c_pw_hint' => 'Leave it empty for no password', 'c_pw_na' => 'Passwords only work with 7z and zip',
      'c_will' => 'Will create: %s', 'c_go' => 'Compress', 'st_compressing' => 'Compressing', 'c_zip_note' => 'AES-256 encryption: open it with 7-Zip, WinRAR or macOS/Linux tools.',
      'bad_source' => 'Invalid file or folder to compress', 'same_folder' => 'Everything you compress together must be in the same folder',
      'bad_name' => 'Invalid archive name', 'dest_inside' => 'The archive cannot be saved inside the folder you are compressing',
      // API
      'bad_folder' => 'Invalid folder (it must be inside /mnt)', 'cant_read_dir' => 'Cannot read the folder',
      'bad_archive' => 'Invalid archive', 'enc_list' => "The archive's file list is encrypted: enter the password.",
      'cant_read' => 'Could not read it: %s', 'no7z_api' => '7-Zip is missing: reinstall the plugin',
      'bad_dest' => 'Invalid destination (it must be inside /mnt)',
      'root_dest' => "Don't extract straight into the root of /mnt: pick a folder or a share",
      'bad_job' => 'Invalid job', 'job_gone' => 'The job no longer exists', 'unknown' => 'Unknown action',
    ],
    'es' => [
      'title' => 'Extraer archivos',
      'no7z' => 'Falta 7-Zip.', 'no7z_hint' => 'Reinstala el plugin desde Plugins para que se descargue.',
      'up' => 'Subir', 'go' => 'Ir', 'refresh' => 'Actualizar', 'only_arch' => 'Solo carpetas y comprimidos',
      'col_name' => 'Nombre', 'col_size' => 'Tamaño', 'col_date' => 'Fecha', 'loading' => 'Cargando…',
      'jobs' => 'Trabajos', 'clear' => 'Quitar terminados',
      'no_jobs' => 'Todavía no hay trabajos. Pulsa «Extraer aquí» o «Extraer…» en un archivo.',
      'multipart' => 'multiparte', 'volume' => 'volumen',
      'extract_here' => 'Extraer aquí', 'extract_here_tip' => 'Extraer en una subcarpeta junto al archivo',
      'extract_opts' => 'Extraer…', 'contents_tip' => 'Ver contenido',
      'too_many' => 'Hay demasiados elementos: solo se muestran los primeros 20.000.',
      'empty_dir' => 'No hay carpetas ni archivos comprimidos aquí.',
      'st_queued' => 'En cola', 'st_running' => 'Extrayendo', 'st_testing' => 'Probando', 'st_done' => 'Terminado',
      'st_test_ok' => 'Prueba correcta', 'st_warning' => 'Terminado con avisos', 'st_error' => 'Error', 'st_cancelled' => 'Cancelado',
      'integrity' => 'Prueba de integridad',
      'cancel' => 'Cancelar', 'set_password' => 'Poner contraseña', 'log' => 'Log', 'hide_log' => 'Ocultar log', 'remove_tip' => 'Quitar de la lista',
      'dlg_title' => 'Extraer «%s»', 'dest' => 'Destino', 'choose' => 'Elegir…',
      'subfolder' => 'Crear una subcarpeta con el nombre del archivo', 'will_extract' => 'Se extraerá en: %s',
      'password' => 'Contraseña', 'pw_placeholder' => 'Solo si el archivo la tiene', 'show' => 'Mostrar',
      'exists' => 'Si un fichero ya existe', 'ow_skip' => 'No tocarlo (saltar)', 'ow_overwrite' => 'Sobrescribirlo',
      'ow_rename' => 'Guardar el nuevo con otro nombre',
      'options' => 'Opciones', 'opt_chown' => 'Dejar los ficheros como nobody:users (lo normal en los shares)',
      'opt_notify' => 'Avisar con una notificación de Unraid al terminar',
      'opt_delete' => 'Borrar el archivo (y todos sus volúmenes) si se extrae sin errores',
      'parts' => 'Archivo de %s partes: se leerán todas automáticamente.',
      'test' => 'Probar', 'test_tip' => 'Comprobar que el archivo está bien sin extraer nada', 'extract' => 'Extraer',
      'confirm_delete' => 'Al terminar sin errores se borrará el archivo original y todas sus partes. ¿Seguir?',
      'no_subfolders' => 'Sin subcarpetas',
      'contents_title' => 'Contenido de «%s»', 'reading' => 'Leyendo…', 'close' => 'Cerrar',
      'contents_summary' => '%s ficheros, %s en total', 'first1000' => ' (solo se listan los primeros 1000)',
      'encrypted' => 'Cifrado', 'view' => 'Ver', 'comm_error' => 'Error de comunicación (%s)',
      'section' => 'Comprimido', 'extracting' => 'Extrayendo…', 'extracting_to' => 'Se está extrayendo en<br><b>%s</b>',
      'view_progress' => 'Ver progreso',
      'opt_context' => 'Mostrar en el clic derecho del explorador de Unraid',
      'compress' => 'Comprimir…', 'compress_sel' => 'Comprimir seleccionados', 'compress_tip' => 'Crear un archivo comprimido con esto',
      'c_title' => 'Comprimir «%s»', 'c_title_n' => 'Comprimir %s elementos', 'c_name' => 'Nombre del archivo', 'c_dest' => 'Guardar en',
      'c_format' => 'Formato', 'c_level' => 'Compresión', 'lv_store' => 'Ninguna (solo guardar)', 'lv_fast' => 'Rápida',
      'lv_normal' => 'Normal', 'lv_max' => 'Máxima (lenta)', 'c_split' => 'Dividir en partes', 'sp_none' => 'No',
      'sp_custom' => 'Otro tamaño (p. ej. 2g, 500m)', 'c_encnames' => 'Ocultar también los nombres de los ficheros (solo 7z)',
      'c_pw_hint' => 'Déjala vacía para no poner contraseña', 'c_pw_na' => 'La contraseña solo funciona con 7z y zip',
      'c_will' => 'Se creará: %s', 'c_go' => 'Comprimir', 'st_compressing' => 'Comprimiendo', 'c_zip_note' => 'Cifrado AES-256: se abre con 7-Zip, WinRAR o las herramientas de macOS/Linux.',
      'bad_source' => 'Fichero o carpeta no válido para comprimir', 'same_folder' => 'Todo lo que comprimas junto tiene que estar en la misma carpeta',
      'bad_name' => 'Nombre de archivo no válido', 'dest_inside' => 'El archivo no se puede guardar dentro de la carpeta que estás comprimiendo',
      // API
      'bad_folder' => 'Carpeta no válida (tiene que estar dentro de /mnt)', 'cant_read_dir' => 'No se puede leer la carpeta',
      'bad_archive' => 'Archivo no válido', 'enc_list' => 'El archivo tiene la lista de ficheros cifrada: escribe la contraseña.',
      'cant_read' => 'No se pudo leer: %s', 'no7z_api' => 'Falta 7-Zip: reinstala el plugin',
      'bad_dest' => 'Destino no válido (tiene que estar dentro de /mnt)',
      'root_dest' => 'No extraigas directamente en la raíz de /mnt: elige una carpeta o un share',
      'bad_job' => 'Trabajo no válido', 'job_gone' => 'El trabajo ya no existe', 'unknown' => 'Acción desconocida',
    ],
  ];
  return $S[$lang] ?? $S['en'];
}

/* Translated text; each %s is replaced by the arguments in order. */
function ae_t($lang, $key, ...$args) {
  $s = ae_strings($lang)[$key] ?? ae_strings('en')[$key] ?? $key;
  return $args ? vsprintf($s, $args) : $s;
}
