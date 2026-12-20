"""Original, reproducible field guide. Run from the project root with reportlab, numpy and Pillow."""
import math, random
import numpy as np
from PIL import Image, ImageDraw
from reportlab.pdfgen import canvas
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.lib.colors import HexColor
from reportlab.lib.utils import ImageReader
from pathlib import Path

def landscape(seed):
    rng = np.random.default_rng(seed)
    r = random.Random(seed)
    W,H=1800,600
    x=np.arange(W)/W
    y=np.arange(H)[:,None]/H
    def rgb(c):
        return np.array(list(bytes.fromhex(c)),dtype=float)
    def noise(k):
        return np.interp(x, np.linspace(0,1,k),rng.normal(size=k))
    sky=rgb('e4e9dc')+(rgb('fff0d6')-rgb('e4e9dc'))*np.minimum(1,y*2)[:,:,None]
    a=np.repeat(sky,W,axis=1)
    a[((x-.7)*3)**2+(y-.235)**2<.096**2]=rgb('e9a06e')
    for i,c in enumerate(['c5d4c7','a6c3bd','82aba8','588e90','356d74','194e58','103d43']):
        level=[.32,.405,.515,.63,.72,.9,1.055][i]
        peaks= sum(noise(k)*s for k,s in [(7,.049),(14,.033),(32,.017),(72,.009),(150,.005),(330,.003),(850,.0018)])
        m=level+peaks-.16*np.cos(x*6.28+i*1.6)*(.33+i*.07)
        if i>=3: m=level+.6*peaks-abs(x-.5)*.68+.096*np.cos(x*5+i*3)
        mist=np.minimum(.88,np.maximum(0,(y-level+.09)*2.25))[:,:,None]
        col=rgb(c)+(rgb('ecf0e5')-rgb(c))*mist
        if i==4:
            water=y>.735
            a=np.where(water[:,:,None],rgb('c3d9cf')+rng.normal(0,4,(H,1,1)),a)
            for j in range(90):
                t=r.randrange(442,600)
                u=r.randrange(W)
                a[t:t+r.randint(1,3),u:u+r.randint(6,140)]+=20
        a=np.where((y>m)[:,:,None],col,a)
        if i>=4:
            for j in range(1300):
                u=r.randrange(W); t=int(m[u]*H)
                h=int(r.uniform(2,10)*(i-3)**1.6)
                if t-h<0 or t-h>=H:continue
                for d in range(h):
                    w=int(.18*d*r.random())
                    a[t-h+d:t-h+d+1,max(0,u-w):u+w+1]=rgb(c)+r.uniform(-4,5)
    a+=rng.normal(0,4.8,(H,W,1))
    img=Image.fromarray(np.uint8(a.clip(0,255)))
    d=ImageDraw.Draw(img)
    for u,v,s in [(967,132,17),(1020,110,23),(1050,154,12),(926,164,9),(999,169,10)]:
        d.line([(u-s,v-s*.31),(u-s*.4,v-s*.24),(u,v),(u+.5*s,v-.48*s),(u+s,v-.6*s)],fill='#345455',width=3)
    return img

