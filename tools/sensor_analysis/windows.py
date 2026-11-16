# Two-sensor clock alignment check on a raw sensor CSV (firmware/test_data).
# Usage: /usr/local/bin/python3 tools/sensor_analysis/windows.py <recording.csv>
# Prints delivery, a rigid-mount check, and per-window cross-correlation offsets
# (|w| magnitude and 3-axis), with a line fit: offset, drift (ppm), scatter.
import sys; import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from load import load
D=load(sys.argv[1]); A=D['tsuba']; K=D['tsuka']
for role,s in D.items():
    t=s['t']; dt=np.diff(t); dur=(t[-1]-t[0])/1e6
    print(f"{role}: {len(t)} samples, {dur:.1f}s, {(len(t)-1)/dur:.1f}/s, pauses>50ms {np.round(dt[dt>50e3]/1e3).astype(int).tolist()}, max|w| {np.linalg.norm(s['g'],axis=1).max():.0f} dps")
lat=lambda s: np.percentile(s['arr']/1e3-s['t'],0.5)
pa=A['t']+lat(A); pk=K['t']+lat(K)
gK_at=lambda t: np.c_[[np.interp(t,pk,K['g'][:,i]) for i in range(3)]].T
def kabsch(P,Q):
    U,S,Vt=np.linalg.svd(P.T@Q); d=np.sign(np.linalg.det(Vt.T@U.T)); return Vt.T@np.diag([1,1,d])@U.T
best=None
for L in np.arange(-100e3,100e3,250):
    g=gK_at(pa+L); R=kabsch(A['g'],g); e=np.sqrt(((g-A['g']@R.T)**2).sum(1).mean())
    if best is None or e<best[0]: best=(e,L,R)
e,L0,R=best; wA=np.linalg.norm(A['g'],axis=1)
print(f"rigid: residual {100*e/np.sqrt((A['g']**2).sum(1).mean()):.0f}%")
def refine(sc,lags,step):
    i=sc.argmax(); d=0
    if 0<i<len(sc)-1:
        a,b,c=sc[i-1],sc[i],sc[i+1]; den=a-2*b+c; d=0.5*(a-c)/den if den else 0
    return lags[i]+d*step, sc[i]
for kind in ('mag','vec'):
  for win in (0.6e6,1.5e6):
    out=[]; start=pa[0]
    while start+win<pa[-1]:
        m=(pa>=start)&(pa<start+win); start+=win/2
        if m.sum()<40: continue
        y0=wA[m]
        if y0.std()<40: continue
        t=pa[m]; lags=L0+np.arange(-20e3,20e3+50,50.0); sc=[]
        if kind=='mag':
            y=(y0-y0.mean())/y0.std()
            for L in lags:
                yy=np.linalg.norm(gK_at(t+L),axis=1); yy=(yy-yy.mean())/(yy.std()+1e-9); sc.append(np.mean(y*yy))
        else:
            y=A['g'][m]@R.T; y=y-y.mean(0)
            for L in lags:
                yy=gK_at(t+L); yy=yy-yy.mean(0); sc.append((y*yy).sum()/np.sqrt((y*y).sum()*(yy*yy).sum()))
        lag,s=refine(np.array(sc),lags,50.0)
        if s>0.97: out.append(((t.mean()-pa[0])/1e6,lag/1e3,s,y0.max()))
    r=np.array(out)
    p=np.polyfit(r[:,0],r[:,1],1); res=r[:,1]-np.polyval(p,r[:,0])
    print(f"[{kind} {win/1e6:.1f}s] n={len(r)} offset {p[1]:+.2f}ms drift {p[0]*1e3:+.0f} ppm scatter std {res.std()*1e3:.0f}us max {np.abs(res).max()*1e3:.0f}us")
