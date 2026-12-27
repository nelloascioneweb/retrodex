# Solo lettura: fotografa le cartelle dei salvataggi di Retrodex sull'emulatore.
cd /data/data/io.github.nelloascioneweb.retrodex/files || exit 1
echo "== save-folders.txt"; cat save-folders.txt 2>/dev/null || echo "(non c'e')"
echo "== giochi"; find games -name Game.ini
for k in saves save-backups art; do
  echo "== $k"
  find $k -type f 2>/dev/null | sort | while read -r f; do
    echo "$(sha256sum "$f" | cut -c1-12) $(stat -c '%s %Y' "$f") $f"
  done
done
echo "== contatori"
for f in saves/*/Game.rxdata; do echo "$f: $(cat "$f")"; done
