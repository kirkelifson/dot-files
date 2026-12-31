# /root/.zprofile on the live ISO — kicks off the installer after autologin.
if [[ $(tty) == /dev/tty1 ]]; then
    /root/autostart.sh
fi
