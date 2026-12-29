#!/usr/bin/env python3
import argparse, os, subprocess, sys

def main():
    p = argparse.ArgumentParser()
    p.add_argument("output", nargs="?", default="Resources/mock_shell.mp4")
    p.add_argument("--source", default="MockShell/source_balinghanfu.mp4")
    p.add_argument("--gradient", default="MockShell/status_gradient.png")
    p.add_argument("--width", type=int, default=900)
    p.add_argument("--crf", type=int, default=27)
    p.add_argument("--audio-kbps", type=int, default=48)
    p.add_argument("--no-audio", action="store_true")
    p.add_argument("--preset", default="slow")
    a = p.parse_args()

    W = a.width
    H = round(2556 * W / 1180) // 2 * 2
    pre = f"[0:v][1:v]overlay=0:0:eof_action=pass,scale={W}:{H},setsar=1,format=yuv420p,split=3"
    segs = (
        "[s1]trim=0:4.5,setpts=PTS-STARTPTS,fps=24[v1];"
        "[s2]trim=4.5:7.5,setpts=PTS-STARTPTS,fps=10,fps=24[v2];"
        "[s3]trim=7.5:7.6,setpts=PTS-STARTPTS,fps=24,"
        "tpad=stop_mode=clone:stop_duration=2.5,trim=0:2.5,setpts=PTS-STARTPTS[v3];"
        "[v1][v2][v3]concat=n=3:v=1:a=0[vout]"
    )
    fc = f"{pre}[s1][s2][s3];{segs}"
    cmd = ["ffmpeg", "-y", "-loglevel", "error",
           "-i", a.source, "-loop", "1", "-framerate", "24", "-i", a.gradient,
           "-filter_complex", fc, "-map", "[vout]"]
    if a.no_audio:
        cmd += ["-an"]
    else:
        fc_a = ("[0:a]atrim=0:7.5,asetpts=PTS-STARTPTS,pan=mono|c0=0.5*c0+0.5*c1,"
                "aresample=48000,afade=t=out:st=5.5:d=2,apad,atrim=0:10[aout]")
        cmd[cmd.index(fc)] = fc + ";" + fc_a
        cmd += ["-map", "[aout]", "-c:a", "aac", "-b:a", f"{a.audio_kbps}k"]
    cmd += ["-c:v", "libx264", "-preset", a.preset, "-crf", str(a.crf),
            "-movflags", "+faststart", a.output]
    r = subprocess.run(cmd)
    if r.returncode:
        sys.exit(r.returncode)
    print(f"{a.output}: {os.path.getsize(a.output)/1e6:.2f} MB, {W}x{H}, crf={a.crf}, "
          f"audio={'none' if a.no_audio else str(a.audio_kbps)+'kbps mono'}")

if __name__ == "__main__":
    main()
