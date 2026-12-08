# Testing on the real iPad

The target iPad (5th generation, iPadOS 16.7) can't be debugged by Xcode 27,
which supports on-device debugging only for iOS 17 and later. Apple's
Configurator tools still work with it, so the loop on the device is
**build → install → watch the log**.

## One-time setup

1. Install **Apple Configurator** from the Mac App Store.
2. On the iPad, set **Settings → Display & Brightness → Auto-Lock** to **Never**.
3. Connect the iPad by USB and tap **Trust** on the iPad.
4. Register the iPad's UDID in the Apple Developer account
   (**Certificates, IDs & Profiles → Devices → +**) if Xcode doesn't do it.
5. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and set
   `DEVELOPMENT_TEAM`.

The command-line tool lives inside the app; call it by full path (or choose
**Apple Configurator → Install Automation Tools…** to get `cfgutil` on `PATH`):

```bash
CFG="/Applications/Apple Configurator.app/Contents/MacOS/cfgutil"
"$CFG" list                                    # attached devices, ECID, UDID
"$CFG" --format JSON get firmwareVersion batteryCurrentCapacity batteryIsCharging isSupervised
"$CFG" syslog | grep -i hestia                 # live device log
"$CFG" install-app path/to/Hestia.ipa          # install a signed build
"$CFG" restart
```

## Loop

1. Day-to-day work and automated tests run in the iPad simulator
   (`./scripts/check.sh`).
2. For device checks (camera, memory, look on the real screen), archive and
   export a development-signed `.ipa`, install it with `cfgutil install-app`,
   and follow `cfgutil syslog`. Hestia logs with `os.Logger`; mark values that
   are safe to show as `privacy: .public`, and never log secrets or calendar
   contents.
3. Things only a person can judge (what the screen shows) come back as
   numbered check steps in the PR, plus a screenshot when layout matters.

Optional: Xcode 26.6 supports debugging on iOS 15+, but Apple lists it for macOS
Tahoe 26.x only; on a newer macOS it may not run. Don't depend on it.

## Don't

- Don't supervise or erase the iPad outside the setup guide; supervising wipes it.
