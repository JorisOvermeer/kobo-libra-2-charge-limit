from pathlib import Path
import gzip, io, tarfile, zipfile, hashlib, os
os.chdir(Path(__file__).parent)
out=Path('release')
out.mkdir(exist_ok=True)
files={ 'etc/udev/rules.d/99-libracharge2.rules':Path('system/99-libracharge2.rules')}
for name in ['menu','menu10','menu11','menu22','menu_status','popup.sh','service.sh']:
    files['usr/local/libracharge2/'+name]=Path('system')/name
archive=out/'KoboRoot.tgz'
with archive.open('wb') as f,gzip.GzipFile(fileobj=f,filename='',mode='wb',mtime=0) as g,tarfile.open(fileobj=g,mode='w',format=tarfile.USTAR_FORMAT) as tar:
    for dest,path in files.items():
        data=path.read_bytes()
        info=tarfile.TarInfo(dest)
        info.mode=0o755 if dest.endswith('.sh') else 0o644
        info.size=len(data)
        info.uid=info.gid=0
        info.uname=info.gname='root'
        info.mtime=1798070400
        tar.addfile(info,io.BytesIO(data))
with tarfile.open(archive) as tar:
    assert tar.getnames()==list(files)
    for info in tar:
        assert info.isfile() and info.uid==info.gid==0
        assert tar.extractfile(info).read()==files[info.name].read_bytes()
        assert bool(info.mode&0o111)==info.name.endswith('.sh')
plugin=out/'libracharge.koplugin.zip'
with zipfile.ZipFile(plugin,'w') as z:
    for name in ['libracharge.koplugin/main.lua','libracharge.koplugin/_meta.lua']:
        zi=zipfile.ZipInfo(name)
        zi.external_attr=0o100644<<16
        z.writestr(zi,Path(name).read_bytes(),compress_type=zipfile.ZIP_DEFLATED)
with zipfile.ZipFile(plugin) as z:
    assert z.testzip() is None
    for name in z.namelist(): assert z.read(name)==Path(name).read_bytes()
(out/'SHA256SUMS').write_text(''.join(hashlib.sha256(p.read_bytes()).hexdigest()+'  '+p.name+'\n' for p in (archive,plugin)))
