# Cinematic trailer v2 edit (ffmpeg). Inputs: run.avi/run.log and reel.avi/reel.log from trailer_run.tscn, overlay PNGs, music. See tools/capture/README or PR #70.
#!/usr/bin/env python3
"""Cinematic trailer v2: real-run footage (run.avi) + combat reel (reel.avi),
push-ins, overlays, white-flash cuts, slow-mo finishing blows, music drop on the end card."""
import re, subprocess, os
T = '/home/claude/trailer2/'
FPS = 30
ENC = ['-c:v', 'libx264', '-crf', '19', '-preset', 'veryfast', '-pix_fmt', 'yuv420p', '-r', '30', '-an']

def marks(log):
    out = []
    for l in open(T + log, errors='ignore'):
        m = re.match(r'MARK (\S+) (\d+)', l)
        if m: out.append((m.group(1), int(m.group(2)) / FPS))
    return out
R = marks('run.log'); C = marks('reel.log')
def first(ms, tag, after=0.0):
    for k, t in ms:
        if k == tag and t >= after: return t
    raise KeyError(tag)
def all_of(ms, prefix, after=0.0, before=1e9):
    return [t for k, t in ms if k.startswith(prefix) and after <= t < before]

def run(args, out):
    tmp = out[:-4] + '.tmp.mp4'
    subprocess.run(['ffmpeg', '-v', 'error', '-y'] + args + ENC + [tmp], check=True)
    os.replace(tmp, out)

def still(png, dur, out, fin=0.6, fout=0.4, flash=False):
    vf = f'format=yuv420p,loop=-1:1,trim=duration={dur},setpts=PTS-STARTPTS'
    vf += f',fade=t=in:st=0:d={fin}' + (':color=white' if flash else '') + f',fade=t=out:st={dur-fout}:d={fout}'
    run(['-framerate', '30', '-i', T + png, '-vf', vf], out)

def shot(src, start, dur, out, push=0.06, overlay=None, ov_at=0.2, ov_dur=2.2, slow_from=None, slow=0.5,
         flash=False, fin=0.15, fout=0.15, letterbox=False, focus=(0.5, 0.5)):
    """push: zoom amount over the shot (Ken Burns); slow_from: seconds into the shot where slow-mo starts."""
    src_dur = dur
    if slow_from is not None:
        src_dur = slow_from + (dur - slow_from) * slow
    fx, fy = focus
    z = f'(1+{push}*t/{dur})'
    chain = []
    if slow_from is not None:
        chain.append(f"[0:v]trim=start={start}:duration={src_dur},setpts=PTS-STARTPTS[a];"
                     f"[a]split[a1][a2];[a1]trim=end={slow_from},setpts=PTS-STARTPTS[b1];"
                     f"[a2]trim=start={slow_from},setpts=(PTS-STARTPTS)/{slow}+{slow_from}/TB[b2t];[b2t]setpts=PTS-STARTPTS[b2];"
                     f"[b1][b2]concat=n=2:v=1[v0]")
    else:
        chain.append(f"[0:v]trim=start={start}:duration={dur},setpts=PTS-STARTPTS[v0]")
    N = max(1, int(dur * FPS))
    chain.append(f"[v0]scale=3840:2160:flags=bicubic,zoompan=z='1+{push}*on/{N}':x='(iw-iw/zoom)*{fx}':y='(ih-ih/zoom)*{fy}':d=1:s=1920x1080:fps=30,setsar=1[v1]")
    last = 'v1'
    inputs = ['-i', T + src]
    n_in = 1
    if overlay:
        inputs += ['-loop', '1', '-t', str(dur), '-i', T + overlay]
        chain.append(f"[{n_in}:v]format=rgba,fade=t=in:st={ov_at}:d=0.35:alpha=1,fade=t=out:st={ov_at+ov_dur-0.35}:d=0.35:alpha=1[ov]")
        chain.append(f"[{last}][ov]overlay=0:0:shortest=1[v2]"); last = 'v2'; n_in += 1
    if letterbox:
        inputs += ['-loop', '1', '-t', str(dur), '-i', T + 'letterbox.png']
        chain.append(f"[{last}][{n_in}:v]overlay=0:0:shortest=1[v3]"); last = 'v3'; n_in += 1
    fade = f"fade=t=in:st=0:d={fin}" + (":color=white" if flash else "") + f",fade=t=out:st={dur-fout}:d={fout}"
    chain.append(f"[{last}]{fade},trim=duration={dur}[out]")
    run(inputs + ['-filter_complex', ';'.join(chain), '-map', '[out]'], out)

parts = []
def P(): return T + f'q{len(parts):02d}.mp4'

