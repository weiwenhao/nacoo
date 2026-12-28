# cmp.py a b [x0 y0 x1 y1] : how two pictures differ, over all and by a coarse grid
import sys; from PIL import Image; import numpy as np
a,b=[np.asarray(Image.open(p).convert('RGB')).astype(int) for p in sys.argv[1:3]]
if len(sys.argv)>6: x0,y0,x1,y1=map(int,sys.argv[3:7]); a=a[y0:y1,x0:x1]; b=b[y0:y1,x0:x1]
d=np.abs(a-b).max(2); print('size',a.shape[:2],'differ %.2f%%'%(100*(d>0).mean()),'>2 %.2f%%'%(100*(d>2).mean()),'>8 %.2f%%'%(100*(d>8).mean()),'>32 %.3f%%'%(100*(d>32).mean()),'max',d.max(),'mean %.3f'%d.mean())
if '-g' in sys.argv or len(sys.argv)<7:
    h,w=d.shape; n=10; m=16
    for i in range(n): print(' '.join('%3d'%d[i*h//n:(i+1)*h//n,j*w//m:(j+1)*w//m].max() for j in range(m)))
