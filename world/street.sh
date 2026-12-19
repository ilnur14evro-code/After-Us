# Flat row-major chunk. B brick, C concrete, M metal, D door.
building() {
    local l=$1 t=$2 r=$3 b=$4 mat=$5 door=$6 x y
    for ((x=l;x<=r;x++)); do
        cells[t*32+x]=$mat
        cells[b*32+x]=$mat
    done
    for ((y=t;y<=b;y++)); do
        cells[y*32+l]=$mat
        cells[y*32+r]=$mat
    done
    cells[((t+b)/2)*32+door]=D
    # Two rooms off a central corridor
    for ((x=l+1;x<r;x++)); do
        (( x == (l+r)/2 )) && continue
        cells[(t+3)*32+x]=$mat
        cells[(b-3)*32+x]=$mat
    done
}

street() {
    local i
    cells=()
    for ((i=0;i<32;i++)); do
        cells[i]=C cells[992+i]=C cells[32*i]=C cells[32*i+31]=C
    done
    building 2 3 12 13 C 12
    building 2 16 12 28 B 12
    building 19 2 29 14 B 19
    building 19 17 29 29 M 19
    # Roadblock and two staggered barricades
    for ((i=13;i<=17;i++)); do cells[11*32+i]=M; done
    cells[18*32+18]=C cells[18*32+17]=C cells[20*32+13]=M
}
