# /etc/profile.d/xcesp-firstlogin.sh — XCESP installer: offer the first
# setup (management address, licence information) on the first interactive
# login of an administrator, until it has been completed once.
if [ -f /var/lib/xcesp/firstboot-pending ] && [ -t 0 ] && [ -t 1 ]; then
    case " $(id -nG 2>/dev/null) " in
        *" sudo "*|*" root "*)
            echo ""
            echo "XCESP: first setup not done yet (management address, licences)."
            printf "Run it now? [Y/n] "
            read -r _xcesp_ans
            case "$_xcesp_ans" in
                n|N|no|NO) echo "Run it later with: sudo xcesp-setup" ;;
                *) sudo /usr/sbin/xcesp-setup ;;
            esac
            unset _xcesp_ans
            ;;
    esac
fi
# Security updates the installer could not apply (offline install, 1.0.10+):
# remind administrators until an upgrade has run: the security index was
# downloaded after the install AND dpkg ran after that download.
if [ -f /var/lib/xcesp/upgrade-pending ] && [ -t 1 ]; then
    _xcesp_done=0
    for _f in /var/lib/apt/lists/*debian-security*Packages*; do
        [ -f "$_f" ] && [ "$_f" -nt /var/lib/xcesp/upgrade-pending ] \
            && [ /var/log/dpkg.log -nt "$_f" ] && _xcesp_done=1
    done
    if [ "$_xcesp_done" = 1 ]; then
        sudo -n rm -f /var/lib/xcesp/upgrade-pending 2>/dev/null || true
    else
        echo ""
        echo "XCESP: Debian security updates were not applied during the install."
        echo "       Run: sudo apt update && sudo apt upgrade"
    fi
    unset _xcesp_done _f
fi
