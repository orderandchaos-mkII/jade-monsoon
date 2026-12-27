"""Edit the 30 fps PromoRecorder takes into the launch trailer's 60 fps timeline.

The existing project trailer supplies the audio, faction intro and HQ montage.
Use the original v0.10.0 MP4 as the master to avoid repeated video compression.
"""

import argparse
import json
from pathlib import Path
import subprocess


ROOT = Path(__file__).resolve().parents[1]
VOLT, CYAN, AMBER, RED = "c8ff2e", "00e5ff", "ffb237", "ff4466"
FONT = "assets/fonts/DINishCondensed-Black.otf"
MONO = "assets/fonts/GeistMono-Bold.ttf"


def title(text, size, x, y, color="f3efe8", font=FONT):
    return (f"drawtext=fontfile={font}:text='{text}':fontsize={size}:fontcolor=0x{color}:"
            f"x={x}:y={y}:alpha='min(1,t*9)'")


def caption(tag, line, color=VOLT, x=74, y=842, width=680, size=64):
    return ",".join([
        f"drawbox=x={x}:y={y}:w={width}:h=144:color=0x07090b@0.94:t=fill",
        f"drawbox=x={x}:y={y}:w=7:h=144:color=0x{color}:t=fill",
        title(tag, 22, x + 30, y + 22, color, MONO),
        title(line, size, x + 28, f"{y+90}-text_h/2"),
    ])


def closing():
    count = len(json.loads((ROOT / "data/cards.json").read_text())["cards"])
    mid = "(w-text_w)/2"
    return ",".join([
        "drawbox=x=0:y=230:w=iw:h=620:color=0x05080b@0.84:t=fill",
        f"drawbox=x=0:y=230:w=iw:h=4:color=0x{VOLT}:t=fill",
        f"drawbox=x=0:y=846:w=iw:h=4:color=0x{VOLT}:t=fill",
        title("VESPERA-IV   //   FIVE FACTIONS", 30, mid, 305, VOLT, MONO),
        title("JADE MONSOON", 202, mid, 398),
        title(f"{count} CARDS    /    ONE ORDER AT A TIME", 56, mid, 612, VOLT),
        title("PLAY SOLO IN YOUR BROWSER    •    P2P ON DESKTOP", 27, mid, 738, CYAN, MONO),
        "fade=t=out:st=5.1:d=0.55",
    ])


def render(frames, master, output, ffmpeg):
    if output.exists():
        raise FileExistsError(f"Choose a new output path: {output}")
    command = [ffmpeg, "-hide_banner", "-loglevel", "error", "-nostdin", "-n",
               "-i", master, "-ss", "48.8", "-i", master]
    filters, parts = [], []

    def cut(source, length, overlay="", crop=""):
        # Durations are in 30 fps frames. Normalise colour range and timebase
        # before concatenating the JPEG captures and original movie segments.
        name = f"cut{len(parts)}"
        steps = [f"trim=end_frame={length * (2 if source < 2 else 1)}", "setpts=PTS-STARTPTS",
                 crop, "scale=1920:1080:flags=lanczos:out_range=tv", "format=yuv420p",
                 "setsar=1", "fps=60", overlay]
        filters.append(f"[{source}:v]" + ",".join(filter(None, steps)) + f"[{name}]")
        parts.append(f"[{name}]")

    source = 2

    def take(clip, start, length, *args):
        nonlocal source
        folder = frames / f"clip_{clip}"
        for number in range(start, start + length):
            if not (folder / f"f_{number:04d}.jpg").is_file():
                raise ValueError(f"Missing frame {number} of {clip}")
        command.extend(["-framerate", "30", "-start_number", str(start), "-i", folder / "f_%04d.jpg"])
        cut(source, length, *args)
        source += 1

    cut(0, 506)
    take("deck_builder", 0, 56, caption("WARDECK ARCHITECT", "BUILD YOUR COALITION"))
    take("pack_open", 0, 144, caption("SUPPLY REQUISITION", "OPEN A SUPPLY DROP", AMBER))
    take("foil_trio", 0, 96, title("SUNPILLAR   //   HOLOGRAPHIC FOILS", 29, "(w-text_w)/2", 48, CYAN, MONO))
    take("match_bid", 0, 78, caption("INITIATIVE", "BID TO GO FIRST", AMBER, 36, 420, 394, 48))
    take("match_board", 0, 54, caption("01  //  OPERATIONS", "ALTERNATE ORDERS", VOLT, 46, 523, 458, 50))
    pass_controls = "crop=1088:612:832:0"
    take("match_board", 54, 71, caption("AUTO PASS  //  THIS PHASE", "CHOOSE WHEN TO PASS", AMBER),
         pass_controls)
    take("match_board", 125, 108, caption("02  //  ATTACKS", "FLANK THE GROVE", RED, 46, 523, 458, 50))
    take("match_board", 233, 49, caption("BATTLE ORDER", "TWO PASSES END THE PHASE", VOLT, width=748),
         pass_controls)
    take("match_stack", 0, 76, caption("03  //  COMBAT", "PLAY FROM YOUR HAND", VOLT, 1240, 847, 626, 58))
    take("match_stack", 76, 106, caption("COUNTER ON THE STACK", "LAST CARD GOES FIRST", RED, 1240, 847, 626, 58))
    take("match_stack", 182, 120, caption("AFTER THE ROLL", "TURN THE TIDE", CYAN, 1240, 847, 626, 58))
    cut(1, 110)
    take("outro", 0, 170, closing())
    filters.append("".join(parts) + f"concat=n={len(parts)}:v=1:a=0[video]")
    command.extend(["-filter_complex_threads", "4", "-filter_complex", ";".join(filters),
                    "-map", "[video]", "-map", "0:a:0", "-c:a", "copy", "-c:v", "libx264",
                    "-threads", "6", "-crf", "18", "-maxrate", "6300k", "-bufsize", "10000k",
                    "-pix_fmt", "yuv420p", "-movflags", "+faststart", output])
    subprocess.run(command, cwd=ROOT, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("frames", type=Path)
    parser.add_argument("master", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--ffmpeg", default="ffmpeg")
    args = parser.parse_args()
    render(args.frames.resolve(), args.master.resolve(), args.output.resolve(), args.ffmpeg)
