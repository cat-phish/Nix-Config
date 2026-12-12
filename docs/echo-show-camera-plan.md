# Echo Show camera experiments

**Status** — Hands-free focus and the physical cover passed the desk test. Zoom and Discord both kept their active preview when the tracker reported Camera busy. When tracking released the camera first, Discord recovered almost immediately and Zoom needed its preview reopened. Steps 2 and 3 are deferred.

**Next step** — Check that a side glance during Voxtype transcription and typing leaves focus on the dictation target. Then look toward another monitor after typing finishes. Verify the direct look-up fix and ordinary quick glances during the same desk session.

After each session, check off finished items and update **Status**, **Next step**, and the test notes. Keep this file with the desktop configuration so a new chat can pick up from disk.

## Starting point

- Echo Show 5 runs LineageOS with VACA 0.14.1 and View Assist. Its existing dashboard is `echo-show-5`.
- Home Assistant already exposes `camera.vaca_amzn_echo_show_5_5391_camera` and `switch.vaca_amzn_echo_show_5_5391_video_stream_enabled`. The stream switch was off when checked.
- VACA exposes `select.vaca_amzn_echo_show_5_5391_motion_detection`, `binary_sensor.vaca_amzn_echo_show_5_5391_motion`, and `switch.vaca_amzn_echo_show_5_5391_screen_on_with_motion`. The detection mode and wake switch were off when checked.
- Home Assistant, Mosquitto, and Fedora's LNXLink already communicate locally. The F24 test button worked through Home Assistant and dotoold. Fedora also has an eMeet C960 USB webcam for comparison.
- Fedora runs niri. Read the current outputs with `niri msg outputs` if anything has been unplugged or rearranged. The expected commands are below.

| Direction | Desktop command |
| --- | --- |
| Left | `niri msg action focus-monitor DP-2` |
| Center | `niri msg action focus-monitor DP-1` |
| Right | `niri msg action focus-monitor HDMI-A-1` |

## 1. Check the camera and local stream

