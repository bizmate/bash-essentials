#!/usr/bin/env bash
global_args=("$@");
function argValue {
    for word in "${global_args[@]}"
    do
        IFS='=' read -r -a arrIN <<< "$word"
        if [ "$1" == "${arrIN[0]}" ]
        then
            echo "${arrIN[1]}"
            return;
        fi
    done
}