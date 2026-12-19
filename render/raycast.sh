# Compare exact boundary distances by cross multiplication. Never
# accumulate rounded reciprocal steps. trace_ray also drives interaction.
trace_ray() {
    local x y sx sy ax ay bx by nx ny cross k far_edge
    ((x=px>>10,y=py>>10,sx=rx<0?-1:1,sy=ry<0?-1:1,
      ax=rx*sx,ay=ry*sy,bx=((x+(sx>0))*1024-px)*sx,
      by=((y+(sy>0))*1024-py)*sy))
    mat= target= door_key= t=0 portal=0 second=0
    if ((probe)); then
        target=${loot_at[$x,$y]}
        [[ $target ]] && return
        k=$((((y%96+96)%96)*96+(x%96+96)%96))
        if [[ ${cells[k]} == o ]]; then return; fi
    fi
    while :; do
        ((cross=bx*ay-by*ax))
        # At a vertex check both faces before entering the diagonal cell.
        if ((cross==0)); then
            ((nx=x+sx,ny=y+sy))
            if [[ ${cells[((y%96+96)%96)*96+(nx%96+96)%96]} == [BCMDLT] ]]; then
                cross=-1
            elif [[ ${cells[((ny%96+96)%96)*96+(x%96+96)%96]} == [BCMDLT] ]]; then
                cross=1
            else
                ((x=nx,bx+=1024))
            fi
        fi
        if ((cross<0)); then
            ((x+=sx,t=bx*1024/ax,bx+=1024,side=0))
        else
            ((y+=sy,t=by*1024/ay,by+=1024,side=1))
        fi
        if ((t>limit)); then mat=; return; fi
        mat=${cells[k=((y%96+96)%96)*96+(x%96+96)%96]}
        [[ $mat || $probe == 1 ]] || continue
        if [[ $mat == o ]]; then note_portal; fi
        if ((probe)); then
            if [[ $mat == D || $mat == o ]]; then
                door_key=$k door_x=$x door_y=$y
                return
            fi
            target=${loot_at[$x,$y]}
            [[ $target ]] && return
        fi
        if [[ $mat && $mat != o ]]; then
            pane=${windows[k]}
            ((t<1)) && t=1
            if ((!probe && layered)); then
                if [[ $mat == L ]]; then
                    # Extend the top surface to the far edge of this cell.
                    ((far_edge=bx*ay<by*ax ? bx*1024/ax : by*1024/ay))
                    add_span 0 1280 37
                    continue
                elif ((pane==2-side)) && [[ $mat != D ]]; then
                    # A window is a thin opening in the facade, with solid jambs.
                    ((offset=(side?px+rx*t/1024:py+ry*t/1024)&1023))
                    if ((offset>=115 && offset<=908)); then
                        note_portal
                        add_span 0 1126 33
                        add_span 2406 3072 33
                        continue
                    fi
                fi
            fi
            return 0
        fi
    done
}

# A ray can enter a room and leave through the opposite opening.
note_portal() {
    if ((!portal)); then portal=$t
    elif ((!second)); then second=$t
    fi
}

# Rasterize only solid bands, front to back. Missing rows remain open
# to more distant walls, the sky and projected items.
declare -a span_z overlay ink
add_span() {
    local high low y key ch face
    ((high=horizon+((eye-$2)*projection+(eye>$2?1024*t-1:0))/(1024*t),
      low=horizon+((eye-$1)*projection-(eye<$1?1024*t-1:0))/(1024*t)))
    face=$high
    if [[ $mat == L ]] && ((eye>$2 && far_edge>t)); then
        ((high=horizon+((eye-$2)*projection+1024*far_edge-1)/(1024*far_edge)))
    fi
    ((high>low || high>=height || low<0)) && return 0
    ((high<skyline)) && skyline=$high
    if ((!partial[c])); then
        partial[c]=$t
        nearest[c]=$mat
    fi
    for ((y=high<0?0:high;y<=low && y<height;y++)); do
        ((key=y*width+c))
        [[ ${span_z[$key]} ]] && continue
        if [[ $mat == L ]]; then
            # A flat cap and vertical seams anchored to the barrier.
            if ((y<face)); then ch='-'
            elif ((y==face || y==low)); then ch='='
            elif ((((side?px+rx*t/1024:py+ry*t/1024)&1023)<55)); then ch='|'
            else ch='%'; fi
        elif ((y==high || y==low)); then ch='='
        else
            case $mat in B) ch='#' ;; C) ch='%' ;; M) ch='X' ;; *) ch='|' ;; esac
        fi
        span_z[key]=$t overlay[key]=$ch ink[key]=$3
    done
}

