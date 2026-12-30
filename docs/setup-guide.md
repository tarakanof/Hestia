# Put Hestia on the wall

From a spare iPad to a panel that runs only Hestia. Every step ends with what
you should see.

> **Not yet proven:** whether Single App Mode brings Hestia back after a restart
> ([#11](https://github.com/tarakanof/Hestia/issues/11)). In the first try, on
> 2026-12-08 (iPadOS 16.7), it did not: the screen stayed black. Do [Part 6](#part-6-lock-the-ipad-to-hestia)
> while you can reach the iPad and the Mac, and run its restart test before you
> mount anything.

## What you need

- An iPad on iPadOS 16 or later, its USB cable and its charger.
- A Mac with **Xcode 26 or later** and **Apple Configurator** (Mac App Store).
- A paid Apple Developer account: Hestia is built and signed by you.
- Your Wi-Fi name and password.
- Optional: Home Assistant (family calendars, buttons, dashboard), and a smart
  plug it can switch.

Hestia needs no Apple ID on the iPad.

## Part 1. Prepare the Mac

1. In Terminal, run `git clone https://github.com/tarakanof/Hestia.git`.
   You see a new `Hestia` folder.
2. Run `cd Hestia`. All later commands run in this folder.
3. Run `cp Config/Local.xcconfig.example Config/Local.xcconfig`.
   You see no message.
4. Open `Config/Local.xcconfig`, set `DEVELOPMENT_TEAM` to your team ID (Apple
   Developer site, **Membership details**) and save. If Xcode later says the
   bundle ID is taken, set `HESTIA_BUNDLE_ID_PREFIX` in the same file to a
   prefix of your own.
5. Open **Xcode › Settings › Accounts** and add your developer account.
   You see your team in the list.
6. Install **Apple Configurator** from the Mac App Store and open it once.
   You see its empty device window.
7. Run `brew install jq`; the scripts need it. Then `jq --version` prints a
   version.

## Part 2. Supervise the iPad

> **This erases the iPad.** Everything on it is deleted. Back up what you want
> to keep. It is needed once: skip to Part 3 if the iPad is already supervised.

1. On the iPad, open **Settings › [your name] › Find My › Find My iPad** and
   turn it off. You see the switch off.
2. Connect the iPad to the Mac by USB and unplug other iPhones and iPads.
   You see the iPad in Apple Configurator, or the question in the next step.
3. If the iPad asks **Trust This Computer?**, tap **Trust** and enter the
   passcode. The iPad shows in Apple Configurator.

Then supervise it one of two ways.

### With the script (tested)

1. Run `scripts/kiosk.sh identity`. You see `Created …/Hestia/supervision`.
   Back that folder up: without it you must erase again to change the iPad's
   profiles from the Mac.
2. Run `scripts/kiosk.sh supervise --erase`. You see `Erasing the iPad…`, then
   progress for several minutes, then `"isSupervised": true`.
3. If the iPad still shows a setup screen, press the Home button. You see the
   Home Screen.
4. Run `scripts/kiosk.sh wifi "<network name>"`. You see `Wi-Fi password:`.
5. Type the password and press Return (nothing shows as you type). On the iPad,
   **Settings › Wi-Fi** shows your network connected.

### With the Apple Configurator window (not yet tried with this guide)

If you go this way, use the Configurator window for Single App Mode too: the
`scripts/kiosk.sh` commands need the identity the script creates.

1. Click the iPad, then click **Prepare** in the toolbar. You see the Prepare
   assistant.
2. Choose **Manual Configuration**, check **Supervise devices** and **Allow
   devices to pair with other computers**, uncheck **Add to Apple School Manager
   or Apple Business**, and click **Next**.
3. Choose **Do not enroll in device management service** and click **Next**. Do
   not enroll in MDM.
4. If asked to sign in to Apple School Manager or Apple Business, click
   **Skip**.
5. Create an organization (only the name is required), for example `Hestia`,
   and click **Next**.
6. Choose which Setup Assistant steps to skip (all of them is fine) and click
   **Prepare**. You see progress, then the iPad restarts.
7. On the iPad, finish any setup screens left and join your Wi-Fi.
   You see the Home Screen.

## Part 3. Install Hestia

TestFlight builds are not set up, so Hestia is installed from the Mac.

1. In Apple Configurator, note the iPad's **UDID** (**View › List**, or the
   device's info pane) and add it in the Apple Developer site under
   **Certificates, IDs & Profiles › Devices › +**. You see the iPad in the list.
2. Run `scripts/device.sh run`. After a few minutes you see `Installed.` and the
   **Hestia** icon on the iPad.
3. On the iPad, open **Settings › Privacy & Security › Developer Mode** and turn
   it on. The iPad restarts.
4. After the restart, unlock it and tap **Turn On**. **Developer Mode** shows on.

## Part 4. iPad settings and first run

1. Open **Settings › Display & Brightness › Auto-Lock** and choose **Never**.
   You see **Auto-Lock** show **Never**.
2. Plug the iPad into its charger and hold it in landscape. You see the
   charging sign by the battery.
3. Tap the **Hestia** icon. You see the clock.
4. Hestia asks for the calendar. Tap **OK** to show calendars kept on this iPad.
   If you will use Home Assistant calendars, either answer works.
5. Hestia asks for the camera. Tap **OK**, so the screen brightens when someone
   walks up. Pictures are checked on the iPad and never stored or sent.
6. Tap the screen, then the round menu button at the bottom right. A column of
   icons opens down the right edge.
7. Tap **SETUP** (the sliders icon). You see **Choose a Settings PIN**.
8. Tap 4 to 8 digits and **✓**, then the same digits and **✓** again.
   You see **Settings**. Keep the PIN: forgetting it means reinstalling Hestia.

### Weather and warnings

Everything here is in **Settings › Weather** and applies at once.

1. **Settings** is still open from step 8 above: tap **Weather**. (Later: the
   round menu button, **SETUP**, your PIN.) You see **Weather screen**,
   **Effects**, **Source**, **Warnings** and **Location**.
2. Leave **Source** on **Automatic**: Home Assistant's weather once you have
   signed in (Part 5), Apple Weather until then.
3. Without Home Assistant, type your city under **Location** and tap **Find**.
   You see **City** with its name, and **Showing** says **Apple Weather**. Apple
   Weather also needs **WeatherKit** turned on for your App ID (Apple Developer
   site, **Identifiers**, both **Capabilities** and **App Services**); without
   it Hestia says it is not set up for this build.
4. In Serbia, leave **Warnings** on **All levels** (or choose **Orange and
   red**) and choose your **Area**. You see **Issued by** and, within a minute,
   **Last read**. Until an area is chosen no warnings are read, and Hestia never
   guesses one. Outside Serbia choose **Off**.
5. Optional: choose **Weather screen** (**Day line**, **Living sky** or
   **Columns**) and **Effects** (**All**, **Calm** or **Still**).
6. Tap **Done**, then tap the temperature on Home. The weather screen opens; **×**
   closes it.

A warning shows as a triangle beside the weather on Home, from three hours
before it starts, and as a strip on the weather screen. No triangle does not
mean there is no warning: check Settings for **Last read**.

## Part 5. Home Assistant (optional)

This is also where the family calendars come from. Do it before Part 6.

1. In Home Assistant, create a user for the panel (**Settings › People › Users ›
   Add user**) without administrator rights. You see it in the list.
2. In Hestia's **Settings**, tap **Home Assistant**, then **Sign in to …** under **Home Assistant on this
   network**, or type the address and tap **Sign In**. If the iPad asks to find
   devices on your local network, tap **OK**.
3. Sign in as the panel user. You see **Connected to** with your address, and
   **Panel device** below it.
4. Tap **Calendar** on the left. For each calendar choose whose it is and, if it
   is no one person's, a colour. You see the colour beside its name.
5. Tap **Done**, then **Calendar**. You see the family's events.
6. In Home Assistant, open **Settings › Devices & services › Mobile App**. You
   see a device named **Hestia**.

### Messages from Home Assistant

An automation can put a message on the panel:

- Call `notify.mobile_app_hestia` with a `title` and a `message`. With more than
  one Hestia in Home Assistant, use `notify.send_message` with that panel's
  notify entity instead: a second Hestia would take `notify.mobile_app_hestia`
  over.
- It stays on Home until someone taps **Done**.
- Add `data: { tag: … }` to replace the message later. Send
  `clear_notification` as the message with the same tag to take it away.

## Part 6. Lock the iPad to Hestia

Single App Mode keeps Hestia in front and turns off switching apps. It needs a
supervised iPad. Without supervision, use [Guided Access](#guided-access-instead).

Stay next to the iPad with the USB cable in.

1. Open Hestia on the iPad. You see the clock.
2. On the Mac, run `scripts/kiosk.sh lock`. You see Hestia stay in front, and
   the Home button does nothing.
   (Configurator window: **Actions › Advanced › Start Single App Mode…**, choose
   **Hestia**.)

### Restart test

1. Run `scripts/kiosk.sh restart` (Configurator window: restart the iPad by
   holding its buttons). The screen goes dark, then shows the Apple logo.
2. Wait two minutes, then press the Home button once.
3. **Pass:** you see Hestia without tapping anything. Mount the iPad.
4. **Fail** (black screen, buttons ignored): follow "Leave Single App Mode"
   below, keep it off, and report it in
   [#11](https://github.com/tarakanof/Hestia/issues/11).

### Leave Single App Mode

Do this before installing a new build of Hestia.

1. Connect the iPad to the Mac by USB.
2. Run `scripts/kiosk.sh unlock` (Configurator window: **Actions › Advanced ›
   Stop Single App Mode**).
3. If the screen stays frozen or black, run `scripts/kiosk.sh restart`. You see
   the Apple logo, then the Home Screen.

## Guided Access instead

No erase and no Mac, but it isn't guaranteed to survive a restart: after a power
cut someone may have to start it again.

1. Open **Settings › Accessibility › Guided Access** and turn it on. You see
   **Passcode Settings** below.
2. Tap **Passcode Settings › Set Guided Access Passcode** and enter a passcode
   twice. You return to **Passcode Settings**.
3. Go back, tap **Display Auto-Lock** and choose **Never**. You see **Never**
   next to it.
4. Open Hestia and triple-click the Home button (the top button on an iPad
   without one). You see the Guided Access screen.
5. Tap **Start**. You see Hestia, and the Home button does nothing.
6. To leave: triple-click again, enter the passcode and tap **End**.

## Part 7. Protect the battery (optional)

This automation is not yet tried with a real plug.

A panel that is always on a charger ages its battery. With Home Assistant and a
smart plug between the charger and the wall, keep it between 30% and 80% using
Hestia's battery sensor.

1. Add the smart plug to Home Assistant. You see it as a switch.
2. Open **Settings › Devices & services › Mobile App › Hestia** and check the
   entity ID of **Battery Level**, usually `sensor.hestia_battery_level`.
3. Open **Settings › Automations & scenes › Create automation**, then **⋮ › Edit
   in YAML**.
4. Paste this, change `switch.hestia_plug` to your plug (four places), and save:

   ```yaml
   alias: Hestia battery 30-80
   mode: restart
   triggers:
     # Every new level. It is compared as it is, so a panel already above 80
     # is switched off too.
     - trigger: state
       entity_id: sensor.hestia_battery_level
       id: level
     - trigger: time_pattern
       minutes: "/30"
       id: check
   actions:
     - choose:
         - conditions: "{{ trigger.id == 'level' and states('sensor.hestia_battery_level') | int(0) >= 80 }}"
           sequence:
             - action: switch.turn_off
               target: { entity_id: switch.hestia_plug }
         - conditions: "{{ trigger.id == 'level' and states('sensor.hestia_battery_level') | int(100) <= 30 }}"
           sequence:
             - action: switch.turn_on
               target: { entity_id: switch.hestia_plug }
         # No news for 3 hours (Hestia closed or iPad off the network): switch
         # over, so the iPad is never left draining, or charging, for good.
         - conditions: >
             {{ trigger.id == 'check'
                and now() - states.sensor.hestia_battery_level.last_updated > timedelta(hours=3)
                and now() - states.switch.hestia_plug.last_changed > timedelta(hours=3) }}
           sequence:
             - action: switch.toggle
               target: { entity_id: switch.hestia_plug }
   ```

   You see **Hestia battery 30-80** in the **Automations** list.
5. Unplug the USB cable (it charges the iPad too). After a day, open the
   history of `sensor.hestia_battery_level`. You see it move between about 30%
   and 80%.
