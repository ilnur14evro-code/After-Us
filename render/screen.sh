layout() {
    (( width=cols>120?120:cols, info=debug?5:2,
       height=rows-info, height=height>40?40:height ))
    resize=0
    wipe=$'\e[2J'
    previous=()
    floor_cache=()
    printf -v blank '%*s' "$width" ""
}

line() {
    local s
    printf -v s '%-*.*s' "$width" "$width" "$1"
    next+=("$s")
}

scene() {
    local y c row ch tone last band
    for ((y=0;y<height;y++)); do
        # Skip empty sky and reuse unobstructed ground rows.
        if ((y<skyline && y<horizon && y!=height/2)); then
            next+=("$blank"$'\e[0m')
            continue
        fi
        local cacheable=$((y>baseline && y>horizon && y!=height/2))
        if ((cacheable)) && [[ ${floor_cache[y+height*pitch+4*height]} ]]; then
            next+=("${floor_cache[y+height*pitch+4*height]}")
            continue
        fi
        row= last=
        for ((c=0;c<width;c++)); do
            if ((c==width/2 && y==height/2)); then
                ch=+ tone=97
            elif ((y>=top[c] && y<=bottom[c])); then
                ch=${glyph[c]} tone=${tint[c]}
                ((band=(y-top[c])*10/(bottom[c]-top[c]+1)))
                case ${material[c]}:$band in
                    B:1|B:5|B:9) ch='=' ;;
                    M:0|M:8) ch='-' ;;
                    C:0) ch='_' ;;
                    D:0) ch='^' ;;
                    D:5) ch='o' ;;
                esac
            elif ((y<=horizon)); then
                ch=' ' tone=34
                ((y==horizon)) && ch=.
            else
                tone=90 ch=.
                (( (c*7+y*13+c*y)%11<4 )) && ch=' '
                ((y-horizon>4 && (c+y)%3==0)) && ch=','
            fi
            if [[ $tone != "$last" && ! $NO_COLOR ]]; then
                row+=$'\e['$tone'm'
                last=$tone
            fi
            row+=$ch
        done
        ((cacheable)) && floor_cache[y+height*pitch+4*height]=$row$'\e[0m'
        next+=("$row"$'\e[0m')
    done
}

map_view() {
    local y c x row first=$(((py>>10)-height/2)) mid=$((width/2))
    for ((y=first;y<first+height;y++)); do
        row=
        for ((c=0;c<width;c++)); do
            ((x=(px>>10)+c-mid))
            if ((c==mid && y==py>>10)); then row+='@'
            elif ((c-mid < -31 || c-mid > 31)); then row+=' '
            else row+=${cells[((y%96+96)%96)*96+(x%96+96)%96]:-.}
            fi
        done
        next+=("$row")
    done
}

compose() {
    local s i pos state=ASH
    next=()
    ((paused)) && state=PAUSE
    if ((width<32 || height<8)); then
        line "Zoom out: need 32x$((8+info))"
    else
        printf -v s '%s 0.2.0 %dx%d %d.%d FPS' "$state" "$width" "$height" "$((fps/10))" "$((fps%10))"
        [[ $mode == map ]] && s="MAP $cx,$cy SEED $seed  @ YOU"
        ((save_error)) && s="DOOR SAVE FAILED"
        line "$s"
        if [[ $mode == map ]]; then map_view; else scene; fi
        if ((debug)); then
            printf -v s 'X%d Y%d Z%d.%02d A%d C%d,%d' "$((px>>10))" "$((py>>10))" "$((eye/1024))" "$((eye%1024*100/1024))" "$((angle*10))" "$cx" "$cy"
            line "$s"
            line "us IN $input_us LOG $logic_us RAY $ray_us"
            line "BUF $buffer_us OUT $output_us ALL $frame_us"
        fi
        line "WASD QE F:door M:map H:dbg 0:exit P:pause RV X"
    fi
    frame=$wipe
    wipe=
    for i in "${!next[@]}"; do
        [[ ${next[i]} == "${previous[i]}" ]] && continue
        printf -v pos '\e[%d;1H' "$((i+1))"
        frame+=$pos${next[i]}
    done
    previous=("${next[@]}")
}
