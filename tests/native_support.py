"""Portable optional stock-timing emulator observer helpers.
Extracted from this project's original observer; contains no game data.
"""
from pathlib import Path
import hashlib,json,statistics,struct,zlib,os,shutil
OBSERVER=Path(__file__).with_name('native_observer.lua')
MESEN=Path(shutil.which(os.environ.get('MESEN_BIN','Mesen')) or os.environ.get('MESEN_BIN','Mesen'))
if not MESEN.is_file():raise FileNotFoundError('Set MESEN_BIN to the Mesen executable, or put Mesen on PATH.')
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()if p.exists()else None
def save(p,v):p.parent.mkdir(parents=True,exist_ok=True);p.write_text(json.dumps(v,indent=2)+'\n')
def lua(v):
    if isinstance(v,str):return json.dumps(v)
    if isinstance(v,bool):return 'true'if v else'false'
    if isinstance(v,(int,float)):return str(v)
    if isinstance(v,list):return '{'+','.join(map(lua,v))+'}'
    return '{'+','.join('['+lua(k)+']='+lua(x)for k,x in v.items())+'}'
def png(path,raw):
    def chunk(kind,data):return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data)&0xffffffff)
    body=b''.join(b'\0'+raw[y*768:(y+1)*768]for y in range(240))
    path.write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',256,240,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(body))+chunk(b'IEND',b''))
def distribution(values):return {'count':len(values),'min':min(values),'median':statistics.median(values),'mean':statistics.mean(values),'max':max(values)}if values else{'count':0}
