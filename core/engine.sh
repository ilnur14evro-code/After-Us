fps=0 input_us=0 logic_us=0 ray_us=0 buffer_us=0 output_us=0 frame_us=0

clock_us() {
    local stamp=$EPOCHREALTIME
    now=${stamp/./}
}

# Count visible draws during the trailing second, including time spent
# waiting for keys. Counter-only refreshes and helper frames do not count.
frame_rate() {
    local stamp=$1
    while ((rate_head<rate_tail && timestamps[rate_head]<=stamp-1000000)); do
        unset 'timestamps[rate_head]'
        ((rate_head++))
    done
    if (($2)); then timestamps[rate_tail++]=$stamp; fi
    ((fps=rate_tail-rate_head))
    return 0
}

idle_rate() {
    local old=$fps
    ((fps && width>=32 && height>=8 && !resize)) || return 0
    clock_us
    frame_rate "$now" 0
    if ((fps!=old)); then
        printf '\033[1;1HFPS %3d' "$fps"
        previous[0]=''
    fi
}

draw() {
    local a b c
    clock_us; a=$now
    if [[ $mode == view ]] && ((width>=32 && height>=8)); then cast; fi
    clock_us; b=$now
    if ((live_display)); then frame_rate "$b" 1; fi
    compose
    clock_us; c=$now
    printf '%s' "$frame"
    clock_us
    ((ray_us=b-a,buffer_us=c-b,output_us=now-c,
      frame_us=now-a+input_us+logic_us))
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
    trap 'restore_screen; if ((watching)); then pool_stop; brain_save; elif ((campaign)); then save_world; fi' EXIT
    # Guard against echo between Bash reads when stty is available.
    if command -v stty >/dev/null && tty_state=$(stty -g); then stty -echo || tty_state=; fi
    trap 'exit 130' INT TERM HUP
    if ((watching)); then
        trap '' PIPE
        pool_start
    fi
    rate_head=0 rate_tail=0 timestamps=() live_display=1
    printf '\033[?1049h\033[?25l\033[?1006h\033[?1000h'
    clock_us; ambient_due=$((now+5000000))
    while ((running)); do
        if ((campaign)) && [[ $time_mode != turn ]]; then clock_us; ambient_tick "$now"; fi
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
            if ((watching && !paused && status>128 && !resize)); then watch_input tick; else idle_rate; fi
            continue
        fi
        clock_us; start=$now
        decode_key
        [[ $tty_state ]] || previous=()
        [[ $key ]] || continue
        clock_us; ((input_us=now-start)); start=$now
        if ((watching)); then watch_input "$key"; elif ((campaign)); then campaign_key "$key"; else action "$key"; fi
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
    brain_forward
    for ((a=0;a<7;a++)); do
        ((score=values[a]+RANDOM%7))
        if ((score>best)); then best=$score choice=$a; fi
    done
    if ((RANDOM%100<explore_pct)); then choice=$((RANDOM%7)); fi
    last_key=${controls[choice]}
    prior=$signature
    pending=1
    ((++steps))
}

brain_forward() {
    local h i a z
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
        ((values[a]=z/32))
    done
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
    result_reward=$reward
    train_action "$reward" 1
    pending=0
    ((++updates,++learned))
}

train_action() {
    local h i j k w delta err
    ((err=($1-values[choice])/$2))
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
    if (( !paused && helper_count )); then pool_tick; fi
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

# One long-lived Bash coprocess per helper. Only the observer reads the
# keyboard, owns the checkpoint, or draws to the terminal. One credit buys
# one step; a slow helper cannot build up a queue of unprocessed frames.
helper_loop() {
    trap - EXIT INT TERM HUP WINCH PIPE
    local index=$1 token
    brain_file= save= loot_save= helper_count=0
    history=() trace=() signature= learned=0 steps=0 updates=0 pending=0
    cols=32 rows=18 debug=0 NO_COLOR=1 mode=view paused=0
    ((seed=(seed+104729*index)%1000000000,angle=(index*11)%36,
      explore_pct=index*20-5))
    street
    layout
    draw >/dev/null
    while IFS= read -r token; do
        [[ $token == step ]] || break
        brain_choose
        action "$last_key"
        draw >/dev/null
        printf '%d %d %s\n' "$choice" "$result_reward" "${inputs[*]}" || break
    done
}

pool_start() {
    local i
    helper_pid=() helper_in=() helper_out=() busy=() received=()
    shared_steps=0
    for ((i=1;i<=helper_count;i++)); do
        # Bash warns for concurrent named coprocs. Keep separate handles.
        case $i in
            1) coproc ASH1 { helper_loop 1; } ;;
            2) coproc ASH2 { helper_loop 2; } ;;
            3) coproc ASH3 { helper_loop 3; } ;;
        esac 2>/dev/null
        helper_pid[i]=$!
        local -n pair="ASH$i"
        helper_out[i]=${pair[0]}
        helper_in[i]=${pair[1]}
    done
}

# Replay a peer's state/action/reward through our own current network.
# A smaller update keeps the live agent's own experience influential.
learn_sample() {
    local choice=$1 reward=$2
    shift 2
    local -a inputs=("$@") hidden=() values=()
    ((${#inputs[@]}==25)) || return 1
    brain_forward
    train_action "$reward" 2
    ((++shared_steps))
}

pool_tick() {
    local i fd
    local -a sample
    for i in "${!helper_pid[@]}"; do
        fd=${helper_out[i]}
        if ((busy[i])); then
            if ! read -r -t 0 -u "$fd" 2>/dev/null; then
                kill -0 "${helper_pid[i]}" 2>/dev/null || pool_close "$i"
                continue
            fi
            if ! read -r -u "$fd" -t 0.1 -a sample 2>/dev/null; then
                pool_close "$i"
                continue
            fi
            learn_sample "${sample[@]}" && ((++received[i]))
        fi
        if printf 'step\n' 2>/dev/null >&"${helper_in[i]}"; then
            busy[i]=1
        else
            pool_close "$i"
        fi
    done
}

pool_close() {
    local i=$1 fd
    fd=${helper_in[i]}
    if [[ $fd ]]; then
        printf "stop\n" 2>/dev/null >&"$fd" || :
        exec {fd}>&-
    fi
    wait "${helper_pid[i]}" 2>/dev/null || :
    unset 'helper_pid[i]' 'helper_in[i]' 'helper_out[i]' 'busy[i]'
}

pool_stop() {
    local i
    for i in "${!helper_pid[@]}"; do pool_close "$i"; done
}
