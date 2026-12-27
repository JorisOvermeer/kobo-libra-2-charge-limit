#!/bin/sh
# Kobo Libra 2. Run via sh. Installed package never accepts alternate hardware paths.
PATH=/usr/bin:/bin:/usr/sbin:/sbin
export PATH
umask 077
R=/tmp/libracharge-v2
P=/sys/class/power_supply
I=/sys/bus/i2c/devices
MODEL=/mnt/onboard/.kobo/version
D=/usr/local/libracharge2
SELF=$D/service.sh
NM=/mnt/onboard/.adds/nm/libracharge
CFG=$D/limit
RULE=/etc/udev/rules.d/99-libracharge2.rules
mkdir -p "$R" || exit 1
readval() { cat "$1" 2>/dev/null; }
event() {
    printf '%s %s\n' "$(date '+%H:%M:%S')" "$*" >> "$R/events"
    if [ "$(wc -l < "$R/events")" -gt 100 ]; then
        tail -n 60 "$R/events" > "$R/short.$$" && mv "$R/short.$$" "$R/events"
    fi
}
preference() {
    pref=$(readval "$CFG")
    case "$pref" in 70|80|90) ;; *) pref=off;; esac
}
save() {
    printf '%s\n' "$1" > "$CFG.$$" && mv -f "$CFG.$$" "$CFG" && [ "$(readval "$CFG")" = "$1" ]
}
device_ok() {
    [ -r "$MODEL" ] || return 1
    case "$(cut -d, -f1 "$MODEL" 2>/dev/null)" in N418*) ;; *) return 1;; esac
    [ "$(cut -d, -f6 "$MODEL" 2>/dev/null | tr -d '\r\n')" = 00000000-0000-0000-0000-000000000388 ]
}
power() {
    input=unknown
    for d in "$P"/*; do
        case "$(readval "$d/type")" in USB*|Mains|Wireless)
            case "$(readval "$d/online")" in
                1) input=1 ;;
                0) [ "$input" = 1 ] || input=0 ;;
            esac ;;
        esac
    done
}
identify() {
    chip=none
    for f in "$I"/*/name; do
        [ -f "$f" ] || continue
        name=$(readval "$f")
        case "$name" in
            bd71828|ricoh619)
                if [ "$chip" != none ]; then chip=ambiguous; break; fi
                chip=$name ;;
        esac
    done
    model=$(cut -d, -f6 "$MODEL" 2>/dev/null | tr -d '\r\n' | tail -c 3)
    case "$(cut -d, -f1 "$MODEL" 2>/dev/null)" in N418*) ;; *) model=unknown;; esac
    bat=none; count=0
    for b in battery mc13892_bat bd71827_bat; do
        [ "$(readval "$P/$b/type")" = Battery ] || continue
        [ -f "$P/$b/capacity" ] || continue
        bat=$b; count=$((count+1))
    done
    B=$P/$bat
    cap=$(readval "$B/capacity")
    volt=$(readval "$B/voltage_now")
    amps=$(readval "$B/current_now")
    status=$(readval "$B/status")
    power
    control=none
    if [ -f "$B/charge_behaviour" ] && [ -w "$B/charge_behaviour" ]; then
        modes=$(readval "$B/charge_behaviour" | tr -d '[]')
        case " $modes " in *" auto "*) case " $modes " in *" inhibit-charge "*) control=charge_behaviour;; esac;; esac
    fi
    if [ "$control" = none ] && [ "$chip" = bd71828 ] && [ -f "$B/charging" ] && [ -w "$B/charging" ]; then
        case "$(readval "$B/charging")" in 0|1) control=charging;; esac
    fi
    reason=ready
    [ "$input" != unknown ] || reason="No reliable external power reading"
    case "$status" in Charging|Discharging|Full|"Not charging") ;; *) reason="Missing or unknown battery status";; esac
    case "$input:$status" in
        0:Charging) reason="Power readings disagree";;
        1:Discharging)
            # A paused battery may power part of the load. Only recognize an
            # existing hold when its exact switch still reads disabled.
            case "$(readval "$R/held"):$control:$(readval "$B/$control")" in
                "$bat charging:charging:0"|"$bat charge_behaviour:charge_behaviour:"*"[inhibit-charge]"*) ;;
                *) reason="Power readings disagree";;
            esac ;;
    esac
    [ "$control" != none ] || reason="No supported driver switch"
    case "$volt" in [234][0-9][0-9][0-9][0-9][0-9][0-9]) ;; *) reason="Missing or invalid battery voltage";; esac
    case "$cap" in [0-9]|[1-9][0-9]|100) ;; *) reason="Invalid capacity";; esac
    [ "$count" = 1 ] || reason="Missing or ambiguous battery"
    case "$chip" in bd71828|ricoh619) ;; *) reason="Unknown or ambiguous power chip";; esac
    command -v setsid >/dev/null || reason="Missing setsid"
    device_ok || reason="Libra 2 model code 388 required"
    if [ -e /tmp/libracharge-v1/run ] || [ -e /tmp/libracharge-v1/held ]; then reason="Stop the older limiter first"; fi
    if [ -d /mnt/onboard/.adds/koreader/plugins/chargelimit.koplugin ]; then reason="Remove competing KOReader limiter first"; fi
    if [ -e /usr/local/chargelimit ] || [ -e /etc/udev/rules.d/99-chargelimit.rules ]; then reason="Remove the other system limiter first"; fi
}
report() {
    echo "Libra 2 Charge 2.2"
    printf 'Model code: %s\nChip: %s\nKernel: %s\nBattery: %s\nSwitch: %s\nResult: %s\n' "$model" "$chip" "$(uname -r)" "$bat" "$control" "$reason"
    printf 'Capacity: %s%%\nBattery uV: %s\nBattery uA: %s\nStatus: %s\nExternal power: %s\n' "$cap" "$volt" "${amps:-unknown}" "$status" "$input"
    printf 'Firmware: %s\n' "$(cut -d, -f3 "$MODEL" 2>/dev/null)"
    echo "Rest check: 6 consecutive current readings within +/-5 mA, at least 10 seconds apart. Electrical bypass is not measured."
    if [ -w /sys/class/rtc/rtc0/wakealarm ]; then echo "RTC wake alarm available"; else echo "RTC wake alarm unavailable"; fi
    if ! command -v setsid >/dev/null; then echo "No setsid available"; fi
    for d in "$P"/*; do
        [ -d "$d" ] || continue
        printf '%s type=%s online=%s\n' "${d##*/}" "$(readval "$d/type")" "$(readval "$d/online")"
        for a in charging charge_behaviour charge_control_end_threshold; do
            [ -f "$d/$a" ] && printf '  %s=%s\n' "$a" "$(readval "$d/$a")"
        done
    done
    return 0
}
# Restrict every write, including recovery, to the exact switch we own.
switch() {
    case "$1" in battery|mc13892_bat|bd71827_bat) ;; *) return 1;; esac
    case "$2:$3" in
        charging:on) value=1;; charging:off) value=0;;
        charge_behaviour:on) value=auto;; charge_behaviour:off) value=inhibit-charge;;
        *) return 1;;
    esac
    file=$P/$1/$2
    [ -f "$file" ] && [ -w "$file" ] || return 1
    if [ "$3" = off ]; then
        preference
        [ "$pref" = "$limit" ] && [ ! -e "$R/override" ] && [ ! -e "$R/stop" ] || return 1
    fi
    [ "$(readval "$P/$1/type")" = Battery ] || return 1
    printf '%s\n' "$value" > "$file" || return 1
    got=$(readval "$file")
    case "$got" in "$value"|*"[$value]"*) return 0;; esac
    # Some drivers return zero for 'charging' whenever unplugged.
    return 1
}
restore() {
    [ -f "$R/held" ] || return 0
    read -r oldbat oldctl < "$R/held" || return 1
    if switch "$oldbat" "$oldctl" on; then
        rm -f "$R/held"
        event "Normal charging allowed again."
        return 0
    fi
    event "Restore unverified - reconnect power and check status"
    return 1
}
publish() {
    printf '%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n' "$state" "$cap" "$delay" "$input" "$limit" "$detail" "${rest_count:-0}" "${observed:-0}" > "$R/view.$$" && mv "$R/view.$$" "$R/view"
}
finish() {
    trap '' TERM INT HUP
    case "$detail" in
        "Stop requested"|"Full charge allowed"*|"Unplugged"*) ;;
        *) : > "$R/failed" ;;
    esac
    state=Stopped; delay=0
    if ! restore; then state="Recovery pending"; fi
    publish
    case "$detail" in
        Unplugged*) event "Unplugged. Saved limit $limit%." ;;
        "Stop requested") event "Monitoring stopped." ;;
        *) event "Monitoring stopped. $detail" ;;
    esac
    rm -f "$R/pid" "$R/stop" "$R/once" "$R/check"
    if [ -n "$guard" ] && ! kill -0 "$guard" 2>/dev/null; then
        if [ -e "$R/held" ]; then
            sh "$SELF" watch "$$" </dev/null >/dev/null 2>&1 &
        else
            rm -f "$R/watch"
            rmdir "$R/run"
        fi
    fi
    exit 0
}
# Linux uptime is monotonic. Use tenths of seconds to fit 32-bit shells.
# Start the clock AFTER the switch write. Stamp each observation BEFORE reading.
clock_ds() {
    awk 'NR==1 && $1 ~ /^[0-9]+[.][0-9]+$/ {printf "%.0f", int($1*10)}' /proc/uptime
}
assess() {
    state=Paused; delay=120
    if [ -z "$observed" ] || [ -z "$paused_at" ] || [ "$observed" -lt "$paused_at" ]; then
        detail="Pause requested. Waiting for the 10-second check."
        return 0
    fi
    # Extra tick prevents rounding down the ten-second minimum.
    if [ "$((observed-paused_at))" -lt 101 ]; then
        detail="Pause requested. Waiting for the 10-second check."
        return 0
    fi
    magnitude=${amps#-}
    case "$magnitude" in
        ''|*[!0-9]*|?????????*) magnitude= ;;
    esac
    if [ "$status" = Charging ] || [ "$cap" -gt "$baseline" ] ||
       { [ -n "$magnitude" ] && [ "$amps" -gt 50000 ]; }; then
        rest_count=0; last_rest=; confirmed=0
        detail="Charging may continue. Checking again."
        delay=60
        if [ "$failures" = 0 ]; then
            failures=1; suspect_at=$observed
        elif [ "$((observed-suspect_at))" -ge 101 ]; then
            detail="Could not confirm cutoff. Check the charger and battery."
            return 1
        fi
        return 0
    fi
    failures=0
    if [ -z "$magnitude" ]; then
        rest_count=0; last_rest=; confirmed=0
        detail="Pause switch on. No current reading to verify it."
        return 0
    fi
    if [ "$amps" -gt 5000 ]; then
        rest_count=0; last_rest=; confirmed=0
        detail="Pause requested. Current is still above 5 mA."
        return 0
    fi
    if [ "$confirmed" = 0 ]; then
        event "Charging stopped at $cap%."
        confirmed=1
    fi
    # Negative current means discharge. Do not average it against charging.
    if [ "$magnitude" -gt 5000 ]; then
        rest_count=0; last_rest=
        detail="Charging stopped. Battery is supplying power."
        return 0
    fi
    if [ -n "$last_rest" ] && [ "$((observed-last_rest))" -gt 600 ]; then
        rest_count=0; last_rest=
    fi
    if [ -z "$last_rest" ] || [ "$((observed-last_rest))" -ge 101 ]; then
        last_rest=$observed
        if [ "$rest_count" = 0 ]; then : > "$R/rest"; fi
        printf '%s %s uA\n' "$(date '+%H:%M:%S')" "$amps" >> "$R/rest"
        if [ "$rest_count" -ge 6 ]; then
            tail -n 6 "$R/rest" > "$R/rest.$$" && mv "$R/rest.$$" "$R/rest"
        fi
        if [ "$rest_count" -lt 6 ]; then rest_count=$((rest_count+1)); fi
    fi
    if [ "$rest_count" -ge 6 ]; then
        detail="Battery appears to be resting. Six readings within +/-5 mA."
    else
        detail="Charging stopped. Checking whether the battery is resting."
    fi
    return 0
}
tick() {
    observed=$(clock_ds)
    identify
    if [ "$input" = 0 ]; then
        rm -f "$R/override" "$R/failed"
        : > "$R/recheck"
        detail="Unplugged"
        return 1
    fi
    # USB storage sharing can temporarily hide the model file.
    if [ ! -r "$MODEL" ]; then detail="Stop requested"; return 1; fi
    # On N418 the AC/USB event can precede the battery status update.
    # This one mismatch is retryable. Never use it to initiate a pause.
    settling=0
    if [ "$reason" = "Power readings disagree" ] && [ "$input" = 1 ] && [ "$status" = Discharging ] && [ "$control" != none ]; then
        settling=1
    elif [ "$reason" != ready ]; then
        detail=$reason; return 1
    fi
    if [ "$bat/$control/$chip" != "$binding" ]; then detail="Hardware identity changed"; return 1; fi
    preference
    if [ "$pref" = off ]; then detail="Stop requested"; return 1; fi
    limit=$pref
    if [ -f "$R/override" ]; then
        restore || { detail="Cannot confirm normal charging"; return 1; }
        state=Override; detail="Full charge until unplugged"; delay=0
        record_state
        return 0
    fi
    if [ "$settling" = 1 ] && [ ! -f "$R/held" ]; then
        state=Monitoring; delay=60
        detail="Waiting for battery status to match external power"
        retries=$((retries+1))
        if [ "$retries" = 1 ]; then event "Plugged in, status=$status current=${amps:-unknown}uA. Waiting before cutoff"; fi
        record_state
        return 0
    fi
    if [ "$retries" -gt 0 ]; then
        event "Battery status settled after $retries checks: $status $cap%"
        retries=0
    fi
    # While paused, Discharging is possible with external power present.
    # Still require our recorded hold, the correct switch and current checks.
    if [ -f "$R/held" ] && [ "$cap" -le "$((limit-5))" ]; then
        restore || { detail="Cannot verify resume"; return 1; }
    fi
    if [ ! -f "$R/held" ] && [ "$cap" -ge "$limit" ]; then
        case "$control:$(readval "$B/$control")" in
            charging:1|charge_behaviour:auto|charge_behaviour:*"[auto]"*) ;;
            *) detail="Driver already inhibited or unavailable"; return 1;;
        esac
        printf '%s %s\n' "$bat" "$control" > "$R/lease" && mv "$R/lease" "$R/held" || { detail="Cannot record recovery state"; return 1; }
        [ ! -e "$R/stop" ] && kill -0 "$guard" 2>/dev/null || { detail="Cancel before cutoff"; return 1; }
        switch "$bat" "$control" off || { detail="Cutoff not confirmed"; return 1; }
        paused_at=$(clock_ds)
        rm -f "$R/rest"
        baseline=$cap; failures=0; rest_count=0; last_rest=; confirmed=0
    fi
    if [ -f "$R/held" ]; then
        case "$control:$(readval "$B/$control")" in
            charging:0|charge_behaviour:inhibit-charge|charge_behaviour:*"[inhibit-charge]"*) ;;
            *) detail="Driver override lost"; return 1;;
        esac
        assess || return 1
    else
        state=Monitoring; detail="Driver allowed; cutoff at $limit%"
        gap=$((limit-cap))
        if [ "$gap" -le 3 ]; then delay=60
        elif [ "$gap" -le 10 ]; then delay=120
        elif [ "$gap" -le 30 ]; then delay=300
        else delay=600; fi
        now=$(date +%s)
        if [ -n "$prev" ] && [ "$cap" -gt "$prev" ] && [ "$now" -gt "$prevtime" ]; then
            estimate=$(((now-prevtime)*gap/(2*(cap-prev))))
            [ "$estimate" -ge 60 ] || estimate=60
            [ "$estimate" -ge "$delay" ] || delay=$estimate
        fi
        if [ "$prev" != "$cap" ]; then prev=$cap; prevtime=$now; fi
    fi
    record_state
}
record_state() {
    publish
    if [ "$previous" != "$state $cap $detail" ]; then
        case "$state:$detail" in
            Paused:Pause\ requested.\ Waiting*) event "Limit reached at $cap%. Checking in 10 seconds." ;;
            Paused:Charging\ stopped.\ Checking*) : ;;
            Paused:*) event "$detail" ;;
            Override:*) event "100% allowed until unplugged." ;;
            Monitoring:Waiting*) event "Waiting for battery readings to settle." ;;
            *) event "Battery $cap%. Charging allowed up to $limit%." ;;
        esac
        previous="$state $cap $detail"
    fi
    if [ "$state" = Monitoring ] && ! ko_running; then
        rtc=/sys/class/rtc/rtc0/wakealarm
        if [ -w "$rtc" ] && pending=$(readval "$rtc") && [ -z "$pending" ]; then
            printf '+%s\n' "$delay" > "$rtc" || event "Wake alarm unavailable"
        fi
    fi
}
watch() {
    trap '' HUP INT TERM
    last=; misses=0
    while [ -e "$R/run" ]; do
        if [ -f "$R/pid" ] && kill -0 "$1" 2>/dev/null; then
            beat=$(readval "$R/beat")
            if [ "$beat" = "$last" ]; then misses=$((misses+1)); else misses=0; fi
            last=$beat
            if [ "$misses" -ge 5 ]; then
                : > "$R/stop"
                event "No heartbeat - requesting recovery"
                restore
            fi
            sleep 5
        else
            if [ -e "$R/pid" ]; then
                : > "$R/failed"
                event "Controller exited unexpectedly"
            fi
            if restore; then
                printf 'Stopped\n-\n0\n-\n-\nSee activity for last result\n' > "$R/view"
                rm -f "$R/pid" "$R/watch" "$R/stop" "$R/once" "$R/check"
                rmdir "$R/run"
                if [ -e "$R/recheck" ]; then rm -f "$R/recheck"; kick; fi
                return
            fi
            power
            if [ "$input" = 0 ]; then
                rm -f "$R/pid" "$R/watch" "$R/stop" "$R/check" "$R/override"
                rmdir "$R/run"
                return
            fi
            sleep 15
        fi
    done
}
run() {
    case "$1" in 70|80|90) limit=$1;; *) exit 1;; esac
    mkdir "$R/run" 2>/dev/null || exit 1
    rm -f "$R/view"
    echo "$$" > "$R/pid" || { rmdir "$R/run"; exit 1; }
    trap 'detail="Service terminated"; finish' INT TERM HUP
    sh "$SELF" watch "$$" </dev/null >/dev/null 2>&1 &
    guard=$!
    echo "$guard" > "$R/watch"
    identify
    binding=$bat/$control/$chip
    detail="Recovery pending"
    restore || finish
    event "Monitoring started. Limit $limit%."
    n=0; serial=0; period=1; retries=0
    while :; do
        kill -0 "$guard" 2>/dev/null || { detail="Watchdog lost"; finish; }
        [ ! -e "$R/stop" ] || { detail="Stop requested"; finish; }
        serial=$((serial+1)); echo "$serial" > "$R/beat"
        if [ "$n" -ge "$period" ] || [ "$n" = 0 ] || [ -e "$R/check" ]; then
            rm -f "$R/check"
            tick || finish
            period=$((delay/6))
            [ "$period" -ge 5 ] || period=5
            [ "$period" -le 30 ] || period=30
            case "$state" in
                Paused)
                    period=6
                    if [ "$rest_count" = 6 ]; then period=15; fi
                    case "$detail" in *10-second*) period=1;; esac ;;
                Override) period=30 ;;
            esac
            if [ "$retries" -gt 0 ]; then
                if [ "$retries" -le 10 ]; then period=1; else period=5; fi
            fi
            n=0
        fi
        sleep 2
        n=$((n+1))
    done
}
explain() {
    case "$reason" in
        ready) echo "Your Kobo has a charging switch. Test the limit while awake." ;;
        "No supported driver switch") echo "This Kobo has no charging switch this tool can use." ;;
        "No reliable external power reading"|"Power readings disagree") echo "Cannot tell if the charger is connected. Reconnect it and try again." ;;
        *battery*|"Invalid capacity") echo "Cannot verify the battery readings. Restart the Kobo and check again." ;;
        "Unknown or ambiguous power chip") echo "Cannot identify the charging chip on this Kobo." ;;
        "Missing setsid") echo "This Kobo cannot start the background charge monitor." ;;
        *limiter*) echo "Remove the other charge limiter before using this one." ;;
        *) echo "This tool requires a Kobo Libra 2. Check the saved report." ;;
    esac
}
ko_running() {
    reader=$(readval "$R/reader")
    case "$reader" in ''|*[!0-9]*) return 1;; esac
    kill -0 "$reader" 2>/dev/null && grep -q 'reader.lua' "/proc/$reader/cmdline" 2>/dev/null
}
menu_install() {
    device_ok && [ -d /mnt/onboard/.adds/nm ] || return
    [ ! -L "$NM" ] || return
    template=$D/menu_status
    if [ -x /usr/bin/qndb ] && [ -f /mnt/onboard/.adds/nickeldbus ]; then
        template=$D/menu
    fi
    cmp -s "$template" "$NM" && return
    if [ ! -e "$NM" ] || cmp -s "$D/menu10" "$NM" || cmp -s "$D/menu11" "$NM" ||
        cmp -s "$D/menu22" "$NM" || cmp -s "$D/menu_status" "$NM" || cmp -s "$D/menu" "$NM"; then
        cp "$template" /mnt/onboard/.adds/libracharge2.new &&
            mv -f /mnt/onboard/.adds/libracharge2.new "$NM"
    fi
}
describe() {
    preference
    if [ -e "$R/held" ] && { [ ! -f "$R/pid" ] || [ "$pref" = off ] || [ -f "$R/override" ]; }; then
        echo "Normal charging is unconfirmed. Reconnect a wall charger and check again."
        return
    fi
    if [ "$pref" = off ]; then
        echo "Limit OFF. Normal charging to 100% is allowed until you enable a limit."
        return
    fi
    power
    if [ "$input" = 0 ]; then
        echo "Saved limit $pref%. Unplugged. Monitoring will start on the next charger connection."
        return
    fi
    if [ -e "$R/failed" ] || [ "$input" != 1 ]; then
        echo "Saved limit $pref%. Cannot verify the cutoff. Check support and save a report."
        return
    fi
    if [ -e "$R/override" ]; then
        echo "100% allowed this time. The $pref% limit returns after unplugging or restarting."
        return
    fi
    if [ -f "$R/stop" ] || [ ! -f "$R/pid" ] || [ ! -s "$R/view" ]; then
        echo "Saved limit $pref%. Monitoring not confirmed. Check again in a few seconds."
        return
    fi
    { read -r mode; read -r level; read -r interval; read -r connected; read -r target; read -r note; read -r progress; read -r stamp; } < "$R/view"
    if [ "$pref" != "$target" ]; then echo "Saved limit $pref%. Applying change. Check again shortly."; return; fi
    if [ "$note" = "Waiting for battery status to match external power" ]; then
        echo "Saved limit $pref%. Charger detected but the battery still reports discharging. Cutoff not yet confirmed. Retrying automatically."
        return
    fi
    case "$mode" in
        Monitoring) echo "Limit ON. Last reading $level%. Charging is allowed up to $target%. This limit stays on after unplugging." ;;
        Paused)
            age_now=$(clock_ds)
            if [ -n "$stamp" ] && [ -n "$age_now" ] && [ "$((age_now-stamp))" -gt 600 ]; then
                echo "Last measurement was over a minute ago. Check again after waking the Kobo."
                return
            fi
            echo "Limit ON at $target%. Last reading $level%. $note"
            case "$progress" in [1-5]) echo "Rest check: $progress of 6 low-current readings.";; esac
            echo "Charging can resume at $((target-5))%." ;;
        *) echo "Saved limit $pref%. Checking charging. Try again shortly." ;;
    esac
}
detach() {
    setsid sh "$SELF" "$@" </dev/null >/dev/null 2>&1 &
}
# Never run a charging loop from udev. Wake the existing worker or start one.
kick() {
    preference
    if [ "$pref" = off ] && [ ! -e "$R/held" ] && [ ! -e "$R/run" ]; then return; fi
    power
    if [ "$input" = 0 ]; then
        rm -f "$R/override" "$R/failed"
        [ ! -e "$R/run" ] || : > "$R/check"
        return
    fi
    if [ -e "$R/run" ]; then
        : > "$R/check"
        [ -f "$R/pid" ] && [ ! -e "$R/stop" ] || : > "$R/recheck"
        return
    fi
    [ "$input" = 1 ] && device_ok || return
    if [ -e "$R/held" ]; then restore || return; fi
    [ "$pref" != off ] && [ ! -f "$R/failed" ] || return
    detach run "$pref"
}
case "$1" in
    boot)
        if mkdir "$R/setup" 2>/dev/null; then detach setup; fi ;;
    setup)
        trap 'rmdir "$R/setup" 2>/dev/null || :' EXIT
        # Nickel mounts the user partition later in boot.
        tries=0
        while ! device_ok; do
            tries=$((tries+1))
            [ "$tries" -lt 45 ] || exit 0
            sleep 2
        done
        menu_install
        kick ;;
    event) kick; exit 0 ;;
    sync) kick; echo "Checked" ;;
    status) describe ;;
    summary)
        preference
        if [ "$pref" = off ]; then
            printf 'Charge limit OFF\nMaximum charge 100%%\n'
        elif [ -e "$R/override" ]; then
            printf 'Charge limit temporarily OFF\nMaximum charge 100%% this time\nSaved limit %s%%\n' "$pref"
        else
            printf 'Charge limit ON\nMaximum charge %s%%\n' "$pref"
        fi
        if [ -e "$R/held" ] && { [ ! -f "$R/pid" ] || [ "$pref" = off ] || [ -e "$R/override" ]; }; then
            echo "Normal charging is unconfirmed."
        elif [ "$pref" != off ] && [ ! -e "$R/override" ]; then
            power
            if [ "$input" = 0 ]; then
                echo "Unplugged. The limit applies next time you plug in."
            elif [ "$input" != 1 ] || [ -e "$R/failed" ] || [ ! -f "$R/pid" ] || [ -e "$R/stop" ]; then
                echo "Monitoring unconfirmed. Check charging status in KOReader."
            fi
        fi ;;
    probe) identify; report ;;
    explain) identify; explain ;;
    activity)
        if [ -s "$R/events" ]; then tail -n 6 "$R/events"
        else echo "No charging activity since startup."; fi ;;
    resting)
        describe
        if [ -f "$R/pid" ] && [ -f "$R/held" ] && [ -f "$R/rest" ]; then
            case "$(sed -n '7p' "$R/view")" in [1-6]) tail -n 6 "$R/rest";; esac
        fi
        echo "Rest means six readings within +/-5 mA. This cannot prove electrical bypass." ;;
    report)
        identify
        device_ok || { echo "Kobo storage unavailable. Disconnect USB and retry."; exit 0; }
        explain
        if { report && describe && echo "Recent activity" && { [ ! -f "$R/events" ] || tail -n 25 "$R/events"; }; } > /mnt/onboard/LibraCharge-report.txt; then
            echo "Saved LibraCharge-report.txt. This check leaves charging unchanged."
        else echo "Report could not be saved."; fi ;;
    enable)
        case "$2" in 70|80|90) ;; *) echo "Choose 70%, 80% or 90%."; exit 1;; esac
        identify
        if [ "$reason" != ready ]; then
            if [ "$reason" != "Power readings disagree" ] || [ "$input" != 1 ] || [ -e "$R/held" ]; then
                echo "No change to the saved limit."; explain; exit 0
            fi
        fi
        save "$2" || { echo "Could not save your limit."; exit 1; }
        rm -f "$R/override" "$R/failed"
        kick
        [ "$input" != 1 ] || sleep 3
        describe ;;
    once)
        preference
        if [ "$pref" = off ]; then describe; exit 0; fi
        power
        if [ "$input" != 1 ]; then echo "Connect a wall charger first. Your $pref% limit is unchanged."; exit 0; fi
        : > "$R/override"
        kick
        sleep 3
        describe ;;
    disable)
        save off || { echo "Could not turn off the saved limit."; exit 1; }
        rm -f "$R/override" "$R/failed"
        if [ -e "$R/run" ]; then : > "$R/stop"; sleep 3; else restore; fi
        describe ;;
    remove)
        preference
        if [ "$pref" != off ] || [ -e "$R/run" ] || [ -e "$R/held" ]; then
            echo "Turn off the charge limit and verify normal charging first. Retry after 10 seconds."
            exit 0
        fi
        device_ok || exit 1
        rm -f "$RULE" || exit 1
        if cmp -s "$NM" "$D/menu" || cmp -s "$NM" "$D/menu_status" || cmp -s "$NM" "$D/menu22"; then rm -f "$NM"; fi
        rm -f "$D/menu" "$D/menu10" "$D/menu11" "$D/menu22" "$D/menu_status" "$D/popup.sh" "$CFG" "$SELF"
        rmdir "$D" 2>/dev/null || :
        echo "Service removed. Remove the optional plugin and restart." ;;
    run) run "$2";;
    watch) watch "$2";;
    *) exit 1;;
esac