- [x] Open the shutter and check the camera preview on the Echo Show. In VACA, swipe up with two fingers to open **Quick Actions**, then open **Menu**. If the preview fails, check VACA's Android camera permission.
- [x] From a browser on Fedora, sign in to the [existing Home Assistant server](http://10.44.44.44:8123/). Press `e` to open entity search. Find `switch.vaca_amzn_echo_show_5_5391_video_stream_enabled` and turn it on temporarily. Close the switch dialog, press `e` again, and open `camera.vaca_amzn_echo_show_5_5391_camera` to confirm live video.
- [x] In VLC on Fedora, open **Media → Open Network Stream** and enter `rtsp://10.44.44.68:8554/camera`, the direct VACA source. Estimate the delay between a hand wave and its appearance on Fedora.
- [ ] If comparing the Echo Show again for head tracking, check framing, lighting, and visible stutter in the direct feed from the normal sitting position.
- [ ] If preview fails, identify the exact Echo Show generation and LineageOS build before considering firmware work. If only the stream fails, check whether Fedora can reach the streaming endpoint on the LAN. Continue any applicable dashboard experiments and use the USB camera for the desktop prototype if useful.

**Pass** — Fedora can read a stable local feed, and your face is visible in all three positions. Record approximate delay and any blind spots.

## 2. Wake the Echo Show when you sit down

- [ ] With the stream off, try VACA's **Face** detection mode and turn on **Screen on with motion**. Check whether the screen wakes on a normal approach. If Face is unreliable from your seat or in low light, compare **Motion** and adjust sensitivity.
- [ ] Test several approaches and departures, including walking past the screen. Set a screen timeout that works at the desk.

**Pass** — The screen wakes reliably when you approach, and passersby or lighting changes cause few enough false wakes for daily use.

## 3. Change the dashboard based on presence

- [ ] In Home Assistant, use the VACA detection sensor to show the **Desktop audio** or macropad view when you approach. Use an existing View Assist navigation action or the dashboard's own visibility rules, depending on how the views are set up.
- [ ] After a period of continuous absence, return to the normal clock or default view. Start with about one minute and tune it at the desk.
- [ ] Check that detection does not keep reopening the controls while you are navigating manually and that time spent looking down does not send the screen back to the clock.

**Pass** — One arrival opens the controls, and continuous absence returns the display to the default view.

## 4. Prototype head direction on Fedora

- [x] Run MediaPipe Face Landmarker on eMeet frames. The terminal preview reports **left**, **center**, **right**, and **no reliable face**. It does not change niri focus or save frames.
- [x] Calibrate and verify left, center, and right with the eMeet C960 from the normal sitting position.
- [x] Require a short stable dwell and leave a gap between neighboring directions to avoid jitter. Check typing, looking down, ordinary glances, and moving out of frame.
- [ ] If the Echo Show is worth revisiting, compare its delay and missed detections with the eMeet using the same detector.

Run the preview from a Fedora terminal:

```sh
uv run --python /usr/bin/python3 --script ~/.nix/dotfiles/.scripts/head-tracking-preview.py
```

If the model is missing, download the pinned Google model once:

```sh
model_dir="${XDG_CACHE_HOME:-$HOME/.cache}/head-tracking-preview"
mkdir -p "$model_dir"
curl --fail --location --remove-on-error \
  https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task \
  --output "$model_dir/face_landmarker.task"
```

While the terminal has keyboard focus, turn your head toward the left monitor and press `1`. Face center and press `2`, then face right and press `3`. Hold each direction briefly and verify the reading. The preview uses a 200 ms dwell and stops reporting a direction immediately when it loses your face. Press `r` to recalibrate or `q` to quit.

**Pass** — Intentional turns classify reliably from the chosen camera without bouncing between monitors. Choose the camera based on the test. Keep the prototype local and process frames without saving video by default.

## 5. Connect the detector to niri

- [x] Test the three named niri actions by hand. Confirm they focus the expected outputs.
- [x] Add an optional hold-to-arm key. While F8 is held, a pose stable for 200 ms can focus a different monitor once. Release F8 before requesting another switch. If no reliable face is visible, focus stays where it is.
- [x] Try the F8 focus controls from the normal sitting position.
- [x] Observe monitor focus and F8 during a one-minute desk test. Confirm no monitor changes away from F8 during that test.

To rerun the original F8 trial:

```sh
uv run --python /usr/bin/python3 --script ~/.nix/dotfiles/.scripts/head-tracking-preview.py --focus
```

Save the three poses again after restarting. Hold F8 while facing a target monitor, then release it to rearm. F8 still reaches the focused app. The trial reads F8 state directly from the keyboard using the same `input` group access as Voxtype. Return focus to the trial terminal and press `q`, or close its window, to stop it.

### Hands-free focus on Fedora

**Desk behavior.** With tracking on, turn toward a monitor and start typing after it takes focus. The eMeet pose detector uses a 275 ms dwell and a gap between directions. Looking down or briefly losing sight of the face clears the pending turn and keeps the last accepted direction, so looking straight up at a side monitor can switch focus. On startup, after a stall, or after three seconds without a visible face, the first stable pose sets the baseline. The three calibration poses survive restarts. Changing the camera position or monitor layout calls for recalibration.

**Desktop controls.** As with Numen, a DMS tray icon starts at login and controls an on-demand systemd user service. The tracker starts off each login. Tray click toggles it, and the menu shows status and offers recalibration. Use a single control command for the tray, niri, and voice so all three show the same state. Use `Mod+Shift+Delete` for the toggle, alongside Numen's `Mod+Delete`. Add **head tracking on** and **head tracking off** as explicit Numen phrases when Numen is awake. Keep capture and inference local and save no video. Stop and release the camera on disable, session lock, or logout. Verify the real lock path on Fedora.

Run `head-tracking setup` once after installing on a fresh Fedora desktop to prepare the Python environment. Home Manager supplies the model. Choose **Recalibrate** from the tray or run `head-tracking calibrate`. Press `1`, `2`, and `3` while facing the corresponding monitors, then `q` after the preview confirms the calibration was saved. Enable tracking from the tray, the shortcut, Numen, or the Echo Show. The ON/OFF switch for the Echo Show is `switch.fedora_desktop_head_tracking`. [LNXLink controls](lnxlink.md#echo-show-desktop-controls)

**Dictation.** The tray shows **Focus paused for dictation** while Voxtype records and types. The tracker keeps its enabled state, and a fresh head turn after typing can switch focus. [Dictation setup](dictation.md)

**Cover and camera loss.** The C960 cover physically blocks the lens. Treat sustained near-black frames as a possible cover or dark room. Pause focus immediately when the face disappears. If the dark condition persists, release the camera, show **Paused · camera dark or covered**, and notify once. Reopen the cover and explicitly enable tracking to resume. Unplugging or a read failure also releases the device and shows the reason. Ordinary face loss while the camera still sees the room leaves the tracker waiting for a face. Test the cover in normal and dim lighting. [EMEET C960 cover](https://emeet.com/pages/c960-faq)

**Zoom and Discord.** The tracker captures video directly through V4L2. Plan for one owner of the C960 video feed on that path. If a call already owns the camera, show **Camera busy** when Linux reports that condition and leave the call alone. If the tracker owns it first, stop tracking with any toggle before turning on call video. An app's failed attempt to open the camera may be invisible to the tracker. Voice-only calls can coexist with tracking. Using separate webcams is the simplest way to run call video and tracking together. If sharing one camera matters, test whether the exact Zoom and Discord clients in use can consume a shared PipeWire camera stream before switching capture backends. [Linux V4L2 ownership](https://www.kernel.org/doc/html/latest/userspace-api/media/v4l/open.html) · [PipeWire Camera portal](https://docs.pipewire.org/devel/page_portal.html)

If a preview is already open when tracking turns off, Discord can take over the camera with **Test Video** left open. Zoom needs **Video & effects** reopened when its preview is blank.

**Desk checks**

- [x] Turn toward each monitor from the normal sitting position and verify hands-free focus before typing.
- [ ] Look down at the keyboard and then directly up at each side monitor. Verify focus switches after the usual dwell.
- [ ] Check quick glances, looking down, and typing at one monitor for unintended switches during an ordinary session.
- [ ] Dictate into a scratch window and glance at another monitor after recording stops. Verify all the text reaches the original window, then verify a fresh turn switches focus.
- [ ] Toggle from the tray, keyboard, and Numen. Verify they agree on state, and verify calibration survives stopping and restarting the tracker.
- [x] Verify the Echo Show switch starts and stops capture from a saved calibration.
- [ ] Verify the Echo Show switch follows changes made from the Fedora tray, shortcut, and voice command.
- [x] Close the physical cover and verify the tracker pauses. Reopen it and verify tracking can be enabled again.
- [ ] Unplug the camera in a separate test. Verify focus stays put, the tray explains why capture ended, and tracking stays off after reconnecting. Check that an ordinary lock and unlock stay off until re-enabled.
- [x] Open Discord's live preview first and confirm that starting the tracker reports Camera busy without taking the camera from Discord.
- [x] Confirm the other order for Discord. With Test Video open, Discord took over almost immediately after tracking was turned off.
- [x] Open Zoom's live preview first and confirm that starting the tracker reports Camera busy without taking the camera from Zoom.
- [x] Start tracking first, turn it off, and retry Zoom's preview. Zoom needed its preview reopened before it showed video.

## 6. Try one gesture macro

- [ ] Pick an easy-to-distinguish gesture such as a deliberate nod or open palm. Start in preview mode to see how often it fires during ordinary desk activity.
- [ ] Bind it to an action that is easy to undo, such as play/pause. Require a release or return to neutral before the same gesture can fire again.

**Pass** — Each deliberate gesture triggers the action once. Normal movements leave playback alone.

## 7. Try head tracking in a game or simulator

- [ ] Pick a game or simulator you already use and check which OpenTrack output protocol it accepts.
- [ ] Test OpenTrack's webcam tracker with the eMeet first. If the Echo Show is worth comparing, expose its stream as a Linux virtual webcam if OpenTrack needs a webcam device.
- [ ] Calibrate and test turning and re-centering with monitor-focus tracking disarmed.

**Pass** — The application responds to deliberate head movement and can re-center reliably. Record which camera and protocol worked.

## Test notes

| Date | Step | Camera or device | What worked | What to try next |
| --- | --- | --- | --- | --- |
| 2026-12-11 | 1 | Fedora desktop | Confirmed VLC and ffplay are installed. | Check the Echo Show preview, then measure visibility, delay, and stability on the local feed. |
| 2026-12-11 | 1 | Echo Show 5 | The on-device VACA preview showed live video, with face in frame when turning toward both side monitors. | Open the camera in Home Assistant, then test direct Fedora RTSP playback, delay, and stability. |
| 2026-12-11 | 1 | Home Assistant | Live playback worked with low perceived delay. | Confirm the local VACA RTSP source and compare latency and stability in VLC. |
| 2026-12-11 | 1 | Fedora desktop | FFmpeg decoded three minutes of 960×720 H.264 over RTSP/TCP with no disconnects. It reported repeated output timestamps. No video was saved. | Check visible delay, framing, and stutter in VLC. |
| 2026-12-11 | 1 | Echo Show 5 and Fedora desktop | VLC playback lagged by about two seconds. Fedora detected the eMeet C960. | Test on-device wake in step 2. Start the head-tracking prototype with the eMeet. |
| 2026-12-11 | 4 | eMeet C960 | The local webcam and MediaPipe inference processed 640×480 frames. The left, center, and right poses were saved in the running preview. | Verify the live direction labels, quick glances, and loss of face from the desk. |
| 2026-12-12 | 4 | eMeet C960 | Held turns correctly reported left, center, right, and center. Quick glances, looking down, and leaning out of frame seemed to behave as expected. | Try hold-to-arm niri focus with the eMeet. |
| 2026-12-12 | 5 | Fedora desktop | Each niri focus action landed on its expected output. Tests covered release before the dwell ended, face loss, and one switch per hold. | Verify physical F8 and all three directions from the desk. |
| 2026-12-12 | 5 | eMeet C960 and niri | The F8 focus trial worked from the desk. | Try F8 during ordinary desktop use. |
| 2026-12-12 | 5 | eMeet C960 and niri | The 60-second check observed 18 F8 holds and 16 monitor changes. All 16 changes were within 300 ms of F8 being held. | Check for interruptions over a longer desk session. |
| 2026-12-12 | 5 | Fedora and Echo Show | Home Manager activated the hands-free tracker. The tray was visible with the tracker off, and Home Assistant showed the new switch beside Night mode on `echo-show-5`. | Save the desk calibration and check live focus, camera cover, and camera sharing. |
| 2026-12-12 | 5 | Fedora and Home Assistant | The Echo Show switch sent ON and OFF through LNXLink. Fedora reported calibration required on ON and stopped cleanly on OFF. Fedora reported the eMeet busy while the calibration window owned it. | Test both positions of the physical cover and use the switch with the saved poses. |
| 2026-12-12 | 5 | eMeet C960 and Home Assistant | With calibration saved, Echo Show OFF released the camera. ON reported Camera busy while FFmpeg captured 354 frames and discarded them. The tracker reopened the eMeet afterward and Home Assistant reported on. | The observer saw face detection but no monitor transitions or cover stop. Verify those at the desk and repeat the camera handoff with the actual apps. |
| 2026-12-12 | 5 | eMeet C960 and niri | The desk test confirmed hands-free focus and the cover pause. The tracker journal recorded Camera dark or covered, then a later start. | Test camera handoff in the Zoom and Discord previews. |
| 2026-12-12 | 5 | eMeet C960 and niri | Looking down was clearing the last monitor direction. Tests now cover direct side turns after an out-of-range face angle or a brief missed detection. | Retest looking up from the keyboard on both sides. |
| 2026-12-12 | 5 | Discord desktop and eMeet C960 | Discord had the C960 selected and briefly opened the device while tracking held it. The preview closed before live video or a handoff could be verified. | Open Discord Test Video with tracking off and leave the preview open for the ownership check. Repeat with Zoom's local video preview. |
| 2026-12-12 | 5 | Discord desktop and eMeet C960 | With Discord's preview open, the tracker reported Camera busy and the same Discord process kept the eMeet. | Close Discord's preview and repeat with Zoom. |
| 2026-12-12 | 5 | Zoom desktop and eMeet C960 | With Zoom's preview open, the tracker reported Camera busy and the same Zoom process kept the eMeet. After the preview closed, the tracker reopened the eMeet and reported tracking. | Check whether Zoom's preview needs to be reopened when tracking owned the webcam first. |
| 2026-12-12 | 5 | Zoom desktop and eMeet C960 | With tracking already using the camera, Zoom's video preview did not recover when tracking turned off. Reopening the preview let Zoom open the eMeet. | Turn tracking off before opening Zoom video. If a preview is already open, reopen it after releasing the camera. |
| 2026-12-12 | 5 | Discord desktop and eMeet C960 | Discord took over almost immediately after tracking turned off, with no need to reopen Test Video. Fedora confirmed Discord owned the eMeet afterward. | Close the preview or turn off call video before enabling tracking again. |
| 2026-12-12 | 5 | Voxtype and niri | A live Voxtype recording put the tracker into dictation pause. Canceling restored normal tracking. The running Voxtype service uses synchronous dotool output. | Dictate a sentence in a scratch window and glance toward another monitor while the text is being typed. |

## Resume in a fresh chat

> Open `docs/echo-show-camera-plan.md` in `~/.nix` and pick up at **Next step**. Read the test notes before making changes. Work on that step, verify its pass condition where possible, and update the checklist and resume marker. Keep video and processing local. Tell me if you need me to operate the Echo Show or check something from my seat.

## References

- [VACA configuration and camera settings](https://github.com/msp1974/ViewAssist_Companion_App/wiki/Configuration-Options)
- [VACA on-device menu and camera preview](https://github.com/msp1974/ViewAssist_Companion_App/wiki/On-Device-Menu)
- [Echo Show camera support on LineageOS 18.1](https://github.com/jxlarrea/lineageos-echo-show-camera)
- [MediaPipe Face Landmarker](https://developers.google.com/edge/mediapipe/solutions/vision/face_landmarker)
- [OpenTrack](https://github.com/opentrack/opentrack)
- [Existing Fedora LNXLink setup](lnxlink.md)
