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
    trap 'restore_screen; if ((watching)); then brain_save; fi' EXIT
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
            if ((watching)); then pending=0; signature=; trace=(); fi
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
    history=() layer=() output=() trace=()
    learned=0 saved_at=0 memory_slot=1 memory_error=0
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
    # A decaying trace makes the same view depend on recent motion.
    for ((i=0;i<24;i++)); do
        ((inputs[i]=(3*pixels[i]+trace[i])/4,trace[i]=(trace[i]+pixels[i])/2))
    done
    inputs[24]=32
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
    elif seen_before; then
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
    ((++updates,++learned))
}

seen_before() {
    local frame_id
    for frame_id in "${history[@]}"; do
        [[ $frame_id == "$signature" ]] && return 0
    done
    return 1
}

brain_observe() {
    observe_scene
    if ((pending)); then brain_learn; elif ((learned)); then return 0; fi
    history[learned%128]=$signature
    if ((learned-saved_at>=100)); then brain_save; fi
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

# Alternating snapshots: a truncated write leaves the other generation intact.
# Store data only, never source a save as Bash code.
brain_save() {
    [[ $brain_file && $learned != "$saved_at" ]] || return 0
    local slot=$((1-memory_slot)) i
    if {
        printf 'ASH1 %s\n%s\n%s\n' "$learned" "${layer[*]}" "${output[*]}" &&
        printf '%s\n' "${history[@]}" &&
        printf 'END %s\n' "$learned"
    } > "$brain_file.$slot"; then
        saved_at=$learned memory_slot=$slot memory_error=0
    else
        memory_error=1
        return 1
    fi
}

brain_read_slot() {
    local slot=$1 total i w n start
    local -a lines a b
    [[ -f $brain_file.$slot ]] || return 1
    mapfile -t lines < "$brain_file.$slot" || return 1
    [[ ${lines[0]} =~ ^ASH1\ ([1-9][0-9]{0,11})$ ]] || return 1
    total=${BASH_REMATCH[1]}
    ((total>learned)) || return 1
    ((n=total<128?total+1:128))
    ((${#lines[@]}==n+4)) && [[ ${lines[n+3]} == "END $total" ]] || return 1
    read -ra a <<< "${lines[1]}"
    read -ra b <<< "${lines[2]}"
    ((${#a[@]}==200 && ${#b[@]}==63)) || return 1
    for w in "${a[@]}"; do [[ $w =~ ^-?(0|[1-9][0-9]?)$ ]] && ((w>=-32 && w<=32)) || return 1; done
    for w in "${b[@]}"; do [[ $w =~ ^-?(0|[1-9][0-9]?)$ ]] && ((w>=-64 && w<=64)) || return 1; done
    for ((i=0;i<n;i++)); do
        [[ ${lines[i+3]} =~ ^[[:print:]]{128,480}$ ]] || return 1
    done
    layer=("${a[@]}") output=("${b[@]}")
    learned=$total saved_at=$total memory_slot=$slot feedback=LOAD
    history=("${lines[@]:3:n}")
    return 0
}

brain_load() {
    brain_read_slot 0 || :
    brain_read_slot 1 || :
}
