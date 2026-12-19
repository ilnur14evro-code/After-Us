# Flat row-major chunk. B brick, C concrete, M metal, D door.
building() {
    lots[($2/16)*2+$1/16]=1
    local l=$1 t=$2 r=$3 b=$4 mat=$5 door=$6 x y
    for ((x=l;x<=r;x++)); do
        tile[t*32+x]=$mat
        tile[b*32+x]=$mat
        if (((x-l)%3==2 && x<r)); then
            panes[t*32+x]=1 panes[b*32+x]=1
        fi
    done
    for ((y=t;y<=b;y++)); do
        tile[y*32+l]=$mat
        tile[y*32+r]=$mat
        if (((y-t)%3==2 && y<b && y!=(t+b)/2)); then
            panes[y*32+l]=2 panes[y*32+r]=2
        fi
    done
    tile[((t+b)/2)*32+door]=D
    # Two rooms off a central corridor
    for ((x=l+1;x<r;x++)); do
        (( x == (l+r)/2 )) && continue
        tile[(t+3)*32+x]=$mat
        tile[(b-3)*32+x]=$mat
    done
}

# Stable per-chunk stream, independent of visit order.
roll() {
    ((state=(1664525*state+1013904223)&4294967295, value=(state>>8)%$1))
}

generate() {
    local gx=$1 gy=$2 slot=$3 i k ox oy quadrant l r t b door mat state value
    local -a lots=() tile=() panes=() materials=(B C M)
    ((state=(seed ^ gx*73856093 ^ gy*19349663)&4294967295))
    if ((gx==0 && gy==0 && seed==19840614)); then
        building 2 3 12 13 C 12
        building 2 16 12 28 B 12
        building 19 2 29 14 B 19
        building 19 17 29 29 M 19
        for ((i=13;i<=17;i++)); do tile[11*32+i]=M; done
        tile[18*32+18]=C tile[18*32+17]=C tile[20*32+13]=M
    else
        # Reserve continuous streets at boundaries and between lots.
        for quadrant in 0 1 2 3; do
            roll 6
            ((value==0 && quadrant>0)) && continue
            roll 3; mat=${materials[value]}
            roll 3; ((l=2+16*(quadrant%2)+value))
            roll 2; ((r=13+16*(quadrant%2)-value))
            roll 2; ((t=2+16*(quadrant/2)+value))
            roll 2; ((b=13+16*(quadrant/2)-value))
            ((door=quadrant%2?l:r))
            building "$l" "$t" "$r" "$b" "$mat" "$door"
        done
    fi
    # Each slot owns a disjoint 32x32 patch in a 96x96 ring.
    for i in ${occupied[slot]}; do unset 'cells[i]' 'windows[i]'; done
    occupied[slot]=''
    ((ox=slot%3*32,oy=slot/3*32))
    for i in "${!tile[@]}"; do
        ((k=(oy+i/32)*96+ox+i%32))
        mat=${tile[i]}
        if [[ $mat == D && ${changes[$gx,$gy,$i]} == o ]]; then mat=o; fi
        cells[k]=$mat
        windows[k]=${panes[i]:-0}
        occupied[slot]+="$k "
    done
    stock_chunk "$gx" "$gy" "$slot"
    loaded[slot]=$gx,$gy
}

stream() {
    local gx gy slot
    ((cx=px>>15,cy=py>>15))
    for ((gy=cy-1;gy<=cy+1;gy++)); do
        for ((gx=cx-1;gx<=cx+1;gx++)); do
            ((slot=((gy%3+3)%3)*3+(gx%3+3)%3))
            [[ ${loaded[slot]} == "$gx,$gy" ]] || generate "$gx" "$gy" "$slot"
        done
    done
}

declare -A changes
street() {
    local id state
    load_bag
    cells=() windows=() loaded=() occupied=() changes=()
    if [[ -f $save ]]; then
        while read -r id state; do
            [[ $id =~ ^-?[0-9]+,-?[0-9]+,[0-9]+$ && $state =~ ^[Do]$ ]] && changes[$id]=$state
        done < "$save"
    fi
    stream
}

record_door() {
    local id="$(( $1>>5 )),$(( $2>>5 )),$(( ($2&31)*32+($1&31) ))"
    changes[$id]=$3
    if [[ $save ]]; then
        printf '%s %s\n' "$id" "$3" >> "$save" || save_error=1
    fi
}

# Stable world positions identify finds even after a ring slot is reused.
declare -A taken loot_at
item_name=(Water Ration Bandage Battery Hammer)
item_icon=(W R + B H)
item_mass=(550 340 60 120 820)

add_to_bag() {
    local id=$1 kind=$2
    [[ ${taken[$id]} ]] && return 0
    taken[$id]=1
    ((bag[kind]++,bag_count++,grams+=item_mass[kind]))
    return 0
}

load_bag() {
    local id kind
    taken=() loot_at=() bag=() grams=0 bag_count=0
    [[ -f $loot_save ]] || return 0
    while read -r id kind; do
        if [[ $id =~ ^-?[0-9]+,-?[0-9]+$ && $kind =~ ^[0-4]$ ]]; then
            add_to_bag "$id" "$kind"
        fi
    done < "$loot_save"
}

stock_chunk() {
    local gx=$1 gy=$2 slot=$3 n j x y kind old
    for ((n=0;n<5;n++)); do
        ((j=slot*5+n))
        if [[ ${loot_x[j]} ]]; then
            old=${loot_x[j]},${loot_y[j]}
            unset 'loot_at[$old]'
        fi
        unset 'loot_x[j]'  'loot_y[j]' 'loot_type[j]'
        if ((n==4)); then
            ((gx==0 && gy==0)) || continue
            x=15 y=22 kind=0
        else
            # One find in each occupied lot, in the central corridor.
            [[ ${lots[n]} ]] || continue
            ((x=gx*32+7+16*(n%2), y=gy*32+7+16*(n/2),
              kind=((seed+gx*31+gy*17+n*7)%5+5)%5))
        fi
        [[ ${taken[$x,$y]} ]] && continue
        loot_at[$x,$y]=$j
        loot_x[j]=$x loot_y[j]=$y loot_type[j]=$kind
    done
}
