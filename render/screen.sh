layout() {
    (( width=cols>120?120:cols, info=debug?5:2,
       height=rows-info, height=height>40?40:height ))
    resize=0
    wipe=$'\e[2J'
    previous=()

    printf -v blank '%*s' "$width" ""
}

line() {
    local s
    printf -v s '%-*.*s' "$width" "$width" "$1"
    next+=("$s")
}

scene() {
    project_items
    local y c row key ch tone last band dist fx fy stepx stepy gx gy mark sky offset
    local clouds='     ..---.....         .   ...--.            ..    ...          '
    local asphalt=' .  . . ,  .   .'
    for ((y=0;y<height;y++)); do
        if ((y<horizon)); then
            sky=$blank
            ((dist=(3072-eye)*projection/(1024*(horizon-y))))
            if ((y==horizon-8 || y==horizon-9 || y==horizon-5)); then
                ((offset=(angle*9+y*17)%64))
                sky=$clouds$clouds$clouds
                sky=${sky:offset:width}
            fi
            if ((!inside && y<skyline && y!=height/2)); then
                [[ $NO_COLOR ]] || sky=$'\e[90m'$sky
                next+=("$sky"$'\e[0m')
                continue
            fi
        elif ((y>horizon)); then
            # Ground intersection, then advance across the row in world space.
            ((dist=eye*projection/(1024*(y-horizon)),
              stepx=-dy*dist*2*PLANE/(1024*width),
              stepy=dx*dist*2*PLANE/(1024*width),
              fx=px*1024+dx*dist-stepx*(width-1)/2,
              fy=py*1024+dy*dist-stepy*(width-1)/2))
        fi
        row= last=
        for ((c=0;c<width;c++)); do
            if ((c==width/2 && y==height/2)); then
                ch=+ tone=97
            elif ((item_row[c]==y+1)); then
                ch=${item_char[c]} tone=93
            elif ((partial[c])) && [[ ${span_z[$((y*width+c))]} ]]; then
                ((key=y*width+c))
                ch=${span_glyph[$key]} tone=${span_tone[$key]}
            elif ((y>=top[c] && y<=bottom[c])); then
                ((band=(y-top[c])*12/(bottom[c]-top[c]+1)))
                ch=${strip[c]:band:1} tone=${tint[c]}
            elif ((y!=horizon && (inside != (exit_at[c] && dist>=exit_at[c] && (!return_at[c] || dist<return_at[c]))))); then
                tone=90
                if ((y<horizon)); then
                    ch=' '
                    (( (y+pitch)%5==0 )) && ch='-'
                else
                    ch='.'
                    (( ((fx+c*stepx)>>10 & 1023)<90 || ((fy+c*stepy)>>10 & 1023)<90 )) && ch=':'
                fi
            elif ((y<horizon)); then
                ch=${sky:c:1} tone=90
            elif ((y==horizon || dist>VIEW_DISTANCE*SCALE)); then
                ch=. tone=90
            else
                ((gx=((fx+c*stepx)>>10)&16383, gy=((fy+c*stepy)>>10)&16383,
                  mark=(gx<125 || gx>16259) && (gy&4095)<2100 ||
                       (gy<125 || gy>16259) && (gx&4095)<2100))
                if ((mark)); then
                    ch='=' tone=37
                elif (((gx+1600&16383)<3200 || (gy+1600&16383)<3200)); then
                    ch=${asphalt:((gx>>7)^(gy>>6))&15:1} tone=90
                else
                    ch=':' tone=90
                fi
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
    local s i pos state=ASH meter
    printf -v meter 'FPS %3d' "$fps"
    next=()
    ((paused)) && state=PAUSE
    if ((width<32 || height<8)); then
        line "Zoom out: need 32x$((8+info))"
    else
        printf -v s '%s 0.5.0 %dx%d FOV%d' "$state" "$width" "$height" "$fov"
        [[ $mode == map ]] && s="MAP $cx,$cy SEED $seed  @ YOU"
        ((save_error)) && s="DOOR SAVE FAILED"
        line "$meter  $s"
        case $mode in
            map) map_view ;;
            bag) show_bag ;;
            view) scene ;;
        esac
        if ((debug)); then
            printf -v s 'X%d Y%d Z%d.%02d A%d C%d,%d' "$((px>>10))" "$((py>>10))" "$((eye/1024))" "$((eye%1024*100/1024))" "$((angle*10))" "$cx" "$cy"
            line "$s"
            line "us IN $input_us LOG $logic_us RAY $ray_us"
            line "BUF $buffer_us OUT $output_us ALL $frame_us"
        fi
        if ((watching)); then
            if ((pending)) || [[ ! $signature ]]; then brain_observe; fi
            state=AI
            ((paused)) && state=PAUSE
            printf -v s '%s #%d %s %s speed:%d' "$state" "$learned" "${last_key^^}" "$feedback" "$((speed+1))"
            printf -v 'next[0]' '%-*.*s' "$width" "$width" "$meter  $s"
            if ((memory_error)); then line "MEMORY SAVE FAILED"; else line "BG:${#helper_pid[@]} XP:$shared_steps  P:pause 0:exit N:step +/-:speed"; fi
        elif [[ $mode == bag ]]; then
            line "${notice:-Arrows:select R:turn E:belt X:drop I:close}"
        elif [[ $notice ]]; then
            line "$notice"
        elif [[ $mode == view ]] && (( !paused )) && find_item; then
            line "F:take ${item_name[loot_type[target]]}  I:bag  0:exit"
        else
            line "F:use I:bag M:map 0:exit J:vault X:crouch H:dbg P:pause"
        fi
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

show_bag() {
    local y x n s kind marker title='Empty' belt_name='-' size='-' in_grid=0
    if ((belt)); then belt_name=${item_name[carried[belt]]}; fi
    if ((selected)); then
        kind=${carried[selected]}
        title=${item_name[kind]}
        size="${item_w[kind]}x${item_h[kind]}"
        if ((rotated[selected])); then size="${item_h[kind]}x${item_w[kind]}"; fi
        ((selected==belt)) && size=BELT
    fi
    line "BAG  $bag_count items  $grams g"
    for ((y=0;y<5;y++)); do
        s=
        for ((x=0;x<6;x++)); do
            n=${grid[y*6+x]}
            if [[ ! $n ]]; then s+=' . '; continue; fi
            marker=${item_icon[carried[n]]}
            if ((n==selected)); then s+="[$marker]"; in_grid=1; else s+=" $marker "; fi
        done
        line "$s  ${item_icon[y]} ${item_name[y]} x${bag[y]:-0}"
    done
    ((selected && selected!=belt && !in_grid)) && size=OVERFLOW
    line "Selected: $title $size"
    line "Belt: $belt_name  E:belt  X:drop"
    if ((height>=9)); then line "I:close  R:rotate  Arrows:select"; fi
    while ((${#next[@]}<=height)); do line ''; done
}
