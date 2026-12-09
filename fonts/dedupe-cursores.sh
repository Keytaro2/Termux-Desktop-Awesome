#!/bin/bash
# Reemplaza cursores idénticos por enlaces simbólicos (los cursores de tema suelen ser alias)
cd "$(dirname "$0")" || exit 1
for d in Bibata-Material-Cloud-Light capitaine-cursors-light; do
  [ -d "$d/cursors" ] || continue
  ( cd "$d/cursors" || exit
    declare -A seen
    n=0
    for f in *; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      h=$(md5sum "$f" | cut -d' ' -f1)
      if [ -n "${seen[$h]}" ]; then rm -f "$f"; ln -s "${seen[$h]}" "$f"; n=$((n+1)); else seen[$h]=$f; fi
    done
    echo "$d: $n duplicados -> symlinks" )
done
du -sh Bibata-Material-Cloud-Light capitaine-cursors-light
