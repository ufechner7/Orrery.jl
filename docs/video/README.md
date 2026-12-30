# Recording the video

A video of about 45 seconds for the top of the main README: add a block, press Run, and fly in FlightGear.

## Prepare

You need [FlightGear](https://www.flightgear.org) 2024.1 or later, installed and started once by itself, so that it has its data.

1. Close other programs, and turn on **Do not disturb** in Windows.
2. In the folder of the package, start the script:

   ```powershell
   julia --project=. docs/video/record.jl
   ```

   FlightGear opens, and then the editor in front of it, with a copy of the flying example. Press **Run** and fly.
3. **Do the whole flight once without recording.** The first time, FlightGear downloads the scenery around San Francisco, and Julia
   takes some seconds longer to begin the run. Wait until the ground and the city look complete.
4. Close the editor's window, and start again for the recording, this time without the FlightGear block, so that you can add it in the video:

   ```powershell
   julia --project=. docs/video/record.jl --build
   ```

   **FlightGear does not move until you have added this block and connected its four inputs.** For a video of the flight alone, leave out
   `--build`, and skip the second and third rows below.

## Record

In Windows 11, **Windows key + Shift + R** records a part of the screen: choose all of it. [OBS Studio](https://obsproject.com) also works.

| Time | What you do | Caption |
|---|---|---|
| 0–4 s | Show the whole model. Press Space to fit it | A 6-DOF aircraft, built from blocks in Julia |
| 4–8 s | Type `flight` in **Search blocks**, and drag **FlightGear** below `in_degrees` | Add a FlightGear block |
| 8–18 s | Draw four wires: `north`, `east` and `altitude` from the aircraft, and `attitude` from the black bar `angles` | Connect it |
| 18–22 s | Press **Run**. FlightGear appears on the right. Press Space to fit the model again | Trim, and run in real time |
| 22–40 s | Fly: hold Right for about a second, wait, hold Left for longer, then Down for a moment to climb | Fly it with the keyboard |
| 40–45 s | Let go of the keys, with the live plot and the aircraft both in view | Embody: open source, in Julia |

Tips:

- The keys work only while the editor's window is the active one. If you clicked FlightGear, click the diagram again.
- Use short presses. A long one makes a steep bank, and the nose then drops.
- Move the plot to the bottom of the editor, so that it does not hide the model.
- The narrow bars beside **Library browser** and **Properties** hide these panels, to give the model more room.
- F10 hides FlightGear's menu. V changes the view. Click the diagram afterwards.
- Speed up the wiring part to twice its speed when you edit, but leave the flight at its real speed.

## Put it in the README

1. Make the file small. GitHub accepts videos up to 10 MB on a free account. With [FFmpeg](https://ffmpeg.org):

   ```powershell
   ffmpeg -i flight.mp4 -vf scale=1280:-2 -c:v libx264 -crf 28 -pix_fmt yuv420p -an flight_small.mp4
   ```

2. On GitHub, open the main `README.md`, press the pencil to edit it, and drag the video to the line above the picture of the editor.
   GitHub uploads it and writes an address there. Leave that address on a line of its own: it becomes a player.
3. Commit. Then run `git pull` on your computer.

The documentation website shows the address as a link, not as a player.
