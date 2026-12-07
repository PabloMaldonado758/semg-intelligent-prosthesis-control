import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch
plt.rcParams['font.family']='TeX Gyre Termes'
fig=plt.figure(figsize=(3.35,3.6))
ax=fig.add_axes([0,0,1,1]); ax.set_xlim(0,335); ax.set_ylim(0,360); ax.axis('off')
NAVY='#14284B'; EDGE='#4A5568'
def box(x,y,w,h,title,sub=(),fc='white',ec=EDGE,dash=False):
    ax.add_patch(FancyBboxPatch((x,y),w,h,boxstyle='round,pad=0,rounding_size=5',fc=fc,ec=ec,lw=0.9,ls='--' if dash else '-'))
    ax.text(x+w/2,y+h-9,title,ha='center',va='center',fontsize=7.4,fontweight='bold',color=NAVY)
    for i,s in enumerate(sub): ax.text(x+w/2,y+h-20-9*i,s,ha='center',va='center',fontsize=6.3,color='#222')
def arrow(x0,y0,x1,y1,c=EDGE): ax.add_patch(FancyArrowPatch((x0,y0),(x1,y1),arrowstyle='-|>',mutation_scale=7,color=c,lw=0.8))
box(95,322,145,32,'sEMG window',['40 samples x 8 channels, z-scored'],fc='#EAF5EE',ec='#3C8C5A')
# left branch time-llm
box(8,268,150,32,'Patching',['7 patches of 10 samples (stride 5)'])
box(8,214,150,32,'Patch embedding',['linear 80 -> 768'])
box(8,160,150,32,'Reprogramming',['cross-attention to word prototypes'])
box(8,106,150,32,'Prompt-as-Prefix',['task text + window RMS'],fc='#FFF8E1',ec='#C9A227')
box(8,52,150,32,'Frozen DistilGPT-2',['first 2 layers, mean of 7 tokens'],fc='#EAF0FA',ec='#3F6FB5')
# right branch
box(178,214,150,32,'Feature extraction',['MAV, RMS, WL, ZC, SSC x 8 = 40'])
box(178,160,150,32,'Feature head',['LayerNorm, 40 -> 64 -> 3'])
box(95,8,145,30,'Sum of logits -> softmax',['open / rest / close + confidence'],fc='#FBEAEA',ec='#C0504D')
arrow(140,322,83,300); arrow(195,322,253,246)
for y0,y1 in [(268,246),(214,192),(160,138),(106,84)]: arrow(83,y0,83,y1)
arrow(253,214,253,192)
box(8,8,74,30,'Linear head',['LN, 768 -> 3'],fc='white')
arrow(43,52,43,38); arrow(82,23,95,23); arrow(253,160,200,38)
ax.text(253,128,'feature branch',fontsize=6.4,style='italic',color=EDGE,ha='center')
ax.text(83,350,'',fontsize=6)
fig.savefig('figs/model.pdf'); fig.savefig('figs/model.png',dpi=220)
