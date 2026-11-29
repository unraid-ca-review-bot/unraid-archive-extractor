# Archive Extractor for Unraid / Extraer archivos para Unraid

**English** · [Español](#español)

Extract archives from the Unraid web UI, no containers or terminal needed. Adds
**Tools → Archive Extractor** and *Extract here / Extract… / View contents / Compress…* to the
right-click menu of the built-in file browser (Main/Shares → Browse).
The interface follows the Unraid language (English and Spanish).

- Formats: RAR (incl. RAR5), ZIP, 7z, tar, tar.gz / tgz, tar.xz, tar.bz2, tar.zst, gz, xz,
  bz2, zst, ISO, CAB and everything else 7-Zip can read.
- Multipart: `.part1.rar`, `.rar` + `.r00`, `.7z.001` / `.zip.001`, `.zip` + `.z01`.
  Only the first part is offered; the rest are read automatically.
- Optional password (never shown in the process list, removed when the job ends).
- Destination, subfolder, what to do with existing files, `nobody:users` owner,
  notification and optional deletion of the original after a clean extraction.
- Live progress, log, cancel, integrity test and contents view.
- Compress files and folders into .7z, .zip, .tar, .tar.gz, .tar.zst or .tar.xz: compression level,
  optional password (7z/zip, AES-256), hidden file names (7z) and split parts. (RAR can only be created by WinRAR.)

### Install

Plugins → Install Plugin, paste:

```
https://raw.githubusercontent.com/viktortrass/unraid-archive-extractor/main/archive.extractor.plg
```

On install it downloads the official 7-Zip for Linux (ip7z GitHub releases) and checks its SHA256.
Requires Unraid 6.12 or later (tested on 7.4.1). On 6.12 the right-click entries need the Dynamix File Manager
plugin; from 7.0 the file manager is built in. The right-click entries can be turned off on the plugin page.

### Support

Please open an issue: https://github.com/viktortrass/unraid-archive-extractor/issues

---

## Español

Descomprime archivos desde la interfaz web de Unraid, sin contenedores ni terminal. Añade
**Herramientas → Extraer archivos** y *Extraer aquí / Extraer… / Ver contenido / Comprimir…* al clic
derecho del explorador de Unraid (Main/Shares → Browse). La interfaz sale en el idioma de Unraid.

- Formatos: RAR (también RAR5), ZIP, 7z, tar, tar.gz / tgz, tar.xz, tar.bz2, tar.zst, ISO, CAB
  y el resto de formatos que lee 7-Zip.
- Multiparte: `.part1.rar`, `.rar` + `.r00`, `.7z.001` / `.zip.001`, `.zip` + `.z01`.
- Contraseña opcional, destino, subcarpeta, propietario `nobody:users`, notificación y borrado
  opcional del original. Progreso, log, cancelación, prueba de integridad y vista del contenido.
- Comprimir ficheros y carpetas en .7z, .zip, .tar, .tar.gz, .tar.zst o .tar.xz, con nivel de compresión,
  contraseña (7z/zip), nombres ocultos (7z) y partes.

Instalación: la misma URL de arriba en **Plugins → Instalar plugin**.

## Development / Desarrollo

`src/` holds the files; `py build.py [version]` builds `archive.extractor.plg` with them inline.
`archive.extractor.xml` and `ca_profile.xml` are the Community Applications files; `tools/make_icon.py` draws `icon.png`.
Texts live in `src/include/i18n.php` (web) and `src/scripts/extract.sh` (log and notifications).

## License / Licencia

MIT (see `LICENSE`). 7-Zip is by Igor Pavlov, GNU LGPL with the unRAR restriction:
https://www.7-zip.org/license.txt
