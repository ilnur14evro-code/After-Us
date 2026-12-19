# DDA parameter t is perpendicular depth thanks to the camera plane.
cast() {
    local c u rx ry x y sx sy ax ay tx ty ix iy t side mat hit shade tone k tex joint
    local limit=$((VIEW_DISTANCE*SCALE)) focal=$((width*256/717))
    projection=$focal
    direction
    (( horizon=height/2+pitch, skyline=height, baseline=-1 ))
    for ((c=0;c<width;c++)); do
        (( u=(2*c+1-width)*PLANE/width,
           rx=dx-dy*u/1024, ry=dy+dx*u/1024,
           x=px>>10, y=py>>10,
           sx=rx<0?-1:1, sy=ry<0?-1:1,
           ax=rx*sx, ay=ry*sy,
           ix=ax?1048576/ax:100000000,
           iy=ay?1048576/ay:100000000,
           tx=ax?((x+(sx>0))*1024-px)*sx*1024/ax:ix,
           ty=ay?((y+(sy>0))*1024-py)*sy*1024/ay:iy ))
        while :; do
            if ((tx<ty)); then
                ((x+=sx,t=tx,tx+=ix,side=0))
            else
                ((y+=sy,t=ty,ty+=iy,side=1))
            fi
            if ((t>limit)); then mat=; break; fi
            mat=${cells[k=((y%96+96)%96)*96+(x%96+96)%96]}
            [[ $mat && $mat != o ]] && break
        done
        depth[c]=$t
        if [[ ! $mat ]]; then top[c]=$height; bottom[c]=-1; continue; fi
        (( hit=(side?px+rx*t/1024:py+ry*t/1024)&1023,
           shade=t/4096+side, shade=shade>3?3:shade,
           top[c]=horizon-(3072-eye)*focal/t,
           bottom[c]=horizon+eye*focal/t,
           skyline=top[c]<skyline?top[c]:skyline,
           baseline=bottom[c]>baseline?bottom[c]:baseline ))
        # Vertical strips, 12 bands from coping to plinth.
        # Sample in wall space so joints stay fixed while turning.
        ((joint=hit&511))
        case $mat in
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
        if ((windows[k]==2-side)) && [[ $mat != D ]]; then
            if ((hit<115 || hit>908 || (hit>450 && hit<574))); then
                tex="${tex:0:2}+||+||+${tex:9}"
            else
                tex="${tex:0:2}-  -  _${tex:9}"
            fi
        fi
        strip[c]=$tex
        tint[c]=$tone
        material[c]=$mat
    done
}

# Project small item labels using the same camera plane and depth as walls.
project_items() {
    local j vx vy forward lateral col row label c
    item_row=() item_depth=() item_char=()
    for j in "${!loot_x[@]}"; do
        ((vx=loot_x[j]*1024+512-px,vy=loot_y[j]*1024+512-py,
          forward=(vx*dx+vy*dy)/1024))
        ((forward>0 && forward<=VIEW_DISTANCE*1024)) || continue
        ((lateral=(vy*dx-vx*dy)/1024,
          col=width/2+lateral*width*512/(forward*PLANE)))
        ((col>=0 && col<width && forward<depth[col])) || continue
        ((row=horizon+(eye-300)*projection/forward))
        ((row<height)) || continue
        label="[${item_icon[loot_type[j]]}]"
        for ((c=col-1;c<=col+1;c++)); do
            ((c>=0 && c<width && forward<depth[c])) || continue
            ((item_depth[c] && item_depth[c]<=forward)) && continue
            item_depth[c]=$forward item_row[c]=$((row+1))
            item_char[c]=${label:c-col+1:1}
        done
    done
}
