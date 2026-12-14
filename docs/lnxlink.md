# LNXLink on Fedora desktop

The Echo Show's VACA and View Assist dashboard sends button presses through Home Assistant. Fedora runs LNXLink as a Home Manager user service and uses the existing `dotool.service` to send keystrokes to the Wayland session.

## Install on a fresh desktop

The pinned Nixpkgs has no LNXLink. Install the native app and its audio and D-Bus dependencies in an isolated uv environment. Home Manager starts the resulting executable from `~/.local/bin/lnxlink`.

```sh
uv tool install --python /usr/bin/python3 \
  --with 'pulsectl==24.12.0' --with 'dbus-mediaplayer==2026.7.0' \
  --with 'dbus-notification==2026.7.0' --with 'Pillow>=10.4.0' \
  'lnxlink==2026.10.0'
```

Save the following as `~/.config/lnxlink/lnxlink.yaml`. The file is writable because LNXLink saves module defaults into it. Use mode 600. Version 2026.10.0 reads the token from a file when the `token` setting is a path.

```yaml
mqtt:
  transport: homeassistant_api
  prefix: lnxlink
  clientId: fedora-desktop
  discovery:
    enabled: true
    prefix: homeassistant
  lwt:
    enabled: true
    qos: 1
  clear_on_off: true
  homeassistant:
    url: http://10.44.44.44:8123
    token: ~/.config/lnxlink/home-assistant.token
    subscribe_commands: true
update_interval: 1
update_on_change: false
modules:
  - audio_select
  - bash
  - media
  - systemd
custom_modules:
  - /home/jordan/.config/lnxlink/notify.py
  - /home/jordan/.config/lnxlink/desktop_controls.py
exclude:
  - keyboard_hotkeys
  - statistics
settings:
  bash:
    allow_any_command: false
    expose:
      - name: Test Key F24
        type: button
        command: "printf '%s\\n' 'key F24' | dotoolc"
        command_timeout: 3
  systemd: []
```

The local notification module uses upstream desktop notifications and omits the GitHub image URL from MQTT discovery. Use local URLs or files for any media or notification assets. Leave the SystemD service list empty until you have a specific unit to expose.

## Connect Home Assistant

1. In Home Assistant, check **Settings → Devices & services → MQTT**. The API transport uses Home Assistant's MQTT integration and its broker over the server's HTTP and WebSocket APIs.
2. From a local Home Assistant administrator's **Profile → Security**, create a long-lived access token called `fedora-desktop LNXLink`. Administrator access is required for the WebSocket MQTT subscription that receives button presses. Save the token as the only line of `~/.config/lnxlink/home-assistant.token` with mode 600. The token stays outside Git and the Nix store. The configured HTTP URL sends the token unencrypted on the local network.
3. Apply the Fedora desktop Home Manager configuration and run `systemctl --user start lnxlink.service` for the current session. At login, systemd starts LNXLink after the graphical session target and `dotool.service` when the config and token exist. The explicit ordering after the session target prevents systemd from dropping LNXLink's startup job to break an ordering cycle through `dotool.service`.
4. Check `journalctl --user -u lnxlink.service -b` for a successful MQTT command subscription. In Home Assistant, open the `fedora-desktop` MQTT device and press **Bash Test Key F24**. Add that button to the `echo-show-5` dashboard. F24 has no binding in the tracked niri configuration.

