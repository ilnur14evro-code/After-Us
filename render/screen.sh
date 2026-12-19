layout() {
    (( width=cols>120?120:cols, info=debug?5:2,
       height=rows-info, height=height>40?40:height ))
    resize=0
    wipe=$'\e[2J'
    previous=()
}

line() {
    local s
    printf -v s '%-*.*s' "$width" "$width" "$1"
    next+=("$s")
}

scene() {
    local y c row ch tone last band
    for ((y=0;y<height;y++)); do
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
        next+=("$row"$'\e[0m')
    done
}

map_view() {
    local y c x row start=$((py/1024-height/2))
    ((start+height>32)) && ((start=32-height))
    ((start<0)) && start=0
    for ((y=start;y<start+height;y++)); do
        row=
        for ((c=0;c<width;c++)); do
            ((x=c-(width-32)/2))
            if ((x<0 || x>=32 || y>=32)); then row+=' '
            elif ((x==px/1024 && y==py/1024)); then row+='@'
            else row+=${cells[y*32+x]:-.}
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
        printf -v s '%s 0.1.0 %dx%d %d.%d FPS' "$state" "$width" "$height" "$((fps/10))" "$((fps%10))"
        line "$s"
        if [[ $mode == map ]]; then map_view; else scene; fi
        if ((debug)); then
            printf -v s 'X%d.%03d Y%d.%03d Z%d.%02d A%d' "$((px/1024))" "$((px%1024*1000/1024))" "$((py/1024))" "$((py%1024*1000/1024))" "$((eye/1024))" "$((eye%1024*100/1024))" "$((angle*10))"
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
