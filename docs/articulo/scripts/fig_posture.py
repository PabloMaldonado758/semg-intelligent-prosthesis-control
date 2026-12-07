import sys, io, subprocess
sys.path.insert(0,'/home/claude/gestos2')
import generar_gifs_gestos as g
from PIL import Image
import matplotlib; matplotlib.use('Agg')
import matplotlib.pyplot as plt
plt.rcParams['font.family']='TeX Gyre Termes'
def pose_png(name,label=True):
    s=g.Svg(); s.defs.append(g.STATIC_DEFS)
    s.add(f'<rect width="{g.W}" height="{g.H}" fill="#FFFFFF"/>')
    g.draw_body(s); g.draw_forearm(s,1.0 if name!='relax' else 0.0); g.draw_hand(s,g.POSES[name])
    svg=s.render().replace('Myo: logo hacia afuera, alineado con el dedo medio','Logo outward, in line with middle finger' if label else '')
    if not label:
        svg=svg.replace('stroke="#5B6678" stroke-width="1.1"','stroke="none"').replace('r="2" fill="#5B6678"','r="0" fill="none"')
    png=subprocess.run(['rsvg-convert','-w',str(g.W*4),'-h',str(g.H*4)],input=svg.encode(),capture_output=True,check=True).stdout
    im=Image.open(io.BytesIO(png)).convert('RGB')
    return im.crop((4*150,4*56,4*560,4*352))
ims=[pose_png('relax'),pose_png('open',False),pose_png('close',False)]
fig,axs=plt.subplots(1,3,figsize=(7.1,1.85))
for ax,im,t in zip(axs,ims,['(a) Rest: fingers slightly flexed','(b) Open: sustained extension','(c) Close: sustained fist']):
    ax.imshow(im); ax.axis('off'); ax.set_title(t,fontsize=8,pad=2)
fig.subplots_adjust(left=0.005,right=0.995,top=0.88,bottom=0.0,wspace=0.03)
fig.savefig('figs/posture.pdf',dpi=300); fig.savefig('figs/posture.png',dpi=200)
