direction() {
    (( dx=sine[angle], dy=-sine[(angle+9)%36] ))
    return 0
}

clear_at() {
    local x y
    for x in $((($1-radius)>>10)) $((($1+radius)>>10)); do
        for y in $((($2-radius)>>10)) $((($2+radius)>>10)); do
            [[ ${cells[((y%96+96)%96)*96+(x%96+96)%96]} == [BCMD] ]] && return 1
        done
    done
    return 0
}

door() {
    local i x y k
    for ((i=1;i<=6;i++)); do
        (( x=(px+dx*i/4)>>10, y=(py+dy*i/4)>>10, k=((y%96+96)%96)*96+(x%96+96)%96 ))
        case ${cells[k]} in
            D) cells[k]=o; record_door "$x" "$y" o; return ;;
            o) cells[k]=D
               if clear_at "$px" "$py"; then record_door "$x" "$y" D; else cells[k]=o; fi
               return ;;
            B|C|M) return ;;
        esac
    done
}

action() {
    local key=${1,,} mx=0 my=0
    dirty=1
    notice=
    case $key in
        0) running=0; return ;;
        p) ((paused=1-paused)); return ;;
        h) ((debug=1-debug)); resize=1; return ;;
    esac
    ((paused && !watching)) && return
    if [[ $key == i || $key == 1 ]]; then
        if [[ $mode == bag ]]; then mode=view; else mode=bag; fi
        return 0
    fi
    [[ $mode == bag ]] && return 0
    direction
    case $key in
        q|7) ((angle=(angle+35)%36)) ;;
        e|9) ((angle=(angle+1)%36)) ;;
        w|8) ((mx=dx/3,my=dy/3)) ;;
        s|2) ((mx=-dx/3,my=-dy/3)) ;;
        a|4) ((mx=dy/3,my=-dx/3)) ;;
        d|6) ((mx=-dy/3,my=dx/3)) ;;
        r) ((pitch<4 && pitch++)) ;;
        v) ((pitch> -4 && pitch--)) ;;
        x) ((eye=eye==1741 ? 1050 : 1741)) ;;
        f|5) [[ $mode == view ]] && interact ;;
        m|3) if [[ $mode == map ]]; then mode=view; else mode=map; fi ;;
    esac
    if ((mx || my)); then
        clear_at "$((px+mx))" "$py" && ((px+=mx))
        clear_at "$px" "$((py+my))" && ((py+=my))
        if ((px>>15!=cx || py>>15!=cy)); then stream; fi
    fi
    return 0
}

# Termux reports a tap as a press followed by a release. Turn only once.
decode_tap() {
    local col row event= byte i
    if [[ $1 == '<' ]]; then
        for ((i=0;i<24;i++)); do
            IFS= read -rsN1 -t 0.1 byte || return
            case $byte in
                M) break ;;
                m) return ;;
                *) event+=$byte ;;
            esac
        done
        [[ $byte == M && $event =~ ^0\;([0-9]{1,5})\;([0-9]{1,5})$ ]] || return
        col=$((10#${BASH_REMATCH[1]}))
        row=$((10#${BASH_REMATCH[2]}))
    else
        # Legacy X10 encoding, byte coordinates offset by 32.
        IFS= read -rsN3 -t 0.1 event || return
        [[ ${event:0:1} == ' ' ]] || return
        printf -v col '%d' "'${event:1:1}"
        printf -v row '%d' "'${event:2:1}"
        ((col-=32,row-=32))
    fi
    [[ $mode == view ]] || return
    (( !paused && width>=32 && height>=8 && col>=1 && col<=width &&
       row>=2 && row<=height+1 )) || return
    if ((col*2<=width)); then key=q; else key=e; fi
}

decode_key() {
    local prefix code
    if [[ $key == $'\e' ]]; then
        key=
        IFS= read -rsn1 -t 0.05 prefix || return
        [[ $prefix == '[' || $prefix == O ]] || return
        IFS= read -rsn1 -t 0.05 code || return
        case $code in
            A) key=w ;;
            B) key=s ;;
            C) key=d ;;
            D) key=a ;;
            '<'|M) [[ $prefix == '[' ]] && decode_tap "$code" ;;
        esac
    else
        key=${key,,}
    fi
}

restore_screen() {
    if [[ $tty_state ]]; then stty "$tty_state"; fi
    printf '\033[?1000l\033[?1006l\033[0m\033[?25h\033[?1049l'
}

# The interaction ray stops at a solid tile. Allow picking up at our feet.
find_item() {
    local x y k sx sy tx ty ix iy
    target=
    ((x=px>>10,y=py>>10,sx=dx<0?-1:1,sy=dy<0?-1:1,
      ix=dx?1048576*sx/dx:100000000,iy=dy?1048576*sy/dy:100000000,
      tx=dx?((x+(sx>0))*1024-px)*1024/dx:ix,
      ty=dy?((y+(sy>0))*1024-py)*1024/dy:iy))
    while :; do
        ((k=((y%96+96)%96)*96+(x%96+96)%96))
        [[ ${cells[k]} == [BCMD] ]] && break
        target=${loot_at[$x,$y]}
        [[ $target ]] && return 0
        ((tx>1536 && ty>1536)) && break
        if ((tx<ty)); then
            ((x+=sx,tx+=ix))
        else
            ((y+=sy,ty+=iy))
        fi
    done
    return 1
}

interact() {
    local id kind
    if ! find_item; then door; return; fi
    id=${loot_x[target]},${loot_y[target]}
    kind=${loot_type[target]}
    if [[ $loot_save ]] && ! printf '%s %s\n' "$id" "$kind" >> "$loot_save"; then
        notice='Cannot save. Item left in place'
        return
    fi
    add_to_bag "$id" "$kind"
    unset 'loot_at[$id]' 'loot_x[target]' 'loot_y[target]' 'loot_type[target]'
    notice="Taken: ${item_name[kind]}  [I] Bag"
}
