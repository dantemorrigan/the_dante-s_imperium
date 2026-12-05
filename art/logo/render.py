"""Render the production wordmark. Run from repository root with Pillow."""
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont
from pathlib import Path
import random

W,H=1450,450
r=random.Random(67)
def empty():
    return Image.new("L",(W,H),0)
def flat(color,mask):
    layer=Image.new("RGBA",(W,H),color)
    layer.putalpha(mask)
    return layer
def offset(image,dx,dy):
    result=empty()
    result.paste(image,(dx,dy))
    return result
def block(word,size,tracking,y):
    mask=empty()
    font=ImageFont.truetype("game/assets/fonts/IBMPlexSans.ttf",size)
    try: font.set_variation_by_name("Bold")
    except OSError: pass
    d=ImageDraw.Draw(mask)
    lengths=[font.getlength(c)+tracking for c in word]
    x=(W-sum(lengths)+tracking)/2
    for ch,length in zip(word,lengths):
        d.text((round(x),y),ch,font=font,fill=255,anchor="lt",stroke_width=1)
        x+=length
    return mask

smoke=empty()
for i in range(150):
    x=r.uniform(35,W-35)
    center=280 + 59*(1-abs(x-W/2)/(W/2))
    y=r.gauss(center,36)
    rx,ry=r.uniform(30,128),r.uniform(8,41)
    blob=empty()
    ImageDraw.Draw(blob).ellipse((x-rx,y-ry,x+rx,y+ry),fill=r.randint(8,34))
    smoke=ImageChops.add(smoke,blob.filter(ImageFilter.GaussianBlur(r.uniform(15,35))))
smoke=smoke.point(lambda a:min(72,round(a*0.68)))
out=flat("#98b6cc",smoke)

for mask in [block("THE DANTE’S",78,15,53),block("IMPERIUM",224,7,153)]:
    bounds=mask.getbbox()
    upper,lower=bounds[1],bounds[3]
    big=mask.filter(ImageFilter.MaxFilter(13))
    out.alpha_composite(flat("#081321",offset(big.filter(ImageFilter.GaussianBlur(8)),0,10)))
    out.alpha_composite(flat("#081019",offset(big,0,4)))
    out.alpha_composite(flat("#526475",mask.filter(ImageFilter.MaxFilter(7))))
    out.alpha_composite(flat("#172537",mask.filter(ImageFilter.MaxFilter(3))))
    mat=Image.new("RGBA",(W,H), "#344757")
    pix=mat.load()
    stops=[(0,(246,248,249)),(.16,(180,197,208)),(.44,(117,137,156)),(.57,(150,163,178)),(.73,(88,109,130)),(1,(34,52,75))]
    for y in range(upper,lower):
        t=(y-upper)/max(1,lower-upper-1)
        j=next(a for a in range(len(stops)-1) if t<=stops[a+1][0])
        z=(t-stops[j][0])/(stops[j+1][0]-stops[j][0])
        c=[round(stops[j][1][i]*(1-z)+stops[j+1][1][i]*z) for i in range(3)]
        for x in range(bounds[0],bounds[2]):
            noise=r.randint(-6,6) + (5 if y%17==0 else 0)
            pix[x,y]=tuple(max(0,min(255,a+noise)) for a in c)+(255,)
    mat.putalpha(mask)
    out.alpha_composite(mat)
    bevel=ImageChops.subtract(mask,offset(mask,0,4))
    out.alpha_composite(flat("#f1f7fa",bevel.point(lambda a:a*.82)))
    bevel2=ImageChops.subtract(mask,offset(mask,0,-5))
    out.alpha_composite(flat("#223447",bevel2))
    out.alpha_composite(flat("#b9c9d6",ImageChops.subtract(mask,offset(mask,2,1)).point(lambda a:a*.5)))
bbox=out.getbbox()
out=out.crop((max(bbox[0]-15,0),max(bbox[1]-14,0),min(bbox[2]+15,W),min(bbox[3]+14,H)))
out.save("game/assets/ui/imperium-logo.png",optimize=True)
