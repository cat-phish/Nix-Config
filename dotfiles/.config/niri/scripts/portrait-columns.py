"""Keep tiled columns full-width on the configured portrait outputs."""

import json
import subprocess
import sys


def keep_full_width(horizontal_inset, portrait_outputs):
    windows = {}
    workspaces = {}
    available_widths = {}
    checked_widths = {}

    with subprocess.Popen(
        ["niri", "msg", "--json", "event-stream"], stdout=subprocess.PIPE, text=True
    ) as stream:
        for line in stream.stdout:
            event = json.loads(line)
            if "WorkspacesChanged" in event:
                workspaces = {
                    workspace["id"]: workspace["output"]
                    for workspace in event["WorkspacesChanged"]["workspaces"]
                }
            elif "WindowsChanged" in event:
                windows = {
                    window["id"]: window for window in event["WindowsChanged"]["windows"]
                }
            elif "WindowOpenedOrChanged" in event:
                window = event["WindowOpenedOrChanged"]["window"]
                windows[window["id"]] = window
            elif "WindowClosed" in event:
                windows.pop(event["WindowClosed"]["id"], None)
            elif "WindowLayoutsChanged" in event:
                for window_id, layout in event["WindowLayoutsChanged"]["changes"]:
                    if window_id in windows:
                        windows[window_id]["layout"] = layout
            elif "ConfigLoaded" not in event:
                continue

            if "WorkspacesChanged" in event or "ConfigLoaded" in event:
                outputs = json.loads(
                    subprocess.check_output(["niri", "msg", "--json", "outputs"])
                )
                available_widths = {
                    name: output["logical"]["width"] - horizontal_inset
                    for name, output in outputs.items()
                    if name in portrait_outputs and output["logical"] is not None
                }

            next_widths = {}
            for window_id, window in windows.items():
                output = workspaces.get(window["workspace_id"])
                layout = window["layout"]
                position = layout["pos_in_scrolling_layout"]
                size = layout["tile_size"]
                # One window ID per column suffices. Target it without changing focus.
                if output not in available_widths or not position or position[1] != 1 or not size:
                    continue
                width = size[0]
                target = available_widths[output]
                signature = (output, target, width)
                next_widths[window_id] = signature
                # Ignore repeats caused by scrolling or by an app with a fixed size.
                if width < target - 1 and checked_widths.get(window_id) != signature:
                    subprocess.run(
                        ["niri", "msg", "action", "set-window-width", "--id", str(window_id), "100%"],
                        check=False,
                    )
            checked_widths = next_widths


if __name__ == "__main__":
    keep_full_width(int(sys.argv[1]), set(sys.argv[2:]))
