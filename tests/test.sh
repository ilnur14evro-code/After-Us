#!/usr/bin/env bash
cd -- "${BASH_SOURCE[0]%/*}/.." || exit 1
PATH=/nonexistent
source ./game.sh || exit 1
fail() { echo "FAIL $*" >&2; exit 1; }

cols=49 rows=22 NO_COLOR=1
layout
cast
(( depth[24]==13824 )) || fail "north depth ${depth[24]}"
[[ ${material[24]} == M ]] || fail roadblock
for ((angle=0;angle<36;angle++)); do
    draw >/dev/null || fail draw
    ((${#next[@]}==22)) || fail height
    for ((j=1;j<=20;j++)); do
        row=${next[j]%$'\e[0m'}
        [[ ${#row} == 49 && $row != *[![:print:]]* ]] || fail ASCII
    done
done
angle=27 py=$((22*1024+512))
for ((n=0;n<12;n++)); do action w; done
((px>=13*1024+radius)) || fail collision
action f
[[ ${cells[22*32+12]} == o ]] || fail open
action 8; action 8; action 5
[[ ${cells[22*32+12]} == o ]] || fail crush
for ((n=0;n<5;n++)); do action w; done
((px<12*1024)) || fail entry
angle=9
action f
[[ ${cells[22*32+12]} == D ]] || fail close
action p; old=$px; action w
((old==px)) || fail pause
action p; action m; draw >/dev/null
[[ ${next[*]} == *'@'* ]] || fail map
action 0
((running==0)) || fail exit
echo 'PASS: DDA, 36 views, ASCII, collisions, doors, pause, map, exit'
