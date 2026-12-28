"""Export the local stamp catalogue in the project's seven-column TSV format."""
from common import *
import csv
entries=[]
def add(name,n,text,x,y,w,h):
    entries.append([ID+'_'+name+'.png',n,text,x,y,w,h])
for n in range(24):
    l=(('压实土' if not n else '碎石' if n==15 else '碎石角码 '+str(n)) if n<16
       else '碎石差分 '+str(n-15) if n<20 else '压实土差分 '+str(n-19) if n<23 else '留空')
    add('terrain',n,l,n%8,n//8,1,1)
for i in range(3):add('water',i,'备用水面 '+str(i),4*i,0,4,4)
for i in range(16):
    add('shore',i,['直岸水在','凸岸陆在','凹岸水在','斜岸水在'][i//4]+(['北','东','南','西'] if i<4 else ['东北','东南','西南','西北'])[i%4],i%4,i//4,1,1)
for i in range(20):
    title=(''.join(c for j,c in enumerate('北东南西') if i&(1<<j)) or '留空') if i<16 else ['横 A','横 B','纵 A','纵 B'][i-16]
    add('roads',i,title,4*(i%4),4*(i//4),4,4)
for i,n in enumerate(['左桥头','横中跨','右桥头','上桥头','纵中跨','下桥头']):
    add('bridges',i,n,i%3*4,i//3*4,4,4)
for kind,repeat in [('slopes',8),('caprock',4),('bench',4)]:
    for j in range(repeat):
        for i in range(16):
            contour='浅色顶岩' if kind=='caprock' else '最高平台' if kind=='bench' else '下层土坡' if j<4 else '上层岩坡'
            add(kind,j*16+i,f'{contour} · 角码 {i} / 差分 {j%4+1}',i,j,1,1)
for i,title in enumerate(['压实土','片岩','碎层岩','灰岩']):add('minerals',i,title,i%2*14,i//2*14,14,14)
for i,t in enumerate(['左桥座','跨中短影','右桥座']):add('piers',i,t,i,0,1,5)
for kind,n,w,h in [('oxide','氧化沉积',13,11),('dust','砂尘',11,9)]:
    add(kind,0,n,0,0,w,h)
add('wallbed',0,'可破坏隔墙基础',0,0,2,4)
for i in range(6):add('points',i,'据点 '+str(i+1),i%3*7,i//3*7,7,7)
for i,name in enumerate('ABZY'):add('base_markings',i,'主基地 '+name,i%3*9,i//3*9,9,9)
with (A/(ID+'_layout.tsv')).open('w',encoding='utf-8-sig',newline='') as f:
    out=csv.writer(f,delimiter='\t');out.writerow(['图集','印章','内容','左上列','左上行','格宽','格高']);out.writerows(entries)