chapters=[
('山径初见','踏上山径','清晨，石阶上留着一串深色的脚印。沿着山脚的小路向上，身后的街道渐渐隐去，脚边的草叶却越发清晰。','试着放慢脚步，选一块岩石作为今天的起点。记下太阳的方向、风吹来的位置，以及此刻最先听到的声音。','换一个尺度','把视线从脚下移到天边，再慢慢收回来。先描出山脊的轮廓，再找出最近的一片叶子。'),
('','林间的声音','闭上眼睛，溪流的声音连成一条线，远方偶尔传来鸟鸣。脚下的碎石也在每一次迈步时发出细小的响声。','在纸上画一个圆，把自己放在圆心。听到声音时，在相应的方向点一个点。声音持续得越久，线就画得越长。','一张声音地图','等一分钟再画一张。比较两张地图，有没有第一遍未曾发现的细节？'),
('','树影的刻度','枝条在岩石上投下交错的影子。云层掠过时，原本分明的边缘很快柔和下来。','在山坡上找到一根直立的树枝，记下影子末端落在哪块石头上。午后沿原路返回，可以观察光线的方向发生了怎样的变化。','记录变化','选择固定的观察位置。每次停留都记下时间，再用简短的线条勾出轮廓。'),
('光与山色','晨雾的边界','沿山路转过一个弯，山谷里浮着一带白雾。雾里的松树只剩下淡淡的剪影，近处的枝叶却根根分明。','雾由悬浮在空气里的微小水滴等组成。光经过这些水滴时向不同方向散射，远处景物与背景之间的反差随之减小。','雾散时分','找一条若隐若现的山脊，观察它怎样慢慢显露。树冠和石壁，哪一个先变清晰？'),
('','光穿过树林','阳光从树冠的空隙穿过，在潮湿的林间形成一束束亮带。退后几步，亮带便换了位置。','空气中的小水滴或尘粒能把部分光散射到我们的眼睛里。以阴暗的树林为背景时，穿过空隙的光束就格外显眼。','明暗之间','站在树荫里，寻找亮度不同的几处空地。把最亮和最暗的地方分别画在纸上。'),
('','远山的颜色','站在山脊上向远处眺望，眼前的树林是深绿色的，再远一些，山峦渐渐变成了青灰色。到了天边，几乎只剩下一抹淡蓝。','山与我们之间的空气，会改变我们看到的颜色。阳光穿过大气时，波长较短的蓝光比红光更容易被空气分子散射。','空气中的光','视线穿过的空气越多，沿途散射进入眼睛的光就越明显。它叠加在山体传来的光上，使远处的山色显得更淡，轮廓也更柔和。'),
('','日落之前','傍晚的光从山谷一侧斜斜照来。原本呈青灰色的山壁逐渐染上了柔和的橙色，背阴的山坡却显得更冷了。','太阳接近地平线时，阳光需要穿过更长的一段大气。较多蓝光在途中被散射出去，直射到山壁上的光便偏向暖色。','同一座山','比较正午和黄昏的山色。把光照条件也记下来，留意哪些变化来自天空，哪些来自山本身。'),
('溪流与湖泊','水面的倒影','山脚下的湖面像一张平整的纸，倒映着山脊和树木。一阵微风掠过，连贯的线条忽然碎成了无数闪亮的短线。','平静的水面能像镜子一样反射光。涟漪改变了水面各处的朝向，相邻的小片水面便会把不同方向的光送进眼睛。','风停以后','找一棵靠近岸边的树，观察它在水中的影子从破碎到完整的过程。'),
('','溪石的纹理','在水流转弯的地方，浅滩上铺满了大小不一的石子。有些表面还带着细小的棱角，有些已经变得很圆润。','石子随流水搬运，在碰撞与摩擦中逐渐磨掉棱角。石头的硬度、原来的形状和水流的强弱都会影响这一过程。','沿岸比较','观察浅滩上的一小片区域，试着按大小和形状把石子分组，再到另一处重复观察。'),
('','雨后的山谷','雨停了，原本细细的溪流变得宽了许多。树叶上还不时有水珠滴下，泥土的气味弥漫在小径上。','一部分雨水沿着地表汇入沟谷，另一部分渗入土壤。山坡的坡度、地表覆盖和土壤的状态都会影响水的去向。','寻找水的痕迹','在路边找出雨水冲刷出的细沟，沿着水痕观察落叶和泥沙堆积的位置。'),
('重返山野','季节的信号','同一条山路，春天最先映入眼帘的是新叶，秋天则是透过树梢显露出来的天空。','选定一棵容易辨认的树，在不同的月份从同一个角度观察它。记下芽、叶、花和果实出现的时间。','一年的刻度','把每一次记录放在一条时间线上，比较不同季节里变化最快的部位。'),
('','写给下次出发','回到山脚，最初的那块岩石又出现在眼前。清晨留下的脚印已经干了，石头上的光斑也移动了位置。','翻开今天的记录，挑出一个最想继续追问的现象。给它画一张小图，把已经看到的细节和自己的猜想分开记下。','带着问题回来','如果下次只能在山中停留十分钟，你会选在哪里？试着写下理由，留给下次出发的自己。')]
for name,index in [('Song',6),('Head',0)]:
    pdfmetrics.registerFont(TTFont(name,'/System/Library/Fonts/Supplemental/Songti.ttc',subfontIndex=index))
pdfmetrics.registerFont(TTFont('Geo','/System/Library/Fonts/Supplemental/Georgia.ttf'))
dest=Path('Resources/Sample');dest.mkdir(parents=True,exist_ok=True)
c=canvas.Canvas(str(dest/'山野观察笔记.pdf'),pagesize=(600,818))
c.setTitle('山野观察笔记');c.setAuthor('Sidenote')
def txt(x,y,s,sz=16,font='Song',col='273633'):
    c.setFillColor(HexColor('#'+col));c.setFont(font,sz);c.drawString(x,818-y,s)
def para(y,s):
    while s:
        n=29
        if len(s)>n and s[n] in '，。？、：':n+=1
        txt(55,y,s[:n],16.4);s=s[n:];y+=29
    return y
art=[ImageReader(landscape(i)) for i in [5,8,13,19]]
k=0
for p,(chapter,title,first,second,sub,third) in enumerate(chapters,1):
    c.bookmarkPage('p'+str(p))
    if chapter:
        k+=1;idx=0;label=chapter
        c.bookmarkPage('c'+str(k));c.addOutlineEntry(chapter,'c'+str(k),0)
    idx+=1;c.addOutlineEntry(title,'p'+str(p),1)
    txt(55,40,'山 野 观 察 笔 记',10,'Head','627c73')
    txt(437,40,'FIELD NOTES     /     %02d'%p,9,'Geo','627c73')
    c.setStrokeColor(HexColor('#c5d2cc'));c.setLineWidth(.6);c.line(55,765,545,765)
    txt(55,95,'%02d.%02d'%(k,idx),15,'Geo','357c6c');txt(112,94,label,14,'Head','357c6c')
    txt(53,146,title,36,'Head','192f2c')
    c.drawImage(art[k-1],55,818-339,490,163)
    txt(55,358,'图 %d.%d    %s'%(k,idx,['清晨的山径','林间的回声','日光下的山坡','山谷里的雾带','树林与光','晴日里层层叠叠的山峦','夕照下的群峰','山间湖泊','溪流的来处','雨后初晴','季节交替','归途'][p-1]),11,'Song','657972')
    y=para(400,first);y=para(y+12,second)
    txt(55,y+18,sub,21,'Head','234d44');para(y+55,third)
    txt(295,781,str(p),12,'Geo','627c73')
    c.showPage()
c.save()
artwork=landscape(8);artwork.save('Resources/Hills.png')
