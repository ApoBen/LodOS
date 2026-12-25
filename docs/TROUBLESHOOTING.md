# Troubleshooting

> [Türkçe (TROUBLESHOOTING.tr.md)](TROUBLESHOOTING.tr.md) · [FAQ](FAQ.md) · [Supported Devices](DEVICES.md)

## Setup stops with a download error
Check the connection and try again; a cut download continues. A "404" means the release files are not there: an APK you built yourself cannot download them until that release is published.

## "Not enough storage"
The setup screen says how much is needed. Free that much, or choose a smaller edition.

## The desktop closes by itself
Android stopped it. Turn off the child process restriction in Developer options, exclude LodOS from battery optimisation, and on Xiaomi phones allow autostart. LodOS has a screen for this.

## The screen stays black or frozen
Close LodOS from Android's recent apps and open it again. If it repeats, send a bug report and say what you did just before.

## A Linux program does not open
- Blender and Audacity do not run yet.
- Some programs need X11 OpenGL, which is missing; they may show a warning and draw in software, or close.
- Try it from the console to see the message.

## A Windows game does not start or is slow
Look it up in [OYUNLAR.md](OYUNLAR.md). Games with Steam's own copy protection and anti-cheat games do not start. Try a lower resolution in the game's settings.

## The store downloads much more than the app's size
The first store app also downloads the shared base it needs, about 700 MB.

## No sound from a microphone
Android asks for the permission when a Linux program first records. If you refused, allow it in Android's settings for LodOS.

## Still stuck
Use **Bug report** in the app, check the file, and attach it to an issue.
