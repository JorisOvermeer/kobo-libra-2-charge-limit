#!/bin/sh
# NickelDBus provides two buttons per dialog. Only explicit confirmation
# can run an action. A rejected dialog never changes the charging limit.
PATH=/usr/bin:/bin
service=/usr/local/libracharge2/service.sh
lock=/tmp/libracharge-v2/popup
mkdir "$lock" || exit 0
trap 'rmdir "$lock"' EXIT

dialog() {
    reply=$(qndb -t 180000 -s dlgConfirmResult -m "$@") || exit 1
    case "$reply" in
        "dlgConfirmResult 1") choice=yes ;;
        "dlgConfirmResult 0") choice=no ;;
        *) exit 1 ;;
    esac
}

ask() {
    dialog dlgConfirmAcceptReject "Libra 2 Charge" "$1" "$2" "$3"
}

# Both buttons navigate. Hide the X and ignore outside taps here because
# Nickel reports those exactly like pressing the second button.
branch() {
    qndb -m dlgConfirmCreate &&
    qndb -m dlgConfirmSetTitle "Libra 2 Charge" &&
    qndb -m dlgConfirmSetBody "$1" &&
    qndb -m dlgConfirmSetAccept "$2" &&
    qndb -m dlgConfirmSetReject "$3" &&
    qndb -m dlgConfirmSetModal true &&
    qndb -m dlgConfirmShowClose false || exit 1
    dialog dlgConfirmShow
}

status=$(sh "$service" status) || exit 1
ask "$status" "Options" "Close"
[ "$choice" = yes ] || exit 0
branch "Change charging settings or open battery readings and maintenance." "Charging" "Tools"
if [ "$choice" = yes ]; then
    branch "Change the saved maximum or allow one full charge." "Limit" "100% once"
    if [ "$choice" = yes ]; then
        branch "Choose a group of limits. Off allows full charging." "70% or 80%" "90% or Off"
        if [ "$choice" = yes ]; then
            branch "Choose a maximum for every charge." "70%" "80%"
            if [ "$choice" = yes ]; then limit=70; else limit=80; fi
        else
            branch "Save a 90% maximum or allow full charging." "90%" "Turn off"
            if [ "$choice" = yes ]; then limit=90; else limit=off; fi
        fi
        if [ "$limit" = off ]; then
            ask "Allow full charging until you enable the limit again?" "Turn off" "Cancel"
            set -- disable
        else
            ask "Save a $limit% limit and cancel any one-time override? Charging can resume at $((limit-5))%." "Save $limit%" "Cancel"
            set -- enable "$limit"
        fi
    else
        ask "Allow full charging until unplugging or restarting?" "100% once" "Cancel"
        set -- once
    fi
else
    branch "View battery readings, save a report or remove the service." "Readings" "Maintenance"
    if [ "$choice" = yes ]; then
        branch "View the last six charging events or check battery rest and current." "Activity" "Rest & current"
        if [ "$choice" = yes ]; then set -- activity; else set -- resting; fi
    else
        branch "Check support and save a report or review removal instructions." "Report" "Removal"
        if [ "$choice" = yes ]; then
            ask "Check support and save LibraCharge-report.txt?" "Save report" "Cancel"
            set -- report
        else
            ask "Remove the charge service and its NickelMenu entry? Turn off the limit first, verify normal charging and wait 10 seconds. Remove the KOReader plugin separately." "Remove service" "Cancel"
            set -- remove
        fi
    fi
fi
case "$1" in
    activity|resting) ;;
    *) [ "$choice" = yes ] || exit 0 ;;
esac
result=$(sh "$service" "$@" 2>&1)
qndb -m dlgConfirmAccept "Libra 2 Charge" "${result:-No response. Check charging status.}" "Close"
