# DDA parameter t is perpendicular depth thanks to the camera plane.
cast() {
    local c u rx ry x y sx sy ax ay tx ty ix iy t side mat hit shade palette tone
    local limit=$((VIEW_DISTANCE*SCALE)) focal=$((width*256/717))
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
            mat=${cells[((y%96+96)%96)*96+(x%96+96)%96]}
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
        case $mat in
            B) palette='#H=:'; tone=31 ;;
            M) palette='@X+:'; tone=36 ;;
            C) palette='#%o.'; tone=37 ;;
            D) palette='||/!'; tone=33 ;;
        esac
        ((shade==0)) && ((tone+=60))
        glyph[c]=${palette:shade:1}
        ((hit<75)) && glyph[c]='|'
        tint[c]=$tone
        material[c]=$mat
    done
}
