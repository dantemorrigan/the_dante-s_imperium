"""Generate original stylized Imperium game SFX; Python 3, numpy, no input files."""
import numpy as np
from pathlib import Path
import wave

SR=24000
OUT=Path("game/assets/audio/combat")
rng=np.random.default_rng(20261205)

def t(duration):
    return np.arange(round(duration*SR))/SR

def band(n, f, octaves=1.0, pink=0):
    freqs=np.fft.rfftfreq(n,1/SR)
    scale=np.maximum(1,freqs)
    curve=np.exp(-0.5*(np.log2(scale/f)/octaves)**2)/(np.maximum(1,scale/f)**pink)
    curve[0]=0
    signal=np.fft.irfft(np.fft.rfft(rng.normal(size=n))*curve,n=n)
    return signal/max(1e-8,signal.std())

def sweep(time,f0,f1,decay):
    phase=f1*time + (f0-f1)*decay*(-np.expm1(-time/decay))
    return np.sin(2*np.pi*phase)

def env(time,attack,decay):
    return -np.expm1(-time/attack)*np.exp(-time/decay)

def add(buf,small,at,level,wrap=True):
    ids=np.arange(len(small))+int(at*SR)
    if wrap:
        np.add.at(buf,ids%len(buf),level*small)
    else:
        mask=(ids>=0)&(ids<len(buf)); buf[ids[mask]] += level*small[mask]

def write(name,s,loop=False,peak=.76):
    s=np.tanh(s*.92)
    if not loop:
        fade=min(round(SR*.055),len(s)//8)
        s[-fade:] *= np.sin(np.linspace(np.pi/2,0,fade))**2
    s *= peak/max(1e-6,np.max(np.abs(s)))
    with wave.open(str(OUT/(name+".wav")),"wb") as w:
        w.setparams((1,2,SR,0,"NONE","not compressed"))
        w.writeframes((32767*s).astype("<i2").tobytes())
    print(name,len(s)/SR,round(float(np.sqrt(np.mean(s*s))),3))

def shot(k):
    u=t(.50+.10*k)
    a=.63*band(len(u),1200+380*k,.92)*env(u,.0005,.027+.005*k)
    a+=.35*band(len(u),4400,1.3)*env(u,.00015,.014)
    a+=.9*sweep(u,130+25*k,45-3*k,.039)*env(u,.0012,.084)
    a+=.31*band(len(u),160,.82)*env(u,.004,.116)
    dry=a.copy()
    for delay,atten in [(0.064,.21),(.119,.09),(.190,.047)]:
        add(a,dry,delay,atten,False)
    return a

def impact(k):
    u=t(.27+k*.043)
    a=.27*band(len(u),2200+400*k,.7)*env(u,.0008,.037)
    a+=.86*band(len(u),250+48*k,1.1)*env(u,.0005,.046)
    a+=.64*sweep(u,185-20*k,54,.028)*env(u,.001,.08)
    for i in range(4):
        v=t(.068)
        p=.28*band(len(v),3400,.74)*env(v,.001,.014)
        add(a,p,.036+.019*i,.46**(i/2),False)
    return a

def blast(k):
    u=t(2.70+.4*k)
    a=.40*band(len(u),3400,.72)*env(u,.0006,.040)
    a+=.73*band(len(u),535,.88)*env(u,.0017,.23)
    a+=.67*sweep(u,89+20*k,35-2*k,.20)*env(u,.009,.31)
    a+=.42*band(len(u),94,.95)*env(u,.018,.57)
    a+=.15*band(len(u),44,.73)*env(u,.016,.78)
    for i in range(8):
        v=t(.36)
        p=.40*band(len(v),2500-160*i,1.3)*env(v,.002,.058)
        add(a,p,.072+.09*i,.80**i,False)
    dry=a.copy()
    for delay,atten in [(0.104,.30),(.219,.18),(.37,.13),(.67,.065)]:
        add(a,dry,delay,atten,False)
    return a

for i in range(3):
    write("shot_"+str(i+1),shot(i))
    write("impact_"+str(i+1),impact(i),peak=.69)
for i in range(2):
    write("blast_"+str(i+1),blast(i),peak=.76)

u=t(16)
n=len(u)
air=.115*band(n,89,1.02)+.08*band(n,370,1.1)
air*=(.86+.14*np.cos(2*np.pi*u/16)+.09*np.sin(2*np.pi*3*u/16))
for i,delay in enumerate([.17,1.83,3.98,6.52,7.37,9.43,11.28,13.43,15.17]):
    v=t(3.0)
    distant=(.33*sweep(v,73+3*i,31,.31)+.75*band(len(v),80+4*i,.91))*env(v,.025,.62)
    add(air,distant,delay,[.14,.28,.18,.27,.12,.19,.28,.15,.23][i])
write("distant_front",air,True,.61)

u=t(3.0)
n=len(u)
texture=band(n,221,1.36)+.18*band(n,860,.73)
cycle=(.56+.21*np.sin(2*np.pi*27*u)+.12*np.sin(2*np.pi*54*u))
vehicle=.26*texture*cycle
vehicle += (.22*np.sin(2*np.pi*62*u)+.11*np.sin(2*np.pi*124*u)+.09*np.sin(2*np.pi*186*u))*(.92+.08*np.cos(2*np.pi*u/3))
vehicle+=.065*band(n,66,1)
write("vehicle_motion",vehicle,True,.61)
