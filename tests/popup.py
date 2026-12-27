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
    popup = popup.replace('sleep 10', ':')
    (root/'service.sh').write_text("""echo "$*" >> calls
case "$1" in
    summary) echo "Charge limit ON"; echo "Maximum charge 80%" ;;
    disable) [ ! -e fail ] ;;
    remove) echo "Service removed." ;;
    *) exit 2 ;;
esac
""")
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
    def check(keys, actions=(), error=False):
        for name in ['calls','dialogs']:
            (root/name).write_text('')
        (root/'answers').write_text('\n'.join(keys)+'\n')
        result = subprocess.run(['dash','-c',popup],cwd=root,timeout=5)
        assert result.returncode == int(error), keys
        assert (root/'calls').read_text().splitlines() == ['summary',*actions]
        assert not (root/'lock').exists()
        dialogs = (root/'dialogs').read_text()
        assert 'Charge limit ON\nMaximum charge 80% Uninstall Close' in dialogs
        return dialogs
    check('0')
    check('x', error=True)
    assert 'shared charge service' in check('10')
    check('1x', error=True)
    assert 'Service removed.' in check('11', ('disable','remove'))
    (root/'fail').touch()
    assert 'still installed' in check('11', ('disable',))
    print('PASS status, close, cancel, invalid replies, confirmed uninstall and failed disable')
