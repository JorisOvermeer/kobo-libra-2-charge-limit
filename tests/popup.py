"""Run the packaged NickelMenu popup with fake NickelDBus and charge service."""
from pathlib import Path
import subprocess, tarfile, tempfile

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    with tarfile.open('release/KoboRoot.tgz') as archive:
        popup = archive.extractfile('usr/local/libracharge2/popup.sh').read().decode()
    assert popup == Path('system/popup.sh').read_text()
    popup = popup.replace('PATH=/usr/bin', 'PATH=.:/usr/bin').replace(
        '/usr/local/libracharge2/service.sh', './service.sh').replace('/tmp/libracharge-v2/popup', 'lock')
    (root/'service.sh').write_text('echo "$*" >> calls\necho "Saved limit 80%"\n')
    cli = root/'qndb'
    cli.write_text("""#!/bin/sh
echo "$*" >> dialogs
[ "$1" = -t ] || exit 0
[ "$3 $4 $5" = "-s dlgConfirmResult -m" ] || exit 2
read answer < answers || exit 3
sed '1d' answers > next && mv next answers
echo "dlgConfirmResult $answer"
""")
    cli.chmod(0o755)
    def check(keys, action=None, error=False):
        for name in ['calls','dialogs']:
            (root/name).write_text('')
        (root/'answers').write_text('\n'.join(keys)+'\n')
        result = subprocess.run(['dash','-c',popup],cwd=root,timeout=5)
        assert result.returncode == int(error), keys
        assert (root/'calls').read_text().splitlines() == ['status']+([action] if action else [])
        assert not (root/'lock').exists()
        dialogs = (root/'dialogs').read_text()
        assert 'Saved limit 80% Options Close' in dialogs
        if action:
            assert 'dlgConfirmAccept Libra 2 Charge Saved limit 80% Close' in dialogs
    check('0')
    check('1011', 'activity')
    check('1010', 'resting')
    for route, action in [('11111','enable 70'), ('11110','enable 80'),
                          ('11101','enable 90'), ('11100','disable'),
                          ('110','once'), ('1001','report'), ('1000','remove')]:
        check(route+'1', action)
        check(route+'0')
        check(route+'x', error=True)
    print('PASS NickelMenu status, choices, confirmations, cancellation and unexpected replies')
