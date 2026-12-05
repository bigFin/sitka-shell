"""Read the installed Antigravity CLI's internal /usage report, never an agent turn."""
import datetime as dt
import json
import os
from pathlib import Path
import re
import select
import signal
import subprocess
import sys
import time


def run(fd, args, env, seconds, limit):
    # Pin both invocations to the same executable, even during an external update.
    p = subprocess.Popen([f'/proc/self/fd/{fd}', *args], pass_fds=(fd,), cwd='/', env=env,
                         stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    deadline = time.monotonic() + seconds
    assert p.stdout is not None
    output = bytearray()
    try:
        while len(output) <= limit:
            left = deadline - time.monotonic()
            if left <= 0 or not select.select([p.stdout], [], [], left)[0]:
                break
            part = os.read(p.stdout.fileno(), min(65536, limit + 1 - len(output)))
            if not part:
                if p.wait(timeout=max(0, deadline-time.monotonic())) == 0:
                    return bytes(output)
                break
            output.extend(part)
        raise ValueError('unavailable')
    finally:
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        p.wait()
        p.stdout.close()


def label(value):
    # Only model-group/window labels, never descriptions, identity, markup or terminal controls.
    return value if isinstance(value, str) and re.fullmatch(r'[\w .()+/–-]{1,80}', value) else ''


def quotas(d):
    if (d.get('status') != 'SUCCESS' or d.get('num_turns') != 0 or d['usage'].get('total_tokens') != 0
            or d['command'].get('name') != 'usage'):
        raise ValueError('not a zero-turn usage report')
    rows = []
    for group in d['command']['data']['groups']:
        if group.get('disabled'):
            continue
        name = label(group.get('name'))
        for b in group['buckets']:
            if b.get('disabled') or not name or not label(b.get('id')):
                continue
            window = label(b.get('window')) or 'window unspecified'
            try:
                stamp = dt.datetime.fromisoformat(b['reset_time'].replace('Z', '+00:00'))
                reset = int(stamp.timestamp() * 1000) if stamp.tzinfo else None
            except (ValueError, TypeError, KeyError, AttributeError, OverflowError):
                reset = None
            fraction = b.get('remaining_fraction')
            known = type(fraction) in (float, int) and 0 <= fraction <= 1 and reset is not None and reset > 0
            rows.append(dict(id='antigravity-' + b['id'], provider='antigravity',
                             name=f'Antigravity · {name} · {window}', group=name, window=window, plan='',
                             usedPercent=100 - fraction * 100 if known else None, resetsAt=reset, resetText=''))
    if not rows:
        raise ValueError('no reported buckets')
    return rows


def main():
    data = Path(os.environ.get('XDG_DATA_HOME') or Path.home()/'.local/share')
    cli = Path(os.environ.get('ANTIGRAVITY_CLI_HOME') or data/'antigravity-cli')/'agy'
    # Do not invoke PATH launchers: some source provider secrets or install a missing CLI.
    # In particular, never inherit an API key or start a browser for sign-in.
    env = {k: os.environ[k] for k in ('HOME', 'USER', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_RUNTIME_DIR',
           'DBUS_SESSION_BUS_ADDRESS', 'LANG', 'SSL_CERT_FILE', 'SSL_CERT_DIR') if k in os.environ}
    env.update(PATH='/nonexistent', BROWSER='/nonexistent', AGY_CLI_DISABLE_AUTO_UPDATE='true')
    try:
        with cli.open('rb') as binary:
            version = run(binary.fileno(), ['--version'], env, 4, 128).strip()
            if not re.fullmatch(rb'\d+\.\d+\.\d+', version) or tuple(map(int, version.split(b'.'))) < (1, 1, 11):
                return 3  # Older versions can send unknown slash commands to the model.
            report = run(binary.fileno(), ['-p', '/usage', '--output-format', 'json', '--log-file', '/dev/null'], env, 25, 1024*1024)
            print(json.dumps(quotas(json.loads(report)), allow_nan=False))
    except FileNotFoundError:
        return 2
    except (OSError, ValueError, KeyError, TypeError, AttributeError, OverflowError, RecursionError, subprocess.SubprocessError):
        return 4
    return 0


if __name__ == '__main__':
    sys.exit(main())
