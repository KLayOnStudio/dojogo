import numpy as np, csv
def load(path):
    rows=[r for r in csv.reader(l for l in open(path) if not l.startswith('#'))]
    h=rows[0]; out={}
    for role in ('tsuba','tsuka'):
        d=[r for r in rows[1:] if r[0]==role]
        if not d: continue
        a=np.array([[int(x) for x in r[1:9]] for r in d],dtype=np.float64)
        t=a[:,0]; arr=a[:,1]
        o=np.argsort(t,kind='stable'); a=a[o]
        out[role]=dict(t=a[:,0],arr=a[:,1],g=a[:,2:5]/16.4,acc=a[:,5:8]/2048.0)
    return out
