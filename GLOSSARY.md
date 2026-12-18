# Apple Juice

JuicyBar (public name; "Apple Juice" is the project codename) is a Mac menu-bar app that shows the battery level of every Apple device the owner has, without installing anything on those devices.

## Language

**Dispositivo** (Device):
An iPhone or iPad that the Mac reads over the local network, using an authorization granted once by cable.
_Avoid_: iDevice, telefono, client

**Accessorio** (Accessory):
A Bluetooth peripheral the Mac reads directly: AirPods, Magic Keyboard, Magic Mouse, Magic Trackpad.
_Avoid_: periferica, device

**Autorizzazione** (Pairing):
The one-time trust between this Mac and a Dispositivo, created over cable ("Autorizza questo computer"); without it a Dispositivo cannot be read.
_Avoid_: abbinamento, trust

**Lettura** (Reading):
One battery level of one Dispositivo or Accessorio, with the moment it was taken.
_Avoid_: sample, poll

**Ultima lettura** (Last reading):
The most recent successful Lettura, shown greyed out with its age when the source is no longer reachable.
_Avoid_: cache, valore vecchio

**Soglia** (Threshold):
The single battery percentage below which the app sends a low-battery notification.
_Avoid_: limite, alert level

**Licenza** (License):
The key a buyer receives after paying, entered once in JuicyBar to unlock it on that Mac.
_Avoid_: seriale, codice, attivazione
