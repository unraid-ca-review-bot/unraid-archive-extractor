"""Builds archive.extractor.plg from src/ (everything goes inline in the .plg except 7-Zip).

Usage:  py build.py [version]      (default: today's date, YYYY.MM.DD)
"""
import datetime
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent
NAME = "archive.extractor"
AUTHOR = "viktortrass"
REPO = "viktortrass/unraid-archive-extractor"
BRANCH = "main"

# Official 7-Zip for Linux (https://www.7-zip.org/download.html).
SZ_VERSION = "26.06"
SZ_FILE = "7z2606-linux-x64.tar.xz"
SZ_URL = f"https://github.com/ip7z/7zip/releases/download/{SZ_VERSION}/{SZ_FILE}"
SZ_SHA256 = "2b539cf067b2ad48e1baa5093dbaa8818b73542d1222a0ffde9dc5f2922ea62e"

EMHTTP = f"/usr/local/emhttp/plugins/{NAME}"
PLGPATH = f"/boot/config/plugins/{NAME}"

# file in src/ -> installed path and mode
FILES = [
    ("ArchiveExtractor.page", f"{EMHTTP}/ArchiveExtractor.page", None),
    ("ArchiveExtractorMenu.page", f"{EMHTTP}/ArchiveExtractorMenu.page", None),
    ("include/api.php", f"{EMHTTP}/include/api.php", None),
    ("include/i18n.php", f"{EMHTTP}/include/i18n.php", None),
    ("scripts/extract.sh", f"{EMHTTP}/scripts/extract.sh", "0755"),
]


def main():
    version = sys.argv[1] if len(sys.argv) > 1 else datetime.date.today().strftime("%Y.%m.%d")
    changes = (ROOT / "CHANGES.md").read_text(encoding="utf-8").strip()
    parts = []
    for src, dest, mode in FILES:
        text = (ROOT / "src" / src).read_text(encoding="utf-8").replace("\r\n", "\n")
        if "]]>" in text:
            sys.exit(f"{src} contains ']]>' and would break the CDATA")
        attr = f' Mode="{mode}"' if mode else ""
        parts.append(f'<FILE Name="{dest}"{attr}>\n<INLINE><![CDATA[\n{text}]]></INLINE>\n</FILE>\n')

    plg = f"""<?xml version='1.0' standalone='yes'?>
<!DOCTYPE PLUGIN [
<!ENTITY name      "{NAME}">
<!ENTITY author    "{AUTHOR}">
<!ENTITY version   "{version}">
<!ENTITY launch    "Tools/ArchiveExtractor">
<!ENTITY gitURL    "https://raw.githubusercontent.com/{REPO}/{BRANCH}">
<!ENTITY pluginURL "&gitURL;/&name;.plg">
<!ENTITY plgPATH   "{PLGPATH}">
<!ENTITY emhttp    "{EMHTTP}">
<!ENTITY szFile    "{SZ_FILE}">
]>

<PLUGIN name="&name;" author="&author;" version="&version;" launch="&launch;"
        pluginURL="&pluginURL;" min="6.12.0" icon="file-archive-o"
        support="https://github.com/{REPO}/issues">

<CHANGES>
{changes}
</CHANGES>

<!-- Unraid does not overwrite existing files: remove the previous version first. -->
<FILE Run="/bin/bash">
<INLINE>
rm -rf "&emhttp;"
</INLINE>
</FILE>

<!-- 7-Zip for Linux (official static binary, LGPL + unRAR restriction). -->
<FILE Name="&plgPATH;/&szFile;">
<URL>{SZ_URL}</URL>
<SHA256>{SZ_SHA256}</SHA256>
</FILE>

{''.join(parts)}
<FILE Run="/bin/bash">
<INLINE>
T=$(mktemp -d)
if ! tar -xJf "&plgPATH;/&szFile;" -C "$T" 7zzs License.txt; then
  echo "Could not unpack 7-Zip"; rm -rf "$T"; exit 1
fi
mkdir -p "&emhttp;/bin"
install -m 0755 "$T/7zzs" "&emhttp;/bin/7zz"
install -m 0644 "$T/License.txt" "&emhttp;/bin/7-Zip-License.txt"
rm -rf "$T"
chmod -R u=rwX,go=rX "&emhttp;"
chmod 0755 "&emhttp;/scripts/extract.sh" "&emhttp;/bin/7zz"
find "&plgPATH;" -maxdepth 1 -name '7z*-linux-x64.tar.xz' ! -name "&szFile;" -delete
echo ""
echo "Archive Extractor &version; installed ($("&emhttp;/bin/7zz" | sed -n 2p))."
echo "Open it from Tools > Archive Extractor (Herramientas > Extraer archivos)."
echo ""
</INLINE>
</FILE>

<FILE Run="/bin/bash" Method="remove">
<INLINE>
pkill -f "&emhttp;/scripts/extract.sh"
rm -rf "&emhttp;" /var/run/&name; "&plgPATH;"
echo "Archive Extractor removed."
</INLINE>
</FILE>

</PLUGIN>
"""
    out = ROOT / f"{NAME}.plg"
    out.write_text(plg, encoding="utf-8", newline="\n")
    print(f"{out.name} {version} built")


if __name__ == "__main__":
    main()
