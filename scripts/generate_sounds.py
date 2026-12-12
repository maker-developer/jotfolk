import numpy as np, wave, sys, os
# Generates Jotfolk's interface sounds (all synthesized, ours). Usage: python3 scripts/generate_sounds.py assets/sounds
# then convert with: afconvert -f caff -d LEI16 assets/sounds/<name>.wav Jotfolk/Resources/Sounds/<name>.caf
SR = 44100
out = sys.argv[1]
rng = np.random.default_rng(7)

def t(d): return np.arange(int(SR*d))/SR
def env(n, a, d):  # attack seconds, exp decay tau
    x = np.arange(n)/SR
    e = np.exp(-x/d)
    if a > 0:
        e *= np.clip(x/a, 0, 1)
    return e
def bell(f, d, partials=((1,1),(2.0,0.35),(3.01,0.12),(4.2,0.05)), tau=0.25, a=0.002):
    x = t(d); s = np.zeros_like(x)
    for m, g in partials:
        s += g*np.sin(2*np.pi*f*m*x)*np.exp(-x/(tau/(m**0.6)))
    return s*np.clip(x/a,0,1)
def lowpass(x, cutoff):
    a = np.exp(-2*np.pi*cutoff/SR); y = np.zeros_like(x); p = 0.0
    for i, v in enumerate(x):
        p = (1-a)*v + a*p; y[i] = p
    return y
def bandnoise(n, f_start, f_end):
    # noise through a moving resonant band (two one-pole stages around a swept freq)
    noise = rng.standard_normal(n)
    y = np.zeros(n); lp1 = lp2 = 0.0
    for i in range(n):
        f = f_start + (f_end - f_start)*i/n
        a = np.exp(-2*np.pi*f/SR)
        lp1 = (1-a)*noise[i] + a*lp1
        lp2 = (1-a)*lp1 + a*lp2
        y[i] = lp1 - lp2
    return y
def place(base, s, at):
    i = int(at*SR); end = min(len(base), i+len(s)); base[i:end] += s[:end-i]; return base
def fade(s, ms=4):
    n = int(SR*ms/1000); s[-n:] *= np.linspace(1,0,n); return s
def save(name, s, peak=0.8):
    s = s/np.max(np.abs(s))*peak
    s = fade(s)
    pcm = (s*32767).astype(np.int16)
    with wave.open(os.path.join(out, name+'.wav'), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())

# Task done: a soft wooden "tik" with a bright body.
s = bell(1318.5, 0.16, ((1,1),(2.4,0.3),(4.1,0.08)), tau=0.035, a=0.0008)
click = rng.standard_normal(int(SR*0.004))*np.linspace(1,0,int(SR*0.004))*0.25
s = place(s, click, 0)
save('done', s, 0.7)

# Day done: a rising four-note marimba arpeggio (C6 E6 G6 C7).
s = np.zeros(int(SR*1.1))
for i, f in enumerate([1046.5, 1318.5, 1568.0, 2093.0]):
    note = bell(f, 0.8, ((1,1),(4.0,0.18),(9.9,0.04)), tau=0.22 + 0.06*i, a=0.001)
    place(s, note*(0.8+0.07*i), i*0.085)
save('dayDone', s, 0.75)

# Send: a short airy whoosh rising in pitch.
n = int(SR*0.24)
s = bandnoise(n, 500, 3200)*np.sin(np.linspace(0,np.pi,n))**1.5
save('send', s, 0.55)

# Jot replied: two warm bell notes, G5 then C6.
s = np.zeros(int(SR*0.75))
place(s, bell(784.0, 0.6, tau=0.3), 0)
place(s, bell(1046.5, 0.6, tau=0.35)*0.9, 0.11)
save('reply', lowpass(s, 5000), 0.6)

# Jot made something: a round "pop".
x = t(0.12)
f = 260 + 700*np.exp(-x/0.018)
s = np.sin(2*np.pi*np.cumsum(f)/SR)*np.exp(-x/0.035)*np.clip(x/0.001,0,1)
save('create', s, 0.7)

# New page: paper sliding then settling.
n = int(SR*0.32)
paper = rng.standard_normal(n)
paper = paper - lowpass(paper, 1800)
shape = np.concatenate([np.linspace(0,1,int(n*0.55))**2, np.exp(-np.arange(n-int(n*0.55))/(SR*0.03))])
s = paper*shape
s = place(s, bandnoise(int(SR*0.05), 2500, 1200)*np.linspace(1,0,int(SR*0.05))*1.5, 0.17)
save('newPage', lowpass(s, 9000), 0.5)

# Drop: a soft, low "thock".
x = t(0.09)
s = np.sin(2*np.pi*(150+90*np.exp(-x/0.01))*x)*np.exp(-x/0.028)
s = place(s, rng.standard_normal(int(SR*0.003))*0.2, 0)
save('drop', s, 0.7)

# Template acquired: a bright ding with a sparkle on top.
s = np.zeros(int(SR*1.4))
place(s, bell(1568.0, 1.3, ((1,1),(2.0,0.3),(3.0,0.15),(5.4,0.05)), tau=0.55), 0)
place(s, bell(2349.3, 1.0, tau=0.4)*0.5, 0.07)
place(s, bell(3136.0, 0.6, tau=0.2)*0.25, 0.14)
save('acquire', s, 0.7)

# Reminder: a gentle two-note chime, E6 then B6, repeated softer.
s = np.zeros(int(SR*1.8))
for k, at in enumerate([0, 0.75]):
    g = 1 if k == 0 else 0.6
    place(s, bell(1318.5, 1.0, tau=0.45)*g, at)
    place(s, bell(1975.5, 1.0, tau=0.45)*0.85*g, at + 0.16)
save('reminder', lowpass(s, 7000), 0.8)

# Jot wakes: a tiny "mrrp" (a voiced chirp with a short trill and a pitch glide).
d = 0.34; x = t(d); n = len(x)
f0 = 480 + 260*np.sin(np.pi*np.clip(x/d,0,1))**1.3 - 60*(x/d)
phase = 2*np.pi*np.cumsum(f0)/SR
voice = np.zeros(n)
for h in range(1, 14):
    fh = f0*h
    # Formants near 750 and 1300 Hz, "mrr-ow".
    g = np.exp(-((fh-750)/260)**2) + 0.6*np.exp(-((fh-1300)/350)**2) + 0.15/h
    voice += g*np.sin(h*phase)
trill = 1 - 0.5*(x < 0.1)*(0.5+0.5*np.sin(2*np.pi*28*x))
amp = np.clip(x/0.03,0,1)*np.clip((d-x)/0.09,0,1)
save('wake', lowpass(voice*trill*amp, 4000), 0.5)
print('ok')
