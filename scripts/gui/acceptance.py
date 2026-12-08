#!/usr/bin/env python3
"""macOS 14+: grant the terminal Accessibility, Automation (System Events), and Screen Recording.
Build build/emdi.app first, then: python3 scripts/gui/acceptance.py
--live uses a real basic Claude Code session on the disposable fixture; --shots DIR saves PNGs.
Leave the test window unobscured. No clipboard or defaults writes by the driver.
"""
import argparse
import json
from pathlib import Path
import shutil
import subprocess as sp
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / 'docs/Signal atlas.md'
OLD = '| Bell cove | Pending | Copper clasp, dry |'
NEW = OLD.replace('Pending', 'Returned')
NOTE = '\nMargin note: lantern packed.\n'
PROMPT = 'Change Pending to Returned.'


def run(tmp, args):
    driver = tmp / 'driver'
    sp.run(['swiftc', '-parse-as-library', Path(__file__).with_name('MacDriver.swift'), '-o', driver], check=True)
    doc = tmp / FIXTURE.name
    shutil.copy(FIXTURE, doc)
    original = doc.read_bytes()
    expected = original.replace(OLD.encode(), NEW.encode())
    assert expected != original
    if args.live:
        opts = ['-commentAgent', 'claude', '-ClaudeExecutable', str(args.claude.absolute()), '-ClaudeExtraArguments', '()']
    else:
        # Bind the fake to this one disposable path, never a caller-provided document.
        fake = tmp / 'receipt'
        fake.write_text(f'''#!/usr/bin/python3 -I
import json, sys, time
from pathlib import Path
p = Path({str(doc)!r}); request = json.load(sys.stdin)
assert Path(request['path']).resolve() == p.resolve()
assert request['selection'] == 'Pending' and request['comment'] == {PROMPT!r}
if not p.with_suffix('.retry').exists():
    p.with_suffix('.retry').touch(); sys.exit('Recorder unavailable; please retry.')
p.with_suffix('.received').touch()
for _ in range(300):
    if p.with_suffix('.release').exists(): break
    time.sleep(.1)
else: sys.exit('GUI did not release receipt')
s = p.read_text(); assert s.count({OLD!r}) == 1
p.write_text(s.replace({OLD!r}, {NEW!r}))
print('Marked the returned recorder without changing the other two seals.')
''')
        fake.chmod(0o700)
        opts = ['-commentAgent', 'script', '-CommentScript', str(fake)]
    pid = sp.check_output([driver, 'launch', args.app.resolve(), doc, *opts, '-ApplePersistenceIgnoreState', 'YES', '-NSQuitAlwaysKeepsWindows', 'NO'], text=True).strip()

    def call(op, *params):
        return sp.check_output([driver, op, pid, *map(str, params)], text=True)

    def ax(cmd):
        sp.run(['osascript', '-e', f'tell application "System Events" to tell first process whose unix id is {int(pid)} to {cmd}'], check=True, stdout=sp.DEVNULL)

    def scroll(value):
        ax(f'set value of scroll bar 1 of scroll area 1 of group 1 of group 1 of window 1 to {value}')
        time.sleep(.3)

    def word(text, count=1, timeout=12):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            rows = json.loads(call('ocr'))
            hits = [r for r in rows if r['text'].rstrip('.…').casefold() == text.casefold()]
            if len(hits) >= count:
                return sorted(hits, key=lambda x: x['y'])[count-1]
            time.sleep(.18)
        raise RuntimeError(f'{text!r} missing. Fixture shows: ' + ' '.join(r['text'] for r in rows))

    def click(hit, n=1, dx=0):
        call('click', hit['x'] + dx, hit['y'], n)

    def shot(name):
        if args.shots:
            args.shots.mkdir(parents=True, exist_ok=True)
            call('shot', args.shots / f'{name}.png')

    def until(test, name, timeout=12):
        end = time.monotonic() + timeout
        while not test():
            if time.monotonic() >= end: raise RuntimeError('Timed out: ' + name)
            time.sleep(.1)

    try:
        time.sleep(1)
        ax('set frontmost to true')
        ax('set position of window 1 to {5, 65}')  # keep native popovers inside the capture
        call('size'); scroll(0); word('Observatory'); shot('viewer')
        scroll(1); word('Pending', 3); click(word('Pending', 2), 2)
        click(word('Comment')); action = word('Revise' if args.live else 'Send')
        click(action, dx=-110); ax(f'keystroke "{PROMPT}"'); word('Returned'); shot('composer')
        click(action)
        if not args.live:
            word('Copy'); click(word('retry')); word('Returned'); click(word('Send'))
            until(doc.with_suffix('.received').exists, 'fake received selection')
            scroll(0); word('Observatory'); doc.with_suffix('.release').touch()
        until(lambda: doc.read_bytes() == expected, 'only middle cell changed', 185 if args.live else 12)
        show = word('Show')
        if not args.live:
            word('Observatory')  # completion must not jump to the offscreen passage
            click(show)
        word('Compare'); shot('result'); click(word('Compare')); word('Before'); word('After'); shot('compare')
        with doc.open('ab') as f: f.write(NOTE.encode())
        word('lantern'); click(word('Undo'))
        until(lambda: doc.read_bytes() == original + NOTE.encode(), 'scoped undo preserved unrelated edit')
        print('PASS: selected middle duplicate, received edit, compared and undid without losing margin note.' + ('' if args.live else ' Scrolling away did not jump on completion.'))
    finally:
        call('quit')


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--live', action='store_true'); p.add_argument('--shots', type=Path)
    p.add_argument('--app', type=Path, default=ROOT/'build/emdi.app')
    p.add_argument('--claude', type=Path, default=Path.home()/'.local/bin/claude')
    with tempfile.TemporaryDirectory(prefix='emdi-gui-') as d:
        run(Path(d), p.parse_args())
