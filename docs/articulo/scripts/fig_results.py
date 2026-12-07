import csv, numpy as np, matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
plt.rcParams['font.family']='TeX Gyre Termes'; plt.rcParams['font.size']=8
rows=list(csv.DictReader(open('/mnt/user-data/uploads/semg-intelligent-prosthesis-control/resultados/time_llm_usuarios/20261206_193259/pliegues.csv')))
variants=[('combinado','Combined (deployed)','#2F5F9E'),('solo_time_llm','Time-LLM branch only','#BDBDBD'),('solo_caracteristicas','Feature branch only','#7A7A7A')]
metrics=[('macro_recall','Macro recall\n(windows)'),('movement_accuracy','Movement accuracy\n(windows)'),('segment_accuracy','Gesture accuracy\n(majority vote)')]
fig,ax=plt.subplots(figsize=(3.35,2.25))
w=0.26
for j,(v,name,c) in enumerate(variants):
    for i,(m,_) in enumerate(metrics):
        vals=[float(r[m]) for r in rows if r['variante']==v]
        x=i+(j-1)*w; mean=np.mean(vals)
        ax.bar(x,mean,w*0.92,color=c,label=name if i==0 else None,zorder=2)
        ax.scatter([x]*len(vals),vals,s=7,color='black',zorder=3,linewidths=0)
        ax.text(x,mean+0.015 if max(vals)<mean+0.01 else max(vals)+0.015,f'{mean:.2f}',ha='center',va='bottom',fontsize=6.3)
ax.set_xticks(range(3)); ax.set_xticklabels([m[1] for m in metrics],fontsize=7)
ax.set_ylim(0,1.12); ax.set_yticks([0,.25,.5,.75,1]); ax.set_ylabel('Score on unseen session',fontsize=7.5)
for s in ('top','right'): ax.spines[s].set_visible(False)
ax.grid(axis='y',color='#E5E5E5',lw=0.6,zorder=0)
ax.legend(fontsize=6.4,frameon=False,ncol=3,loc='upper center',bbox_to_anchor=(0.5,1.14),handlelength=1.2,columnspacing=0.8)
fig.tight_layout(pad=0.3)
fig.savefig('figs/cross_session.pdf'); fig.savefig('figs/cross_session.png',dpi=220)
