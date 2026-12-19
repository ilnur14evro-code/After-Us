fps=0 input_us=0 logic_us=0 ray_us=0 buffer_us=0 output_us=0 frame_us=0

clock_us() {
    local stamp=$EPOCHREALTIME
    now=${stamp/./}
}

draw() {
    local a b c
    clock_us; a=$now
    if [[ $mode == view ]] && ((width>=32 && height>=8)); then cast; fi
    clock_us; b=$now
    compose
    clock_us; c=$now
    printf '%s' "$frame"
    clock_us
    ((ray_us=b-a,buffer_us=c-b,output_us=now-c,
      frame_us=now-a+input_us+logic_us,
      fps=frame_us>0?10000000/frame_us:0))
    return 0
}

benchmark() {
    local size n start
    for size in 32x16 48x20 56x32 64x24 80x32 120x40; do
        cols=${size%x*} rows=$((${size#*x}+2))
        layout
        clock_us; start=$now
        for ((n=0;n<36;n++)); do
            angle=$n
            draw
        done >/dev/null
        clock_us
        ((fps=360000000/(now-start)))
        printf '%s 36 frames  %d.%d FPS  %d us/frame (no terminal)\n' "$size" "$((fps/10))" "$((fps%10))" "$(((now-start)/36))"
    done
}

play() {
    [[ -t 0 && -t 1 ]] || { echo 'Open an interactive terminal or use --bench' >&2; return 1; }
    local key start status
    shopt -s checkwinsize
    trap 'resize=2' WINCH
    tty_state=
    trap restore_screen EXIT
    # Guard against echo between Bash reads when stty is available.
    if command -v stty >/dev/null && tty_state=$(stty -g); then stty -echo || tty_state=; fi
    trap 'exit 130' INT TERM HUP
    printf '\033[?1049h\033[?25l\033[?1006h\033[?1000h'
    while ((running)); do
        if ((resize)); then
            # Bash refreshes checkwinsize after waiting for a child. Only on SIGWINCH.
            if ((resize==2 || !COLUMNS || !LINES)); then ( : ); fi
            cols=${COLUMNS:-48} rows=${LINES:-22}
            layout
            dirty=1
        fi
        if ((dirty)); then draw; dirty=0; fi
        # Sleep in read while idle. Exclude waiting for the first key.
        IFS= read -rsn1 -t 0.2 key
        status=$?
        ((status==1)) && break
        ((status!=0)) && continue
        clock_us; start=$now
        decode_key
        [[ $tty_state ]] || previous=()
        [[ $key ]] || continue
        clock_us; ((input_us=now-start)); start=$now
        action "$key"
        clock_us; ((logic_us=now-start))
    done
    return 0
}
