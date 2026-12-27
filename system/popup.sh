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
branch "Set or turn off the limit, allow one full charge, or save a support report." "Limit" "Other"
if [ "$choice" = yes ]; then
    branch "Choose a permanent setting. You can cancel on the next screen." "Limit to 80%" "Turn off"
    if [ "$choice" = yes ]; then
        ask "Save an 80% limit and cancel any one-time override?" "Save 80%" "Cancel"
        set -- enable 80
    else
        ask "Allow full charging until you enable the limit again?" "Turn off" "Cancel"
        set -- disable
    fi
else
    branch "Allow one full charge or check support and save a report." "100% once" "Report"
    if [ "$choice" = yes ]; then
        ask "Allow full charging until unplugging or restarting?" "100% once" "Cancel"
        set -- once
    else
        ask "Check support and save LibraCharge-report.txt?" "Save report" "Cancel"
        set -- report
    fi
fi
[ "$choice" = yes ] || exit 0
result=$(sh "$service" "$@" 2>&1)
qndb -m dlgConfirmAccept "Libra 2 Charge" "${result:-No response. Check charging status.}" "Close"
