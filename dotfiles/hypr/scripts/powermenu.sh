# CMDs
uptime="`uptime -p | sed -e 's/up //g'`"
host=`hostname`

# Options
shutdown=' Shutdown'
reboot=' Reboot'
lock=' Lock'
suspend=' Hibernate'
logout=' Logout'

chosen=$(echo -e "$lock\n$reboot\n$logout\n$suspend\n$shutdown" | wofi -dmenu -w 5 -L 3)

case ${chosen} in
    $shutdown)
		systemctl poweroff
        ;;
    $reboot)
		systemctl reboot
        ;;
    $lock) hyprlock ;;
    $suspend)
		hyprlock && systemctl suspend
        ;;
    $logout)
		hyprctl dispatch 'hl.dsp.exit()'
        ;;
esac