# Rooms have solid ceilings. Clip the interior planes at the open doorway.
room_at_camera() {
    local slot=$((((cy%3+3)%3)*3+(cx%3+3)%3)) x=$(((px>>10)&31)) y=$(((py>>10)&31))
    set -- ${rooms[slot]}
    inside=0
    while (($#>=4)); do
        if ((x>$1 && x<$3 && y>$2 && y<$4)); then inside=1; break; fi
        shift 4
    done
}

cast() {
    room_at_camera
    ((level==2)) && inside=0
    local layered=1 offset portal second entry_top
    span_z=() overlay=() ink=() partial=() nearest=()
    local c u rx ry t side mat hit shade tone tex joint pane probe=0
    local limit=$((VIEW_DISTANCE*SCALE))
    if ((campaign)); then
        ((weather==3)) && limit=8192
        if (((night || level<0) && !(at_home && power))); then
            ((limit=lamp?12*1024:4*1024))
        fi
    fi
    # Vertical focal length in 1/1024 character rows, assuming 1:2 cells.
    ((projection=width*262144/PLANE))
    scene_limit=$limit
    direction
    ((horizon=height/2+pitch,skyline=height))
    for ((c=0;c<width;c++)); do
        ((u=(2*c+1-width)*PLANE/width,
          rx=dx-dy*u/1024,ry=dy+dx*u/1024))
        trace_ray
        exit_at[c]=$portal return_at[c]=$second
        # Outside a building the ceiling behind a portal never reaches
        # higher on screen than the facade at the point of entry.
        if ((portal>0 && !inside)); then
            ((entry_top=horizon-(3072-eye)*projection/(1024*portal),
              skyline=entry_top<skyline?entry_top:skyline))
        fi
        material[c]=${nearest[c]:-$mat}
        depth[c]=${partial[c]:-$t}
        back_depth[c]=$t
        if [[ ! $mat ]]; then top[c]=$height; bottom[c]=-1; strip[c]=; continue; fi
        ((hit=(side?px+rx*t/1024:py+ry*t/1024)&1023,
          shade=t/4096+side,shade=shade>3?3:shade,
          top[c]=horizon-(3072-eye)*projection/(1024*t),
          bottom[c]=horizon+eye*projection/(1024*t),
          skyline=top[c]<skyline?top[c]:skyline))
        # Vertical strips, 12 bands from coping to plinth.
        # Sample in wall space so joints stay fixed while turning.
        ((joint=hit&511))
        case $mat in
            T) tone=32; tex='&%%&&**|/|||'
               ((hit<300 || hit>720)) && tex='%*&%**:.  ..' ;;
            B) tone=31; tex='=#H-##-HH-#%'
               if ((joint<78)); then tex='=||-##-||-#%'
               elif ((joint>214 && joint<292)); then tex='=#H-||-HH-|%'; fi ;;
            M) tone=36; tex='-X++X++X++X='
               ((hit%256<56)) && tex='-||||||||||=' ;;
            C) tone=37; tex='_%%%%%%%%%%#'
               ((hit<55)) && tex='_||||||||||#' ;;
            D) tone=33; tex='=|+|+|+|+|+_'
               if ((hit<90 || hit>930)); then tex='=||||||||||_'
               elif ((hit>700 && hit<900)); then tex='=|+|+|o|+|+_'; fi ;;
        esac
        case $shade in
            0) ((tone+=60)) ;;
            2) tex=${tex//[X#%H]/:} ;;
            3) tex=${tex//[X#%H+]/.}; tone=90 ;;
        esac
        if ((pane==2-side)) && [[ $mat != D ]]; then
            tex="${tex:0:2}+|||||+${tex:9}"
        fi
        # Sample the original facade, independent of rounded screen edges.
        ((band_step[c]=t*4096/projection))
        strip[c]=$tex
        if ((campaign && (night || level<0) && !(at_home && power))); then
            if ((lamp && u>-550 && u<550)); then tone=93; else tone=90; fi
        fi
        tint[c]=$tone
    done
}

# Project small item labels using the same camera plane and depth as walls.
project_items() {
    local j
    item_depth=()
    for j in "${!loot_x[@]}"; do
        project_label "${item_icon[loot_type[j]]}" "${loot_x[j]}" "${loot_y[j]}" 300 93
    done
    if ((campaign)); then actors; fi
}

project_label() {
    local vx vy forward lateral col row label c index
    ((vx=$2*1024+512-px,vy=$3*1024+512-py,
          forward=(vx*dx+vy*dy)/1024))
    ((forward>0 && forward<=scene_limit)) || return 0
    ((lateral=(vy*dx-vx*dy)/1024,
          col=(forward*PLANE+lateral*1024)*width/(2*forward*PLANE)))
    ((lateral*1024>=-forward*PLANE && col>=0 && col<width && forward<back_depth[col])) || return 0
    ((row=horizon+(eye-$4)*projection/(1024*forward)))
    ((row>=0 && row<height)) || return 0
    if ((partial[col] && forward>=${span_z[$((row*width+col))]:-999999})); then return 0; fi
    label="[$1]"
        for ((c=col-1;c<=col+1;c++)); do
            ((c>=0 && c<width && forward<back_depth[c])) || continue
            if ((partial[c] && forward>=${span_z[$((row*width+c))]:-999999})); then continue; fi
            ((index=row*width+c))
            ((item_depth[index] && item_depth[index]<=forward)) && continue
            ink[index]=$5 item_depth[index]=$forward
            overlay[index]=${label:c-col+1:1}
        done
    return 0
}
