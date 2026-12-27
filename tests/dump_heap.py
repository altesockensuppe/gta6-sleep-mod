# Read-only heap snapshot of the running game: opens /proc/PID/mem with O_RDONLY, writes the snapshot to stdout.
import os,re,struct,subprocess,sys
pid=int(subprocess.check_output(['pgrep','-x','main']).split()[0])
fd=os.open(f'/proc/{pid}/mem',os.O_RDONLY)
log=open(os.path.expanduser('~/VODKA/v0.9.2/vodka/vise.log'),errors='replace').read()
IMG=int(re.findall(r"matched target image: .*? base=0x([0-9A-Fa-f]+)",log)[-1],16)
def rd(a,n):
    try:
        b=os.pread(fd,n,a); return b if len(b)==n else None
    except OSError: return None
g=rd(IMG+0xABCE000,0x1000); base=struct.unpack_from('<Q',g,0x178)[0]; old=struct.unpack_from('<Q',g,0x1E8)[0]
out=sys.stdout.buffer
def seg(a,b): out.write(struct.pack('<QQ',a,len(b))); out.write(b)
out.write(struct.pack('<Q',IMG)); seg(IMG+0xABCE000,g); seg(IMG+0xABC4000,rd(IMG+0xABC4000,0x1000))
miss=0
for a in range(old,old+0x1000000,0x1000):
    b=rd(a,0x1000)
    if b is None: miss+=1; continue
    seg(a,b)
print('img',hex(IMG),'young',hex(base),'old',hex(old),'missing pages',miss,file=sys.stderr)
