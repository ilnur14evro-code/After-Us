#!/usr/bin/env bash
cd -- "${BASH_SOURCE[0]%/*}/.." || exit 1
PATH=/nonexistent
WORLD_SEED=19840614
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
[[ ${cells[22*96+12]} == o ]] || fail open
action 8; action 8; action 5
[[ ${cells[22*96+12]} == o ]] || fail crush
for ((n=0;n<5;n++)); do action w; done
((px<12*1024)) || fail entry
angle=9
action f
[[ ${cells[22*96+12]} == D ]] || fail close
action p; old=$px; action w
((old==px)) || fail pause
action p; action m; draw >/dev/null
[[ ${next[*]} == *'@'* ]] || fail map
action 0
((running==0)) || fail exit
echo 'PASS: DDA, 36 views, ASCII, collisions, doors, pause, map, exit'

# Walk straight down an open cross street past both ring boundaries.
px=512 py=512 angle=27 mode=view
stream
((${#loaded[@]}==9)) || fail cache
before="${cells[*]}"
for ((i=0;i<200;i++)); do action w; done
((cx==-3 && cy==0)) || fail west
cast
angle=9
for ((i=0;i<200;i++)); do action w; done
[[ ${cells[*]} == "$before" ]] || fail regeneration
angle=0
for ((i=0;i<6;i++)); do action w; done
((cy==-1)) || fail north
angle=18
for ((i=0;i<6;i++)); do action w; done
((cy==0)) || fail south
px=$((13*1024+512)) py=$((22*1024+512)) angle=27
action f
px=$((100*1024)); stream
px=$((13*1024+512)); stream
[[ ${cells[22*96+12]} == o ]] || fail persistence
seed=42; street
[[ ${cells[*]} != "$before" ]] || fail seed
key=$'\e'; decode_key <<< '[A'
[[ $key == w ]] || fail arrow
echo 'PASS: arrows, seed, streaming, negative coordinates, door reload'

seed=19840614
px=15872 py=23040 angle=27
street
cast
[[ ${material[24]} == D && ${strip[24]} != *' '* ]] || fail door_texture
py=$((21*1024+300))
cast
[[ ${material[24]} == B ]] && ((partial[24] && back_depth[24]>depth[24])) || fail pane
for ((i=0;i<15;i++)); do action w; done
((px>=13*1024+radius)) || fail glass_collision
for pitch in -4 0 4; do
    draw >/dev/null
    for ((j=1;j<=20;j++)); do
        row=${next[j]%$'\e[0m'}
        [[ ${#row} == 49 ]] || fail clipping
    done
done
px=15872 py=26112 pitch=0 angle=0
draw >/dev/null
start_view="${next[*]:1:20}"
action e; draw >/dev/null
[[ ${next[*]:1:20} != "$start_view" ]] || fail turn
action q; draw >/dev/null
[[ ${next[*]:1:20} == "$start_view" ]] || fail alignment
echo 'PASS: facade, glass collision, clipping, view alignment'

cols=62 rows=40
layout
check_key() {
    key=$'\e'
    decode_key <<< "$1"
    [[ $key == "$2" ]] || fail "input $1 expected '$2', got '$key'"
}
check_key '[A' w
check_key '[B' s
check_key '[C' d
check_key '[D' a
check_key 'OC' d
check_key 'OD' a
check_key '[<0;31;2M' q
check_key '[<0;32;39M' e
check_key '[<0;32;39m' ''
check_key '[<0;1;1M' ''
check_key '[<0;62;40M' ''
check_key '[<64;32;20M' ''
check_key '[M !"' q
check_key '[M >"' q
check_key '[M Z"' e
check_key '[M#Z"' ''
paused=1
check_key '[<0;15;15M' ''
paused=0 mode=map
check_key '[<0;15;15M' ''
mode=view
echo 'PASS: four movement arrows, SGR and legacy taps, release, scroll, HUD, pause, map'

# A bottle on the opening street, with a temporary wall in front of it.
cols=62 rows=40
layout
cells[24*96+15]=C
draw >/dev/null
[[ ${next[*]} != *'[W]'* ]] || fail occlusion
unset 'cells[24*96+15]'
draw >/dev/null
[[ ${next[*]} == *'[W]'* ]] || fail bottle
action f
((bag_count==0)) || fail range
for ((n=0;n<5;n++)); do action w; done
draw >/dev/null
[[ ${next[-1]} == *'take Water'* ]] || fail prompt
action f; action f
((bag_count==1 && grams==550)) || fail pickup
action i; old=$py; action w; draw >/dev/null
[[ $py == "$old" && ${next[*]} == *'550 g'* ]] || fail bag
action i
px=$((96*1024)); stream
px=15872; stream
if find_item; then fail respawn; fi
echo 'PASS: occlusion, pickup range, prompt, weight, inventory, no respawn'

# Agent observes only rendered rows; the HUD and color do not affect its inputs.
watching=1
RANDOM=42
brain_init
px=15872 py=26112 angle=0
street
cols=48 rows=22 NO_COLOR=
layout
draw >/dev/null
first=$signature
((${#first}==4*width)) || fail sgr_filter
NO_COLOR=1
draw >/dev/null
next[0]='unrelated HUD text'
observe_scene
[[ $signature == "$first" ]] || fail observation
watch_input p
watch_input tick
watch_input w
((steps==0 && paused)) || fail observer_pause
initial="${output[*]}"
watch_input n
draw >/dev/null
((steps==1 && updates==1 && paused)) || fail single_step
[[ $initial != "${output[*]}" ]] || fail learning
watch_input +
draw >/dev/null
((speed==3 && updates==1)) || fail speed
watch_input p
for ((i=0;i<8;i++)); do
    watch_input tick
    draw >/dev/null
    [[ $last_key == [wasdqef] ]] || fail controls
done
((updates==9 && steps==9)) || fail online_learning
watch_input 0
((running==0)) || fail observer_exit
echo 'PASS: screen inputs, pause, step, speed, neural weight updates, observer exit'

watching=0 running=1
# Exact hits at a shared corner must not leak light through either face.
cells=() windows=() px=512 py=512
rx=1024 ry=1024 limit=16384 probe=0
cells[1]=C
trace_ray
[[ $mat == C && $t == 512 ]] || fail corner_x
unset 'cells[1]'
cells[96]=B
trace_ray
[[ $mat == B && $t == 512 ]] || fail corner_y
cells=()
for ((i=0;i<32;i++)); do cells[8*96+i]=M; done
px=15872 py=512 angle=18
cols=63 rows=40
layout
for lens in 70 80 90 100; do
    set_fov "$lens"
    cast
    for ((i=0;i<width;i++)); do
        ((depth[i]==7680 && top[i]==top[31] && bottom[i]==bottom[31])) || fail flat_wall
    done
    ((projection*PLANE<=width*262144 && projection*PLANE>width*262144-PLANE)) || fail focal
done
set_fov 90
action '['; ((fov==80)) || fail zoom
action ']'; ((fov==90)) || fail widen
px=15872 py=24000 angle=0
street
action f; action i; action r
[[ ${grid[0]} == 1 && ${grid[1]} == 1 ]] || fail rotate
action e
((belt==1 && ${#grid[@]}==0)) || fail belt
action x
((bag_count==0 && grams==0)) || fail drop
action i; action f
((bag_count==1 && grams==550)) || fail recover
for ((i=0;i<28;i++)); do add_to_bag "$i,0" 2; done
if find_space 2 0; then fail capacity; fi
echo 'PASS: DDA corners, flat walls, FOV, rotate, belt, drop, re-pick, capacity'

# Optional disk tests in a caller-supplied empty scratch directory.
if [[ $1 && -d $1 && ! -e $1/brain.0 && ! -e $1/brain.1 && ! -e $1/items ]]; then
    brain_file=$1/brain
    brain_init
    history=()
    for ((i=0;i<128;i++)); do history[i]=$first; done
    learned=200
    brain_save || fail snapshot
    initial="${layer[*]} ${output[*]}"
    learned=205
    brain_save || fail snapshot2
    brain_init; brain_load
    [[ $learned == 205 && ${#history[@]} == 128 && "${layer[*]} ${output[*]}" == "$initial" ]] || fail restore
    printf 'partial\n' > "$brain_file.$memory_slot"
    brain_init; brain_load
    ((learned==200)) || fail fallback
    loot_save=$1/items
    printf '15,22 0\n' > "$loot_save"
    street
    action i; action r; action e; street
    ((belt==1 && grams==550)) || fail old_save
    action x; street
    ((bag_count==0)) || fail drop_reload
    action i; action f; street
    ((bag_count==1 && grams==550)) || fail pickup_reload
    echo 'PASS: neural checkpoints, fallback, old inventory, ground persistence'
fi

# The foreground is stationary for two complete training rounds. With all
# weights reset to zero, only output biases can change. This proves that
# helpers actually apply a broadcast, not just their original forked copy.
brain_file= save= loot_save=
watching=1 paused=0 running=1 dirty=1
helper_count=3 batch_size=6
brain_init
pool_start
trap pool_stop EXIT
pids=("${helper_pid[@]}")
((${#pids[@]}==3)) || fail helper_count
base_seed=$seed base_x=$px base_y=$py
for ((j=0;j<200;j++)); do layer[j]=0; done
for ((j=0;j<63;j++)); do output[j]=0; done
pool_tick
pool_collect 8 || fail worker_timeout
((contributors==3)) || fail missing_worker
for ((j=0;j<200;j++)); do ((summed[j]==0)) || fail stale_broadcast; done
# Force an exact, bounded update independent of random policies.
summed[0]=8 summed[200]=-8
layer[0]=9
pool_merge
((layer[0]==11 && output[0]==-2)) || fail merge
pool_send
pool_collect 8 || fail worker_timeout
pool_merge
((shared_steps==36 && sync_rounds==2 && lifetime_xp==36 && learned==0)) || fail parallel_rate
((seed==base_seed && px==base_x && py==base_y)) || fail worker_isolation
for i in 1 2 3; do ((received[i]==12)) || fail missed_round; done
watch_input p
pool_tick
((dispatched==2 && paused)) || fail worker_pause
pool_stop
trap - EXIT
for pid in "${pids[@]}"; do
    if kill -0 "$pid" 2>/dev/null; then fail helper_exit; fi
done
if [[ $1 && -d $1 && ! -e $1/batched.0 && ! -e $1/batched.1 && ! -e $1/legacy.0 ]]; then
    brain_file=$1/batched
    history[0]=$first
    brain_save || fail worker_snapshot
    brain_init; brain_load
    ((learned==0 && lifetime_xp==36)) || fail background_only_save
    lifetime_xp=54
    brain_save || fail next_round_save
    brain_init; brain_load
    ((lifetime_xp==54)) || fail newest_round
    printf 'ASH1 1\n%s\n%s\n%s\n%s\nEND 1\n' "${layer[*]}" "${output[*]}" "$first" "$first" > "$1/legacy.0"
    brain_file=$1/legacy
    brain_init; brain_load
    ((learned==1 && lifetime_xp==0)) || fail legacy_weights
fi
echo 'PASS: accelerated workers, two broadcasts, delta merge, pause, clean exit'

# An unobstructed horizontal view passes through the middle of glass.
watching=0 helper_count=0 paused=0 mode=view save= loot_save=
cols=49 rows=22 angle=27 px=15872 py=$((21*1024+300)) eye=1741
street
layout
cells[21*96+9]=C
cast
mid=$((horizon*width+24))
((depth[24]==2560 && back_depth[24]==5632)) || fail window_depth
[[ ! ${span_z[$mid]} && ${span_z[$((mid+4*width))]} ]] || fail window_opening
# A low barrier blocks the crouching sight line and remains solid on foot.
px=$((17*1024+512)) py=$((19*1024+512)) angle=0
cast
[[ ${material[24]} == L && ! ${span_z[$mid]} ]] || fail standing
action x; cast
[[ ${span_z[$mid]} ]] || fail crouching
old=$py
action j
((py==old)) || fail crouch_vault
action x
cells[17*96+17]=B
action j
((py==old)) || fail blocked_vault
unset 'cells[17*96+17]'
action w; action w
((py>>10==19)) || fail barrier_collision
action j
((py>>10==17)) || fail vault
rate_head=0 rate_tail=0 timestamps=()
frame_rate 1000000 1; frame_rate 1500000 1
((fps==2)) || fail rate
frame_rate 2000000 0
((fps==1)) || fail rolling
frame_rate 2500000 0
((fps==0)) || fail idle
for mode in view map bag; do
    draw >/dev/null
    [[ ${next[0]} == 'FPS   0 '* ]] || fail fps_position
done
mode=view watching=1
draw >/dev/null
[[ ${next[0]} == 'FPS   0 '* ]] || fail watch_fps
echo 'PASS: transparent windows, cover, crouch, vault, rolling FPS, HUD'

# Phone-sized observer, long sessions and a change of orientation.
brain_init
helper_pid=(1 2 3)
learned=208 last_key=a feedback=STILL speed=4 shared_steps=1638 sync_rounds=91
NO_COLOR= rows=22 cols=33
layout; draw >/dev/null
[[ ${next[-1]} == *'BG:3 XP:1638 SYNC:91'*'0:exit'* ]] || fail narrow_controls
expected_view="${next[*]:1:height}"
draw >/dev/null
[[ ${next[*]:1:height} == "$expected_view" && $frame == '' ]] || fail cached_frame
last_key=e; action e; draw >/dev/null
[[ ${next[*]:1:height} != "$expected_view" ]] || fail cached_turn
last_key=f; cached_rows[0]=BAD
draw >/dev/null
[[ ${next[1]} != BAD ]] || fail cached_interaction
learned=12345678 shared_steps=123456789 sync_rounds=1234567
for cols in 32 33 62 120; do
    layout; draw >/dev/null
    [[ ${next[-1]} == *'0:exit'* && ${next[0]} == *STILL* ]] || fail long_session
    for row in "${next[@]}"; do
        plain=${row//$'\e['+([0-9])m/}
        ((${#plain}==cols)) || fail "ANSI width $cols"
    done
done
echo 'PASS: phone HUD, scene cache, camera turn, interaction, ANSI resize'

# At eye height, sampling the same brick wall must select the same
# course even when the projected height changes by a fractional row.
watching=0 NO_COLOR=1 cols=33 rows=22 angle=0 pitch=0 eye=1741
cells=() windows=() loot_x=() rooms=()
px=$((15*1024+160))
cells[10*96+15]=B
layout
for distance in 1280 1900 2530; do
    py=$((11*1024+distance))
    draw >/dev/null
    row=${next[horizon+1]}
    [[ ${row:15:1} == '#' ]] || fail brick_course
done
echo 'PASS: facade sampling in world space'