The media module uses MPRIS. Home Assistant needs the [MQTT media player integration](https://bkbilly.gitbook.io/lnxlink/media-player) for its media-player entity. The bash button, audio selectors and notification entity use their respective Home Assistant platforms.

## Echo Show desktop controls

Home Manager installs the desktop controls add-on. On an existing desktop, add
its path to the existing `custom_modules` list in `lnxlink.yaml`, set
`update_interval: 1`, and restart `lnxlink.service` with
`systemctl --user restart lnxlink.service`. The one-second poll gives the audio
slider and keyboard mute changes faster feedback. Run
`journalctl --user -u lnxlink -f` to see when the desktop receives a volume command.

| Control | Default Home Assistant entity ID |
| --- | --- |
| Left monitor brightness | `number.fedora_desktop_left_monitor_brightness` |
| Center monitor brightness | `number.fedora_desktop_center_monitor_brightness` |
| Right monitor brightness | `number.fedora_desktop_right_monitor_brightness` |
| Night mode | `switch.fedora_desktop_night_mode` |
| Speaker mute | `switch.fedora_desktop_speaker_mute` |
| Head tracking | `switch.fedora_desktop_head_tracking` |
| Numen Assist pause | `switch.fedora_desktop_numen_assist_pause` |
| Voice activity | `binary_sensor.fedora_desktop_voice_activity` |
| Voice input mode | `sensor.fedora_desktop_voice_input_mode` |

Brightness reads VCP 10 over DDC/CI every 30 seconds and checks the hardware
again after a slider change. The add-on uses the EDID from the same connectors
as `desktop-config.kdl`: left is DP-2, center is DP-1 and right is HDMI-A-1. This
keeps the controls tied to the physical outputs when display numbers change.
On a fresh install, enable DDC/CI in each monitor's menu and run
`ddcutil detect --terse` from the desktop session. If there are no I²C devices,
load `i2c-dev` with `sudo modprobe i2c-dev` and add `i2c-dev` on its own line
in `/etc/modules-load.d/i2c-dev.conf` to load it at boot. Fedora's ddcutil package
grants the active desktop user access to the GPU's I²C devices through udev.
[ddcutil brightness commands](https://www.ddcutil.com/command_getvcp/)

Night mode uses the same DMS setting as the desktop shell, including its
configured night mode schedule. Speaker mute uses WirePlumber's mute state
for the current default output and preserves its volume.
[DMS night mode IPC](https://duxlabs.dev/docs/dankmaterialshell/keybinds-ipc/#night)

The Echo Show dashboard's **Desktop controls** page has three brightness
sliders, the Night mode toggle, and a Speaker mute toggle below Volume. The
volume slider's original mute strip only supports scripts, so the Speaker mute
tile displays and controls the WirePlumber switch directly. The dashboard no
longer references `script.desktop_audio_mute_toggle` or
`input_number.fedora_volume_before_mute`. Their definitions are still in the
Home Assistant package.

The Echo Show's **Head tracking** tile sits beside **Night mode** and uses
`switch.fedora_desktop_head_tracking`. It sends fixed on and off commands to
the same Fedora controller as the tray, keyboard, and Numen. The switch also
reflects changes made on Fedora and turns off if the tracker releases the
camera after detecting darkness or a capture error. Calibrate on Fedora first.
[Head tracking setup](echo-show-camera-plan.md#hands-free-focus-on-fedora)

## Pause Numen during voice Assist

The [Home Assistant automation](home-assistant/numen-assist-pause.yaml) watches the
Echo Show 5 and both Echo Dots. It turns the Fedora switch on while any of them is
listening, processing, or responding. That stops Numen from acting on both the
spoken request and the speaker's answer. The switch turns off once the last
session ends. Numen also releases the pause after 90 seconds without a fresh
signal in case Home Assistant or LNXLink loses the end of the session.

To recreate the automation in Home Assistant, apply the Fedora configuration
and wait for LNXLink to discover `switch.fedora_desktop_numen_assist_pause`.
Create a new automation, choose **Edit in YAML**, and paste the linked file.
If a satellite is replaced, update its entity ID in both the trigger and the
action. With Numen awake, say **Hey Jarvis** to the Show or **Alexa** to either Dot.
The switch should turn on as the speaker starts listening and turn off after the
reply. Numen's tray should go from green to purple and back.

## Pause Echo music during Fedora voice input

The Voice Activity sensor turns on while Voxtype prepares to record or records,
or while Numen is awake. It turns off when recording has ended and Numen is asleep
or stopped. Voxtype checks the Echo before opening the microphone and gives the
automation about one second to pause active playback. If nothing is playing,
Voxtype starts without an added sleep.

Home Manager restarts LNXLink when its desktop controls add-on changes so the
service picks up the new behavior on switch.

In Home Assistant, create a Text helper named `Desktop Voice Paused Player` with
entity ID `input_text.desktop_voice_paused_player` and a maximum length of
255. Create an automation using [this YAML](home-assistant/echo-voice-pause.yaml).
It pauses the playing Music Assistant group that includes the Living Room Echo,
including All Echos and Living Room/Kitchen Echos. It can also pause the Show's
individual Music Assistant or VACA player. It remembers the player and media it
paused. Some Music Assistant players report idle after a pause, so the automation
also resumes an idle player when it still has that same media loaded.

The Voice Input Mode sensor tells the automation whether Numen is awake or
Voxtype is recording. If Numen keeps playback paused for 30 seconds, playback
stays paused when Numen sleeps or stops. Use Play to resume manually. A desktop
disconnect also cancels Numen's pending resume. Dictation on its own resumes
playback when recording ends, regardless of its length.
