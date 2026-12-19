direction() {
    (( dx=sine[angle], dy=-sine[(angle+9)%36] ))
    return 0
}

clear_at() {
    local x y
    for x in $((($1-radius)/1024)) $((($1+radius)/1024)); do
        for y in $((($2-radius)/1024)) $((($2+radius)/1024)); do
            [[ ${cells[y*32+x]} == [BCMD] ]] && return 1
        done
    done
    return 0
}

door() {
    local i x y k
    for ((i=1;i<=6;i++)); do
        (( x=(px+dx*i/4)/1024, y=(py+dy*i/4)/1024, k=y*32+x ))
        case ${cells[k]} in
            D) cells[k]=o; return ;;
            o) cells[k]=D
               clear_at "$px" "$py" || cells[k]=o
               return ;;
            B|C|M) return ;;
        esac
    done
}

action() {
    local key=${1,,} mx=0 my=0
    dirty=1
    case $key in
        0) running=0; return ;;
        p) ((paused=1-paused)); return ;;
        h) ((debug=1-debug)); resize=1; return ;;
    esac
    ((paused)) && return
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
        f|5) door ;;
        m|3) if [[ $mode == map ]]; then mode=view; else mode=map; fi ;;
    esac
    if ((mx || my)); then
        clear_at "$((px+mx))" "$py" && ((px+=mx))
        clear_at "$px" "$((py+my))" && ((py+=my))
    fi
    return 0
}