# ---- intro ----
p = P(); still('c_logo.png', 3.4, p, fin=1.2); parts.append(p)
p = P(); still('c_tagline.png', 2.6, p, flash=True, fin=0.25); parts.append(p)
# ---- the run ----
t_menu = first(R, 'menu'); t_cs = first(R, 'charselect'); t_map = first(R, 'map_click_MONSTER')
p = P(); shot('run.avi', t_menu + 0.6, 2.6, p, push=0.05, letterbox=True, focus=(0.5, 0.6)); parts.append(p)
p = P(); shot('run.avi', t_cs + 0.6, 2.6, p, push=0.06, letterbox=True); parts.append(p)
p = P(); shot('run.avi', t_map - 2.4, 3.2, p, push=0.08, overlay='o_climb.png', ov_at=0.3, ov_dur=2.6); parts.append(p)
t_b = first(R, 'player_turn'); t_rew = first(R, 'reward')
p = P(); shot('run.avi', t_b, min(t_rew - t_b - 0.3, 8.0), p, push=0.10, overlay='o_grid.png', ov_at=0.2, ov_dur=2.0,
              slow_from=min(t_rew - t_b - 0.3, 8.0) - 2.2, slow=0.6, focus=(0.45, 0.4)); parts.append(p)
p = P(); shot('run.avi', t_rew - 0.1, 1.6, p, push=0.05); parts.append(p)
t_ev = first(R, 'event')
p = P(); shot('run.avi', t_ev + 0.3, 3.4, p, push=0.07, flash=True); parts.append(p)
t_shop = first(R, 'shop')
p = P(); shot('run.avi', t_shop + 0.3, 3.0, p, push=0.06, overlay='o_deck.png', ov_at=0.2, ov_dur=2.6); parts.append(p)
t_rest = first(R, 'rest')
p = P(); shot('run.avi', t_rest + 0.9, 1.4, p, push=0.04); parts.append(p)
# ---- combat reel (ruins elite) ----
r0 = first(C, 'reel_ruins'); r_end = first(C, 'reel_end_turn', r0); r_t2 = first(C, 'reel_turn', r_end); r_done = first(C, 'reel_done', r_t2)
p = P(); shot('reel.avi', r0 + 0.2, 5.0, p, push=0.08, flash=True, focus=(0.45, 0.45)); parts.append(p)
p = P(); shot('reel.avi', r_end + 0.8, 3.6, p, push=0.06, focus=(0.45, 0.45)); parts.append(p)
kd = min(r_done - r_t2 - 0.2, 6.0)
p = P(); shot('reel.avi', r_t2, kd, p, push=0.12, slow_from=kd - 2.4, slow=0.45, focus=(0.45, 0.45)); parts.append(p)
# ---- worlds ----
p = P(); still('c_worlds.png', 2.0, p, flash=True, fin=0.2); parts.append(p)
for w in ['frost', 'inferno', 'plague', 'void']:
    w0 = first(C, 'reel_' + w); we = first(C, 'reel_end_turn', w0); w2 = first(C, 'reel_turn', we); wd = first(C, 'reel_done', w2)
    p = P(); shot('reel.avi', w0 + 0.3, 2.6, p, push=0.07, flash=True, fin=0.12, focus=(0.45, 0.45)); parts.append(p)
    kd = min(wd - w2 - 0.2, 3.2)
    p = P(); shot('reel.avi', wd - kd - 0.2, kd, p, push=0.1, slow_from=kd - 1.4, slow=0.5, focus=(0.45, 0.45)); parts.append(p)
# ---- boss ----
b0 = first(C, 'reel_boss'); be = first(C, 'reel_end_turn', b0); b2 = first(C, 'reel_turn', be); bd = first(C, 'reel_done', b2)
p = P(); shot('reel.avi', b0 + 0.2, 4.0, p, push=0.1, overlay='o_boss.png', ov_at=0.3, ov_dur=2.6, letterbox=True, flash=True, focus=(0.45, 0.45)); parts.append(p)
p = P(); shot('reel.avi', be + 0.6, 3.0, p, push=0.07, letterbox=True, focus=(0.45, 0.45)); parts.append(p)
kd = min(bd - b2 - 0.2, 5.0)
p = P(); shot('reel.avi', b2, kd, p, push=0.14, slow_from=kd - 2.6, slow=0.4, letterbox=True, focus=(0.45, 0.45)); parts.append(p)
# ---- end ----
p = P(); still('c_end.png', 5.5, p, flash=True, fin=0.35, fout=1.5); parts.append(p)

open(T + 'list2.txt', 'w').write(''.join(f"file '{f}'\n" for f in parts))
subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'concat', '-safe', '0', '-i', T + 'list2.txt', '-c', 'copy', T + 'video2.mp4'], check=True)
durs = [float(subprocess.check_output(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', f]).decode()) for f in parts]
total = sum(durs); t_endcard = total - durs[-1]
music = '/home/claude/repo/Projekt-Loop/Audio/soundtrack/Boss of the Same Day.wav'
DROP = 184.6  ## the track drops here → lands on the end card
mstart = max(0.0, DROP - t_endcard)
af = f'afade=t=in:st=0:d=1.5,afade=t=out:st={total-2.5:.2f}:d=2.5'
subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', T + 'video2.mp4', '-ss', f'{mstart:.2f}', '-i', music, '-map', '0:v', '-map', '1:a',
                '-c:v', 'copy', '-c:a', 'aac', '-b:a', '192k', '-af', af, '-t', f'{total:.3f}', T + 'tr2.tmp.mp4'], check=True)
os.replace(T + 'tr2.tmp.mp4', T + 'Projekt_LOOP_trailer_v2.mp4')
print('TRAILER', round(total, 2), 'endcard at', round(t_endcard, 2), 'music start', round(mstart, 2))
