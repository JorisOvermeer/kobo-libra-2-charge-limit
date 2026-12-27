"""Non-device integration tests. Redirect ALL Kobo paths to a temporary tree."""
from pathlib import Path
import tempfile, os, signal, subprocess as sp, time, shutil
os.chdir(Path(__file__).resolve().parents[1])
service=Path('system/service.sh')
sp.run(['dash','-n',service],check=True)
import tarfile, re
with tempfile.TemporaryDirectory() as td:
    t=Path(td)
    def write(p,v):
        p.parent.mkdir(parents=True,exist_ok=True)
        p.write_text(str(v)+'\n')
    def val(p):
        try:return p.read_text().strip()
        except FileNotFoundError:return ''
    def wait(fn):
        for _ in range(160):
            if fn():return
            time.sleep(.05)
        raise AssertionError((val(r/'events'),val(r/'view'),val(r/'pid')))
    with tarfile.open('release/KoboRoot.tgz') as arc:
        arc.extractall(t,filter='data')
    d=t/'usr/local/libracharge2'
    script=d/'service.sh'
    assert script.read_bytes()==service.read_bytes()
    s=script.read_text()
    for path in ['/usr/bin/qndb','/sys/','/mnt/','/usr/local/','/etc/udev/','/tmp/libracharge-v2']:
        s=s.replace(path,td+path)
    s=s.replace('command -v setsid','command -v sh').replace('setsid sh "$SELF"', 'sh "$SELF"')
    for sec in (15,5,3,2):s=s.replace('sleep '+str(sec)+'\n','sleep 0.3\n')
    s=s.replace('sleep 3;', 'sleep 0.6;')
    clock=t/'clock'
    write(clock,'100.00 0')
    s=s.replace('/proc/uptime',str(clock))
    script.write_text(s)
    r=t/'tmp/libracharge-v2'
    def run(*args):
        return sp.check_output(['dash',script,*args],text=True,timeout=10)
    p=t/'sys/class/power_supply'
    b=p/'battery'; switch=b/'charging'
    mod=t/'mnt/onboard/.kobo/version'
    chip=t/'sys/bus/i2c/devices/0-0032/name'
    usb=p/'usb/online'
    def model(code):write(mod,'N418dummy,4.1.15,4.38.23852,4.1.15,4.1.15,00000000-0000-0000-0000-000000000'+code)
    model('388')
    for f,v in [(chip,'bd71828'),(b/'type','Battery'),(b/'capacity',80),(b/'voltage_now',4100000),(b/'status','Charging'),(switch,1),(usb,1),(usb.parent/'type','USB'),(p/'charger/type','Battery')]:write(f,v)
    assert 'Result: ready' in run('probe')
    assert 'Saved' in run('report') and 'N418' not in val(t/'mnt/onboard/LibraCharge-report.txt') and val(switch)=='1'
    model('390')
    assert 'No change' in run('enable','80') and not (r/'run').exists()
    model('388')
    for f,bad,good in [(chip,'unknown','bd71828'),(b/'capacity','101','80'),(b/'capacity','n/a','80'),(b/'voltage_now',0,4100000),(usb,0,1)]:
        write(f,bad);assert 'Result: ready' not in run('probe');write(f,good)
    write(chip,'ricoh619')
    b.rename(p/'mc13892_bat')
    assert 'Battery: mc13892_bat' in run('probe') and 'No supported' in run('probe')
    write(p/'mc13892_bat/charge_behaviour','[auto] inhibit-charge')
    assert 'Result: ready' in run('probe')
    (p/'mc13892_bat/charge_behaviour').unlink()
    (p/'mc13892_bat').rename(b);write(chip,'bd71828')
    print('PASS identity, report, ambiguous charger, invalid measurements, both PMIC detection paths',flush=True)
    def check():write(r/'check',1)
    def advance(sec):
        write(clock,f"{sec:.2f} 0")
        check()
        wait(lambda:val(r/'view').splitlines()[-1:]==[str(int(sec*10))])
    def off():wait(lambda:val(switch)=='0')
    def clean():wait(lambda:not (r/'run').exists() and val(switch)=='1')
    def held():
        write(b/'capacity',80);write(b/'status','Not charging');write(usb,1)
        run('enable','80');off()
    def unplug():
        write(usb,0);write(b/'status','Discharging');run('event');clean()
    def plug():
        write(usb,1);write(b/'status','Not charging');run('event');off()
    nm=t/'mnt/onboard/.adds/nm/libracharge'
    cfg=d/'limit'
    try:
        assert 'No charging activity' in run('activity')
        write(nm,'custom')
        run('setup');assert val(nm)=='custom'
        nm.write_bytes((d/'menu11').read_bytes())
        run('setup');assert val(nm)==val(d/'menu_status')
        nm.write_bytes((d/'menu22').read_bytes())
        cli=t/'usr/bin/qndb'
        write(cli,'#!/bin/sh')
        cli.chmod(0o755)
        marker=t/'mnt/onboard/.adds/nickeldbus'
        write(marker,'installed')
        run('setup');assert val(nm)==val(d/'menu')
        assert val(nm).count('menu_item')==1
        marker.unlink()
        run('boot');wait(lambda:val(nm)==val(d/'menu_status'))
        assert 'Charge limit OFF\nMaximum charge 100%' in run('summary')
        assert 'Limit OFF' in run('status') and not (r/'run').exists()
        unplug()
        assert 'Unplugged' in run('enable','80')
        assert 'Charge limit ON\nMaximum charge 80%\nUnplugged' in run('summary')
        assert val(cfg)=='80' and not (r/'run').exists()
        assert 'Connect' in run('once')
        print('PASS boot defaults, menu migration, idle unplugged',flush=True)
        ac=p/'ac/online'
        write(ac.parent/'type','Mains')
        write(b/'capacity',89);write(b/'status','Discharging');write(b/'current_now',-20000)
        write(ac,1);write(usb,1);run('event')
        wait(lambda:'Waiting for' in val(r/'view'))
        assert val(switch)=='1' and not (r/'failed').exists()
        time.sleep(1)
        assert val(switch)=='1' and 'not yet' in run('status')
        write(b/'capacity',90);write(b/'current_now',1017500);write(b/'status','Charging')
        # No additional power event. The service must recover on its own.
        off()
        wait(lambda:"10-second" in val(r/"view"))
        write(b/'status','Discharging');write(b/'current_now',-8000)
        advance(111);wait(lambda:'supplying power' in val(r/'view'))
        assert val(switch)=='0' and 'Charging stopped' in run('status')
        write(ac,0);unplug()
        (b/'current_now').unlink()
        print('PASS 89% plug-in race, delayed Charging at 90%, held Discharging, unplug',flush=True)
        write(b/'capacity',80);write(b/'current_now',1573240);write(b/'status','Charging')
        write(usb,1);run('event');off()
        wait(lambda:'10-second' in val(r/'view'))
        write(b/'current_now',1542530);advance(113)
        write(b/'current_now',1480);write(b/'status','Not charging');advance(116)
        advance(120.9)
        assert not any(x in val(r/'events') for x in ('Charging may continue','Charging stopped at 80%'))
        advance(122)
        assert 'Charging stopped at 80%' in val(r/'events') and '1 of 6' in run('status')
        advance(123);assert '1 of 6' in run('status')
        for ts in [134,146,158,170]:advance(ts)
        assert '5 of 6' in run('status')
        write(b/'current_now',-5100);advance(182)
        assert 'supplying power' in run('status')
        write(b/'current_now','bad');advance(194)
        assert 'No current' in run('status')
        write(b/'current_now',-1480);advance(206);advance(270)
        assert '1 of 6' in run('status')
        for ts in [282,294,306,318,330]:advance(ts)
        assert 'appears to be resting' in run('status') and run('resting').count('-1480 uA')==6
        write(b/'current_now',-9000);advance(342)
        assert 'supplying power' in run('status') and '-1480 uA' not in run('resting')
        unplug();(b/'current_now').unlink()
        print('PASS 10s stabilization, actual log replay, spacing, six readings, discharge, invalid data, gap and reset',flush=True)
        write(b/'capacity',79)
        alarm=t/'sys/class/rtc/rtc0/wakealarm'
        write(alarm,'123456')
        write(usb,1);write(b/'status','Charging')
        run('event');wait(lambda:'Monitoring' in val(r/'view'))
        assert 'Limit ON' in run('status') and val(alarm)=='123456'
        write(alarm,'');check();wait(lambda:val(alarm)=='+60')
        write(b/'capacity',80);write(b/'status','Not charging');check();off()
        write(b/'capacity',76);check();wait(lambda:'Paused\n76' in val(r/'view'))
        assert val(switch)=='0' and 'resume at 75%' in run('status')
        write(b/'capacity',75);check();wait(lambda:val(switch)=='1')
        write(b/'capacity',80);check();off()
        run('once');wait(lambda:val(switch)=='1')
        assert 'temporarily OFF\nMaximum charge 100% this time\nSaved limit 80%' in run('summary')
        assert '100% allowed' in run('status') and val(cfg)=='80'
        unplug();plug()
        assert not (r/'override').exists()
        unplug();shutil.rmtree(r)
        write(usb,1);write(b/'status','Not charging');run('boot');off()
        assert 'Turn off' in run('remove') and script.exists()
        run('disable');clean();assert 'Limit OFF' in run('status')
        run('event');assert not (r/'run').exists()
        print('PASS alarms, cutoff, resume, one-time override, replug, restart, disable',flush=True)
        held();write(b/'capacity','');check();clean()
        held();write(b/'current_now',100000);wait(lambda:'10-second' in val(r/'view'))
        advance(353);wait(lambda:'may continue' in val(r/'view'));advance(355)
        assert val(switch)=='0'
        write(clock,'366.00 0');check();clean()
        (b/'current_now').unlink()
        held();os.kill(int(val(r/'pid')),signal.SIGKILL);clean()
        held();os.kill(int(val(r/'watch')),signal.SIGKILL);clean()
        print('PASS invalid readings, abnormal current, both process crashes',flush=True)
        run('disable')
        assert run('activity').splitlines()==val(r/'events').splitlines()[-6:]
        write(chip,'ricoh619')
        behavior=b/'charge_behaviour'
        write(behavior,'[auto] inhibit-charge')
        write(b/'capacity',80);write(b/'status','Not charging')
        run('enable','80');wait(lambda:val(behavior)=='inhibit-charge')
        run('disable');clean();assert val(behavior)=='auto'
        assert 'removed' in run('remove') and not script.exists() and not nm.exists()
        assert not (t/'etc/udev/rules.d/99-libracharge2.rules').exists()
        print('PASS standard charge_behaviour and removal',flush=True)
    finally:
        if (r/'pid').exists():write(r/'stop',1);time.sleep(1)
