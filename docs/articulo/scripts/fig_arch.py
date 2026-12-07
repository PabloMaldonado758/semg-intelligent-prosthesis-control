import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch
plt.rcParams['font.family']='TeX Gyre Termes'
fig=plt.figure(figsize=(7.1,3.3))
ax=fig.add_axes([0,0,1,1]); ax.set_xlim(0,710); ax.set_ylim(0,330); ax.axis('off')
NAVY='#14284B'; EDGE='#4A5568'
def box(x,y,w,h,title,sub,fc='white',ec=EDGE,lw=0.9,tsize=8.2):
    ax.add_patch(FancyBboxPatch((x,y),w,h,boxstyle='round,pad=0,rounding_size=6',fc=fc,ec=ec,lw=lw))
    ax.text(x+w/2,y+h-11,title,ha='center',va='center',fontsize=tsize,fontweight='bold',color=NAVY)
    for i,s in enumerate(sub):
        ax.text(x+w/2,y+h-24-10.5*i,s,ha='center',va='center',fontsize=6.9,color='#222')
def arrow(x0,y0,x1,y1,color=EDGE,ls='-',text=None,tx=None,ty=None,conn='arc3'):
    ax.add_patch(FancyArrowPatch((x0,y0),(x1,y1),arrowstyle='-|>',mutation_scale=8,color=color,lw=0.9,linestyle=ls,connectionstyle=conn))
    if text: ax.text(tx,ty,text,fontsize=6.4,color=color,ha='center',style='italic')
def band(y,h,label,fc,bottom=False):
    ax.add_patch(FancyBboxPatch((6,y),698,h,boxstyle='round,pad=0,rounding_size=8',fc=fc,ec='none'))
    ax.text(14,(y+11) if bottom else (y+h-9),label,fontsize=7.2,fontweight='bold',color=NAVY,va='center')
band(262,64,'(a) Offline: data and training (Python / PyTorch)','#EEF3FA')
band(84,172,'(b) Online control loop in MATLAB R2023b (period 200 ms)','#F6F7F9',bottom=True)
band(4,74,'(c) Actuation and position feedback','#FBF3EE')
# offline
xs=[22,190,358,526]; W=150
box(xs[0],268,W,44,'Guided capture',['Myo, 8 ch at 200 Hz, cue animation'])
box(xs[1],268,W,44,'Labelled trials',['rest / open / close, quality check'])
box(xs[2],268,W,44,'Cross-session training',['leave-one-subject/session-out'])
box(xs[3],268,W,44,'Checkpoint',['Time-LLM classifier (.pt)'])
for i in range(3): arrow(xs[i]+W,290,xs[i+1],290)
# online
y=122; h=72; w=104
cx=[18,132,246,360,474,588]
box(cx[0],y,w,h,'sEMG input',['MyoMex (live) or CSV','window 40 x 8','(200 ms)'],fc='#EAF5EE',ec='#3C8C5A')
box(cx[1],y,w,h,'Time-LLM',['intent: open / rest / close','softmax confidence','~50 ms inference'],fc='#EAF0FA',ec='#3F6FB5')
box(cx[2],y,w,h,'Intent gate',['min. confidence','k consecutive votes','confirm before acting'],fc='#EAF0FA',ec='#3F6FB5')
box(cx[3],y,w,h,'Planner',['rule-based baseline','or LLM agent with','tool calling'],fc='#FDF1E4',ec='#C9832E')
box(cx[4],y,w,h,'Safety validator',['direction from sEMG','speed x period step','max. closure limit'],fc='#FBEAEA',ec='#C0504D')
box(cx[5],y,w,h,'Target',['3D simulator (HTTP)','or Handi prosthesis','frame A..F / stop S'],fc='#EAF5EE',ec='#3C8C5A')
for i in range(5): arrow(cx[i]+w,y+h/2,cx[i+1],y+h/2)
ax.plot([xs[3]+W/2,xs[3]+W/2,cx[1]+w/2],[268,259,259],color='#3F6FB5',lw=0.9,ls='--')
arrow(cx[1]+w/2,259,cx[1]+w/2,y+h,color='#3F6FB5',ls='--')
ax.text(560,246,'checkpoint loaded once via pyenv',fontsize=6.4,color='#3F6FB5',style='italic',ha='center')
# LLM server
box(342,206,140,34,'LM Studio (local LLM)',['OpenAI-compatible tool calls'],fc='#FFF8E1',ec='#C9A227',tsize=7.6)
arrow(412,206,412,y+h,color='#C9A227')
# feedback
box(470,16,230,46,'Telemetry',['simulator: GET /api/state','prosthesis: GET /status (encoders A-D, F)'],fc='white')
arrow(cx[5]+w/2,y,cx[5]+w/2,62)
ax.add_patch(FancyArrowPatch((470,39),(412,39),arrowstyle='-',color='#C0504D',lw=0.9))
arrow(412,39,412,y,color='#C0504D')
arrow(520,62,526,y,color='#C0504D')
ax.text(300,44,'closure % and "previous" outcome\nfed back to the LLM prompt',fontsize=6.4,color='#C0504D',ha='center',style='italic')
fig.savefig('figs/architecture.pdf'); fig.savefig('figs/architecture.png',dpi=200)
