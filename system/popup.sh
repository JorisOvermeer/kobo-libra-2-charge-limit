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

status=$(sh "$service" summary) || exit 1
ask "$status" "Uninstall" "Close"
[ "$choice" = yes ] || exit 0
ask "Turn off the limit and uninstall the shared charge service and its NickelMenu entry? KOReader charging controls will stop working. The KOReader plugin files will stay installed." "Uninstall" "Cancel"
[ "$choice" = yes ] || exit 0

# Keep the service in place if restoring normal charging is still pending.
if sh "$service" disable >/dev/null; then
    sleep 10
    result=$(sh "$service" remove) || result="Removal failed. Check the service before retrying."
else
    result="Could not disable the limit. The service is still installed."
fi
qndb -m dlgConfirmAccept "Libra 2 Charge" "$result" "Close"
