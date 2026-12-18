#!/usr/bin/env python3
"""Cut the trailer from the two raw recordings + title cards, then add music."""
import re, subprocess, os, sys
import sys; T=(sys.argv[1] if len(sys.argv) > 1 else './trailer/').rstrip('/') + '/'
def segs(log):
    d={}
    for l in open(T+log, errors='ignore'):
        m=re.match(r'SEG (\S+) (\d+) (\d+)', l)
        if m: d[m.group(1)]=(int(m.group(2)), int(m.group(3)))
    return d
A=segs('director.log'); B=segs('director_b.log')
ENC=['-c:v','libx264','-crf','19','-preset','veryfast','-pix_fmt','yuv420p','-r','30','-an']
def run(args, out):
    tmp=out.replace('.mp4','.tmp.mp4')
    subprocess.run(['ffmpeg','-v','error','-y']+args+ENC+[tmp], check=True)
    os.replace(tmp, out)
def still(png, dur, out, fin=0.5, fout=0.4):
    vf=f'format=yuv420p,loop=-1:1,trim=duration={dur},fade=t=in:st=0:d={fin},fade=t=out:st={dur-fout}:d={fout}'
    run(['-framerate','30','-i',T+png,'-vf',vf], out)
def clip(src, seg, out, skip=0.0, dur=None, fin=0.25, fout=0.25):
    a,b = seg
    start = a/30.0 + skip
    length = (b-a)/30.0 - skip if dur is None else dur
    vf=f'scale=1920:1080,fade=t=in:st=0:d={fin},fade=t=out:st={length-fout}:d={fout}'
    run(['-ss',f'{start:.3f}','-i',T+src,'-t',f'{length:.3f}','-vf',vf], out)
parts=[]
def add(fn,*a,**k):
    out=T+f'p{len(parts):02d}.mp4'; fn(*a,out=out,**k) if False else None
    return out
plan=[
 ('still','c_logo.png',3.2,{'fin':1.0}),
 ('still','c_tagline.png',2.6,{}),
 ('clip','raw.avi',A['charselect'],{'dur':2.3}),
 ('clip','raw.avi',A['map'],{'skip':0.3,'dur':2.2}),
 ('still','c_combat.png',2.0,{}),
 ('clip','raw_b.avi',B['battle_turn1'],{'dur':min(10.0,(B['battle_turn1'][1]-B['battle_turn1'][0])/30)}),
 ('clip','raw_b.avi',B['battle_kill'],{}),
 ('still','c_worlds.png',2.0,{}),
 ('clip','raw_b.avi',B['world_frost'],{'dur':3.3}),
 ('clip','raw_b.avi',B['world_inferno'],{'dur':3.3}),
 ('clip','raw_b.avi',B['world_plague'],{'dur':3.3}),
 ('clip','raw_b.avi',B['world_void'],{'dur':3.3}),
 ('still','c_meta.png',2.4,{}),
 ('clip','raw.avi',A['event'],{'skip':0.2,'dur':2.1}),
 ('clip','raw.avi',A['shop'],{'skip':0.2,'dur':2.1}),
 ('clip','raw.avi',A['village'],{'skip':0.3,'dur':2.6}),
 ('still','c_end.png',4.8,{'fout':1.2}),
]
files=[]
for i,(kind,src,arg,kw) in enumerate(plan):
    out=T+f'p{i:02d}.mp4'
    if kind=='still': still(src,arg,out,**kw)
    else: clip(src,arg,out,**kw)
    files.append(out); print('done',i,kind,src)
open(T+'list.txt','w').write(''.join(f"file '{f}'\n" for f in files))
subprocess.run(['ffmpeg','-v','error','-y','-f','concat','-safe','0','-i',T+'list.txt','-c','copy',T+'video.mp4'],check=True)
dur=float(subprocess.check_output(['ffprobe','-v','error','-show_entries','format=duration','-of','csv=p=0',T+'video.mp4']).decode())
music='Audio/soundtrack/Cards Against the Dark.wav'
af=f'afade=t=in:st=0:d=1.0,afade=t=out:st={dur-2.8:.2f}:d=2.8'
subprocess.run(['ffmpeg','-v','error','-y','-i',T+'video.mp4','-i',music,'-map','0:v','-map','1:a','-c:v','copy','-c:a','aac','-b:a','192k','-af',af,'-t',f'{dur:.3f}',T+'Projekt_LOOP_trailer.tmp.mp4'],check=True)
os.replace(T+'Projekt_LOOP_trailer.tmp.mp4',T+'Projekt_LOOP_trailer.mp4')
print('TRAILER', dur)
