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
    local key start status wait_time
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
            if ((watching)); then pending=0; recent=(); history=(); signature=; fi
            dirty=1
        fi
        if ((dirty)); then draw; dirty=0; fi
        # Sleep in read while idle. Exclude waiting for the first key.
        wait_time=0.2
        if ((watching && !paused)); then wait_time=${delays[speed]}; fi
        IFS= read -rsn1 -t "$wait_time" key
        status=$?
        ((status==1)) && break
        if ((status!=0)); then
            if ((watching && status>128 && !resize)); then watch_input tick; fi
            continue
        fi
        clock_us; start=$now
        decode_key
        [[ $tty_state ]] || previous=()
        [[ $key ]] || continue
        clock_us; ((input_us=now-start)); start=$now
        if ((watching)); then watch_input "$key"; else action "$key"; fi
        clock_us; ((logic_us=now-start))
    done
    return 0
}

# Screen-only observer. Integer network, 24 samples -> 8 clipped ReLUs
# -> 7 action values. Scale 32. No map, pose, inventory or HUD inputs.
brain_init() {
    local i
    shopt -s extglob
    controls=(w s a d q e f)
    delays=(0.8 0.4 0.2 0.08 0.02)
    speed=2 steps=0 updates=0 pending=0 signature= last_key=- feedback=INIT
    history=() recent=() layer=() output=()
    for ((i=0;i<200;i++)); do layer[i]=$((RANDOM%17-8)); done
    for ((i=0;i<63;i++)); do output[i]=$((RANDOM%11-5)); done
}

# Remove SGR color before sampling six columns on each of four rows.
observe_scene() {
    local r c row symbol byte i=0 y
    signature=
    for r in 3 4 5 6; do
        ((y=1+height*r/8))
        row=${next[y]//$'\e['+([0-9])m/}
        signature+=$row
        for ((c=1;c<12;c+=2)); do
            symbol=${row:width*c/12:1}
            printf -v byte '%d' "'$symbol"
            ((pixels[i++]=(byte-64)/2))
        done
    done
    pixels[24]=32
}

brain_choose() {
    local h i a z best=-100000 score
    inputs=("${pixels[@]}")
    for ((h=0;h<8;h++)); do
        z=0
        for ((i=0;i<25;i++)); do
            ((z+=inputs[i]*layer[h*25+i]))
        done
        ((hidden[h]=z<0?0:z>1024?32:z/32))
    done
    hidden[8]=32
    for ((a=0;a<7;a++)); do
        z=0
        for ((h=0;h<9;h++)); do
            ((z+=hidden[h]*output[a*9+h]))
        done
        ((values[a]=z/32,score=values[a]+RANDOM%7))
        if ((score>best)); then best=$score choice=$a; fi
    done
    # Keep exploring even after a long run.
    if ((RANDOM%5==0)); then choice=$((RANDOM%7)); fi
    last_key=${controls[choice]}
    prior=$signature
    pending=1
    ((++steps))
}

# One-step prediction error for the chosen action. Backpropagate with
# the old output weights before updating them. Bound both weight sets.
brain_learn() {
    local h i j k w delta err reward
    if [[ $signature == "$prior" ]]; then
        reward=-32 feedback=STILL
    elif [[ ${recent[$signature]} ]]; then
        reward=-12 feedback=SEEN
    else
        reward=24 feedback=NEW
    fi
    ((err=reward-values[choice]))
    for ((h=0;h<9;h++)); do
        ((j=choice*9+h,w=output[j]))
        if ((h<8 && hidden[h]>0 && hidden[h]<32)); then
            for ((i=0;i<25;i++)); do
                ((k=h*25+i,delta=err*w*inputs[i]/4096,
                  layer[k]+=delta,layer[k]=layer[k]<-32?-32:layer[k]>32?32:layer[k]))
            done
        fi
        ((w+=err*hidden[h]/256,output[j]=w< -64?-64:w>64?64:w))
    done
    pending=0
    ((++updates))
}

declare -A recent
brain_observe() {
    local old
    observe_scene
    if ((pending)); then brain_learn; fi
    old=${history[steps%128]}
    if [[ $old && ${recent[$old]} == "$((steps-128))" ]]; then unset 'recent[$old]'; fi
    history[steps%128]=$signature
    recent[$signature]=$steps
}

watch_input() {
    case $1 in
        0) running=0; return ;;
        p) ((paused=1-paused)); dirty=1; return ;;
        +|=) ((speed<4 && speed++)); dirty=1; return ;;
        -) ((speed>0 && speed--)); dirty=1; return ;;
        n) ((paused)) || return ;;
        tick) ((paused)) && return ;;
        *) return ;;
    esac
    ((width>=32 && height>=8 && !resize)) || return
    brain_choose
    action "$last_key"
}
