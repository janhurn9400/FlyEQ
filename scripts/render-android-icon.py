#!/usr/bin/env python3
"""Renders the Android launcher icon from the iPhone/Mac icon artwork (FlyEQ/AppIcon.icon/Assets/blob-light.png).

Background layer: the artwork as the visible 72 dp of the 108 dp adaptive layer, its soft edge stretched outwards.
Monochrome layer (themed icons): the drop and the three rails as one silhouette, traced with the app's own blob
geometry (ToneBlob.kt) at +3 dB, placed where they sit in the artwork. Needs Pillow.
"""
import math
from PIL import Image, ImageDraw, ImageFilter
import os
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..') + '/'
art=Image.open(ROOT+'FlyEQ/AppIcon.icon/Assets/blob-light.png').convert('RGB')
# geometry of the blob in the artwork (px): measured from the rail caps and the +6 dB dots
cx,cy=512,578; dp=2.88; R=420
half=8*dp; core=lobe=0.3*R; SAG=0.28
ANG=[math.radians(a) for a in (150,270,30)]
zero=0.52*R; plus=R-9*dp; reach=zero+0.5*(plus-zero)+14*dp
dball=max(0,reach-lobe*1.18)
balls=[(0,0,core)]+[(math.cos(a)*dball,math.sin(a)*dball,lobe) for a in ANG]
def field(x,y): return sum(r*r/max((x-bx)**2+(y-by)**2,0.01) for bx,by,r in balls)
def wrap(a): return (a+math.pi)%(2*math.pi)-math.pi
pts=[]
for s in range(240):
    t=s/240*2*math.pi; dx,dy=math.cos(t),math.sin(t)
    o=i=R*1.4
    while i>1 and field(dx*i,dy*i)<1: o=i; i-=2
    for _ in range(14):
        m=(i+o)/2
        if field(dx*m,dy*m)>=1: i=m
        else: o=m
    between=min(abs(wrap(t-a)) for a in ANG)
    r=(i+o)/2*(1-SAG*math.sin(between*1.5)**2)
    pts.append((cx+dx*r,cy+dy*r))
def capsule(a):
    ux,uy=math.cos(a),math.sin(a); nx,ny=-uy,ux
    p=[(cx+nx*half,cy+ny*half)]
    for k in range(17):
        f=math.pi*k/16
        p.append((cx+ux*R+nx*math.cos(f)*half+ux*math.sin(f)*half, cy+uy*R+ny*math.cos(f)*half+uy*math.sin(f)*half))
    p.append((cx-nx*half,cy-ny*half))
    return p
RES=ROOT+'android/app/src/main/res/'
# 1. Background layer. The artwork is extended past its soft edge (edge pixels stretched, then blurred), and the
#    108 dp layer is cut from that so that the artwork fills SCALE of the visible 72 dp, moved down by DOWN artwork
#    px: launchers mask the layer to a circle at most, and the rail ends must stay inside it.
SCALE=0.88; DOWN=50; E=450
W=1024+2*E
ext=Image.new('RGB',(W,W))
ext.paste(art,(E,E))
ext.paste(art.crop((0,0,1024,1)).resize((1024,E)),(E,0))
ext.paste(art.crop((0,1023,1024,1024)).resize((1024,E)),(E,E+1024))
ext.paste(art.crop((0,0,1,1024)).resize((E,1024)),(0,E))
ext.paste(art.crop((1023,0,1024,1024)).resize((E,1024)),(E+1024,E))
for (x,y),(px,py) in {(0,0):(0,0),(E+1024,0):(1023,0),(0,E+1024):(0,1023),(E+1024,E+1024):(1023,1023)}.items():
    ext.paste(art.getpixel((px,py)),(x,y,x+E,y+E))
ext=ext.filter(ImageFilter.GaussianBlur(40))
ext.paste(art,(E,E))
LAYER=1024/(SCALE*72/108)                     # the 108 dp layer, in artwork px
LX=512-LAYER/2; LY=512-DOWN-LAYER/2             # its top left, in artwork px
N=864
back=ext.crop((round(E+LX),round(E+LY),round(E+LX+LAYER),round(E+LY+LAYER))).resize((N,N),Image.LANCZOS)
back.save(RES+'drawable-nodpi/ic_launcher_background.png',optimize=True)
# 2. Monochrome (themed icons): the drop and the rails as one silhouette, same place as in the artwork.
def path(poly):
    q=[((x-LX)*1536/LAYER,(y-LY)*1536/LAYER) for x,y in poly]
    return 'M'+' L'.join(f'{x:.1f},{y:.1f}' for x,y in q)+' Z'
paths=[path(pts)]+[path(capsule(a)) for a in ANG]
xml='<?xml version="1.0" encoding="utf-8"?>\n<!-- The blob from the app icon as one silhouette for themed icons; generated, see scripts/render-android-icon.py. -->\n<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="1536" android:viewportHeight="1536">\n'+''.join(f'    <path android:fillColor="@android:color/white" android:pathData="{p}"/>\n' for p in paths)+'</vector>\n'
open(RES+'drawable/ic_launcher_monochrome.xml','w').write(xml)
# 3. Foreground: empty, the artwork is all in the background.
open(RES+'drawable/ic_launcher_foreground.xml','w').write('<?xml version="1.0" encoding="utf-8"?>\n<!-- Empty: the whole icon (the glass blob) is in the background layer. -->\n<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">\n    <path android:fillColor="#00000000" android:pathData="M0,0h1v1h-1z"/>\n</vector>\n')
