# Extraer archivos (Archive Extractor) para Unraid

Plugin para descomprimir archivos desde la interfaz web de Unraid, sin contenedores
ni terminal. Añade **Herramientas → Extraer archivos**.

- Formatos: RAR (también RAR5), ZIP, 7z, tar, tar.gz / tgz, tar.xz, tar.bz2, tar.zst,
  gz, xz, bz2, zst, ISO, CAB y el resto de formatos que lee 7-Zip.
- Multiparte: `.part1.rar`, `.rar` + `.r00`, `.7z.001` / `.zip.001`, `.zip` + `.z01`.
  Solo se ofrece la primera parte; las demás se leen solas.
- Contraseña opcional (no aparece en la lista de procesos ni se guarda al terminar).
- «Extraer aquí» con un clic, o «Extraer…» para elegir destino, subcarpeta, qué hacer con
  ficheros que ya existen, propietario `nobody:users`, notificación y borrado del original.
- Progreso en directo, log, cancelación, prueba de integridad y vista del contenido.

## Instalación

En **Plugins → Instalar plugin**, pega esta URL:

```
https://raw.githubusercontent.com/viktortrass/unraid-archive-extractor/main/archive.extractor.plg
```

Al instalarse descarga 7-Zip para Linux de la página oficial (GitHub de ip7z) y comprueba
su SHA256.

## Desarrollo

El `.plg` lleva dentro todos los ficheros de `src/`. Tras cambiar algo:

```
py build.py            # versión = fecha de hoy
```

## Licencia

MIT (ver `LICENSE`). 7-Zip es de Igor Pavlov, con licencia GNU LGPL y la restricción
de unRAR para el código de RAR: https://www.7-zip.org/license.txt
