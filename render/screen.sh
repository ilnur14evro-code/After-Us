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
    local terrain_x terrain_y terrain_slot
    local clouds='     ..---.....         .   ...--.            ..    ...          '
    local asphalt=' .  . . ,  .   .'
    for ((y=0;y<height;y++)); do
        if ((training_worker && (y<6 || y>12 || y%2))); then next+=(""); continue; fi
        if ((y<horizon)); then
            sky=$blank
            ((dist=(3072-eye)*projection/(1024*(horizon-y))))
            if ((y==horizon-8 || y==horizon-9 || y==horizon-5)); then
                ((offset=(angle*9+y*17)%64))
                sky=$clouds$clouds$clouds
                sky=${sky:offset:width}
            fi
            if ((campaign && night)); then
                sky=$blank
                if (((y+angle)%4==0)); then
                    ((offset=(y*19+angle*7)%width))
                    sky="${blank:0:offset}*${blank:offset+1}"
                fi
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
            elif ((item_row[c] && item_depth[y*width+c])); then
                ch=${item_char[y*width+c]} tone=${item_tone[y*width+c]}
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
            elif ((y==horizon || dist>scene_limit)); then
                ch=. tone=90
            else
                ((gx=((fx+c*stepx)>>10)&16383, gy=((fy+c*stepy)>>10)&16383,
                  mark=(gx<125 || gx>16259) && (gy&4095)<2100 ||
                       (gy<125 || gy>16259) && (gx&4095)<2100))
                if ((campaign)); then
                    ((terrain_x=(fx+c*stepx)>>20,terrain_y=(fy+c*stepy)>>20,
                      terrain_slot=(((terrain_y>>5)%3+3)%3)*3+((terrain_x>>5)%3+3)%3))
                fi
                if ((campaign && (terrain_x&255)>=38 && (terrain_x&255)<41 && (terrain_y&15)>=2 && (terrain_y&15)<=13)); then
                    if ((month==12 || month<=2)); then ch='*' tone=96; else ch='~' tone=94; fi
                elif ((campaign && forest[terrain_slot] && !mark && (terrain_y&15)>1 && (terrain_y&15)<14)); then
                    ch=, tone=32
                    (( (terrain_x+terrain_y)%3==0 )) && ch=v
                elif ((mark)); then
                    ch='=' tone=37
                elif (((gx+1600&16383)<3200 || (gy+1600&16383)<3200)); then
                    ch=${asphalt:((gx>>7)^(gy>>6))&15:1} tone=90
                else
                    ch=':' tone=90
                fi
            fi
            if ((campaign && !inside && (weather==2 || weather==4) && (y*31+c*13+minutes)%79==0 && c!=width/2)); then
                ch=/ tone=94
                ((weather==4)) && ch='*'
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
            elif ((campaign && (stores[$x,$y,0]+stores[$x,$y,1]+stores[$x,$y,2]+stores[$x,$y,3]+stores[$x,$y,4]>0))); then row+='*'
            elif ((campaign && (x&255)>=38 && (x&255)<41 && (y&15)>=2 && (y&15)<=13)); then row+='~'
            elif ((campaign && x==home_x && y==home_y)); then row+='^'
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
        printf -v s '%s 0.9.1 %dx%d FOV%d' "$state" "$width" "$height" "$fov"
        if ((campaign)); then
            s="$clock_text HP$hp W$water F$food E$energy ${sky_names[weather]} ${temp}C"
            ((level)) && s="Z$level $s"
            ((lamp)) && s+=" L$charge"
            ((hazard)) && s="RAD $s"
            ((radio)) && s+=" FM"
            ((paused)) && s="PAUSE $s"
        fi
        [[ $mode == map ]] && s="MAP $((cx-level*3072)),$cy SEED $seed  @ YOU"
        ((save_error)) && s="DOOR SAVE FAILED"
        line "$meter  $s"
        case $mode in
            map) map_view ;;
            bag) show_bag ;;
            view) scene ;;
            *) show_panel ;;
        esac
        if ((debug)); then
            printf -v s 'X%d Y%d Z%d.%02d A%d C%d,%d' "$(((px>>10)-level*98304))" "$((py>>10))" "$((eye/1024))" "$((eye%1024*100/1024))" "$((angle*10))" "$((cx-level*3072))" "$cy"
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
            if ((memory_error)); then line "MEMORY SAVE FAILED"; else line "BG:${#helper_pid[@]} XP:$shared_steps SYNC:$sync_rounds P:pause 0:exit N:step +/-:speed"; fi
        elif ((campaign && disk_error)); then
            line "SAVE FAILED"
        elif ((campaign)) && [[ $mode != view && $mode != map && $mode != bag ]]; then
            if [[ $mode == encounter || $mode == death ]]; then line "${notice:-0:save and exit}"
            else line "${notice:-Space:back 0:save & exit}"; fi
        elif [[ $mode == bag ]]; then
            line "${notice:-U:use R:turn E:belt X:drop I:close}"
        elif [[ $notice ]]; then
            line "$notice"
        elif [[ $mode == view ]] && (( !paused )) && find_item; then
            line "F:take ${item_name[loot_type[target]]}  I:bag  0:exit"
        else
            line "?:help C:body B:camp G:town Y:go L:light I:bag F:use"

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
