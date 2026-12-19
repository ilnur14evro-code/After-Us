#!/usr/bin/env bash
if ((BASH_VERSINFO[0]<5)); then echo 'Bash 5+ required'; exit 1; fi
export LC_ALL=C
root=${BASH_SOURCE[0]%/*}
[[ $root == "${BASH_SOURCE[0]}" ]] && root=.
for module in config world/street core/input render/raycast render/screen core/engine; do
    source "$root/$module.sh" || exit 1
done
if [[ ${BASH_SOURCE[0]} == "$0" && ! $1 ]]; then loot_save="$HOME/.after-us-$seed.loot"; save="$HOME/.after-us-$seed.doors"; fi
street
if [[ ${BASH_SOURCE[0]} == "$0" && $1 == --watch ]]; then
    helper_count=${ASH_HELPERS:-3}
    [[ $helper_count =~ ^[0-3]$ ]] || { echo "ASH_HELPERS: 0..3" >&2; exit 1; }
    watching=1; brain_file="$HOME/.after-us-$seed.brain"; brain_init; brain_load; fi
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    case $1 in
        --bench) benchmark ;;
        --help) echo 'bash game.sh [--bench | --watch] | ASH_HELPERS=0..3 | [ ] FOV | Arrows or WASD, tap left or right to turn, QE F I M X R/V P H 0' ;;
        *) play ;;
    esac
fi
