from PIL import Image, ImageDraw
def die(size,pad,radius):
    S=1024; im=Image.new('RGB',(S,S),(17,17,17)); d=ImageDraw.Draw(im)
    a=int(S*pad); b=S-a
    d.rounded_rectangle([a,a,b,b],radius=int((b-a)*radius),fill=(235,235,235))
    w=b-a; pip=int(w*0.085)
    for fx,fy in [(.25,.25),(.75,.25),(.5,.5),(.25,.75),(.75,.75)]:
        cx=a+w*fx; cy=a+w*fy; d.ellipse([cx-pip,cy-pip,cx+pip,cy+pip],fill=(17,17,17))
    return im.resize((size,size),Image.LANCZOS)
die(192,.14,.18).save('app/icons/icon-192.png')
die(512,.14,.18).save('app/icons/icon-512.png')
die(512,.26,.18).save('app/icons/icon-maskable-512.png')   # extra margin: safe zone for round/squircle masks
die(180,.12,.18).save('app/icons/apple-touch-icon.png')
die(32,.08,.2).save('app/icons/favicon-32.png')
print('icons ok')
