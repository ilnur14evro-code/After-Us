SCALE=1024
CHUNK_SIZE=32
VIEW_DISTANCE=16
radius=192
px=15872
py=26112
angle=0
pitch=0
eye=1741
debug=0
paused=0
running=1
resize=1
dirty=1
mode=view
# Clockwise from north, 10 degrees per turn.
sine=(0 178 350 512 658 784 887 962 1008 1024 1008 962 887 784 658 512 350 178 0 -178 -350 -512 -658 -784 -887 -962 -1008 -1024 -1008 -962 -887 -784 -658 -512 -350 -178)

seed=${WORLD_SEED:-19840614}
[[ $seed =~ ^(0|[1-9][0-9]{0,8})$ ]] || { echo 'Invalid WORLD_SEED' >&2; exit 1; }
save=
loot_save=
watching=0

# Horizontal camera plane = 1024 * tan(FOV/2).
fov=${ASH_FOV:-90}
set_fov() {
    case $1 in
        70) PLANE=717 ;;
        80) PLANE=859 ;;
        90) PLANE=1024 ;;
        100) PLANE=1220 ;;
        *) echo "ASH_FOV: 70, 80, 90 or 100" >&2; return 1 ;;
    esac
    fov=$1
}
set_fov "$fov" || exit 1
brain_file=

explore_pct=20
helper_count=0
shared_steps=0
campaign=0
level=0
batch_size=6
