//@ pragma IconTheme Papirus
// Единый процесс Quickshell: все панели/оверлеи в одном экземпляре.
// Компоненты лежат в подкаталогах этого конфига и импортируются как модули.
import Quickshell
import QtQuick

import "volumeosd"
import "calendarpopup"
import "sysinfooverlay"
import "langoverlay"
import "notificationpanel"
import "controlcenter"
import "musiclyrics"

Scope {
    VolumeOsd {}
    CalendarPopup {}
    SysinfoOverlay {}
    LangOverlay {}
    NotificationPanel {}
    ControlCenter {}
    MusicLyrics {}
}
