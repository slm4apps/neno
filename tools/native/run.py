import ctypes, hashlib, hmac, os, struct, time, sys
lib=ctypes.CDLL("./hash.dylib"); M=1<<20
def quiet_signals():
    """Trap and bad-memory signals end the process with _exit(signal number): no crash report, no popup. Stack overflow (SIGSEGV on the guard page) needs its own signal stack to run the handler."""
    libc = ctypes.CDLL(None)
    class Stack(ctypes.Structure): _fields_ = [("sp", ctypes.c_void_p), ("size", ctypes.c_size_t), ("flags", ctypes.c_int)]
    class Act(ctypes.Structure): _fields_ = [("handler", ctypes.c_void_p), ("mask", ctypes.c_uint32), ("flags", ctypes.c_int)]
    alt = ctypes.create_string_buffer(1 << 16); quiet_signals.keep = alt
    libc.sigaltstack(ctypes.byref(Stack(ctypes.cast(alt, ctypes.c_void_p), len(alt), 0)), None)
    act = Act(ctypes.cast(libc._exit, ctypes.c_void_p), 0, 1)      # 1 = SA_ONSTACK
    for sg in (4, 5, 6, 8, 10, 11, 12): libc.sigaction(sg, ctypes.byref(act), None)

quiet_signals()      # a trap ends the process with _exit(signal), no crash report
st=ctypes.create_string_buffer(M); fr=ctypes.create_string_buffer(M); mem=ctypes.create_string_buffer(64*M)
A=lambda b:(ctypes.addressof(b)+15)&~15
def call(name,*a):
    f=getattr(lib,"run_P"+name); f.restype=ctypes.c_uint64; f.argtypes=[ctypes.c_uint64]*4
    s=A(st); m=A(mem); n=s
    for v in a:
        if isinstance(v,int): ctypes.memmove(n,struct.pack("<QQ",1,v),16)
        else:
            ctypes.memmove(m,struct.pack("<Q",len(v))+v,8+len(v)); ctypes.memmove(n,struct.pack("<QQ",2,m),16); m+=(len(v)+23)&~15
        n+=16
    top=f(n,A(fr),m,A(mem)+63*M); tag,v=struct.unpack("<QQ",ctypes.string_at(s,16)); ln=struct.unpack("<Q",ctypes.string_at(v,8))[0]
    return ctypes.string_at(v+8,ln), top-A(mem)
bad=0
for n in list(range(0,140))+[1000,5000]:
    d=os.urandom(n); bad+= call("sha256_of",d)[0]!=hashlib.sha256(d).digest()
    k=os.urandom(n%100); bad+= call("hmac_sha256_of",k,d)[0]!=hmac.new(k,d,"sha256").digest()
print("sha256 and hmac, 284 random cases, wrong:",bad)
for r in (1,10,100,10000):
    pw,sa=b"correct horse",bytes(range(16)); t=time.time(); o,u=call("pk_pbkdf2",pw,sa,r); t=time.time()-t
    print(r,"rounds", "right" if o==hashlib.pbkdf2_hmac("sha256",pw,sa,r) else "WRONG", f"{t:.4f} s, memory in use after: {u} bytes")
