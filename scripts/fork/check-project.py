#!/usr/bin/env python3
"""Exercise the approved optional project setup in a disposable Git repository."""

import errno
import fcntl
import os
import pty
import select
import signal
import struct
import subprocess
import sys
import termios
import time
from pathlib import Path

launcher, root, version = sys.argv[1:]
root = Path(root)
project = root / 'project'
project.mkdir(parents=True)
env = os.environ.copy()
env.update({
    'GIT_AUTHOR_NAME': 'OpenSpec test', 'GIT_AUTHOR_EMAIL': 'test@example.invalid',
    'GIT_COMMITTER_NAME': 'OpenSpec test', 'GIT_COMMITTER_EMAIL': 'test@example.invalid',
    'GIT_CONFIG_NOSYSTEM': '1', 'GIT_CONFIG_GLOBAL': str(root / 'gitconfig'),
    'TERM': 'xterm',
})
# The CLI suppresses interactive prompts when it detects a CI environment.
env.pop('CI', None)
for name in tuple(env):
    if name.startswith('GITHUB_'):
        env.pop(name)


def command(args, cwd=project):
    result = subprocess.run(args, cwd=cwd, env=env, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, timeout=30)
    if result.returncode:
        raise RuntimeError(f'{args[0]} exited {result.returncode}:\n{result.stdout[-8000:]}')
    return result.stdout


def interactive(args, kind, cwd):
    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack('HHHH', 24, 80, 0, 0))
    process = subprocess.Popen(args, cwd=cwd, env=env, stdin=slave, stdout=slave,
                               stderr=slave, start_new_session=True, close_fds=True)
    os.close(slave)
    deadline = time.monotonic() + 45
    pending = bytearray()
    transcript = bytearray()
    stage = 0
    try:
        while process.poll() is None and time.monotonic() < deadline:
            ready, _, _ = select.select([master], [], [], min(.2, max(0, deadline - time.monotonic())))
            if not ready:
                continue
            try:
                chunk = os.read(master, 16384)
            except OSError as exc:
                if exc.errno != errno.EIO:
                    raise
                break
            if not chunk:
                break
            transcript.extend(chunk)
            del transcript[:-32768]
            pending.extend(chunk)
            del pending[:-8192]
            if kind == 'init' and stage == 0 and b'Press Enter to select tools' in pending:
                os.write(master, b'\r')
                stage = 1
                pending.clear()
            elif kind == 'init' and stage == 1 and b'Select tools to set up' in pending:
                os.write(master, b'\r')
                stage = 2
                pending.clear()
            elif kind == 'profile' and stage == 0 and b'What do you want to configure?' in pending:
                os.write(master, b'\r')
                stage = 1
                pending.clear()
            elif kind == 'profile' and stage == 1 and b'Select workflows to make available:' in pending:
                os.write(master, b'\x1b[B' * 11 + b' \r')
                stage = 2
                pending.clear()
        try:
            status = process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            status = process.wait(timeout=5)
        if status != 0 or stage != 2:
            raise RuntimeError(f'{kind} did not complete (exit={status}, stage={stage}):\n'
                               + transcript.decode('utf-8', 'replace')[-8000:])
    finally:
        if process.poll() is None:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait(timeout=5)
        os.close(master)


command(['git', 'init', '-b', 'main'])
(project / 'keep.txt').write_text('existing project file\n')
agent_sentinel = Path(env['HOME']) / '.codex' / 'unrelated.txt'
agent_sentinel.parent.mkdir(parents=True, exist_ok=True)
agent_sentinel.write_text('existing agent file\n')
(project / 'scope.txt').write_text('baseline\n')
command(['git', 'add', 'scope.txt'])
command(['git', '-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=', 'commit', '-m', 'baseline'])
command(['git', 'switch', '-c', 'feature'])
(project / 'scope.txt').write_text('baseline\nbranch change\n')
command(['git', 'add', 'scope.txt'])
command(['git', '-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=', 'commit', '-m', 'branch change'])
(project / 'scope.txt').write_text('baseline\nbranch change\nworking tree change\n')
interactive([launcher, 'config', 'profile'], 'profile', root)
interactive([launcher, 'init', '--scope', 'project', '--profile', 'custom', '--no-animation',
             '--no-copilot-cloud'], 'init', project)
skill = project / '.agents/skills/openspec-verify-scope/SKILL.md'
if not skill.is_file():
    raise RuntimeError('Selecting verify-scope did not generate the project skill')
child = command([launcher, 'with', '/bin/sh', '-c', 'command -v openspec; openspec --version'])
if '/private/openspec' not in child or child.splitlines()[-1] != version:
    raise RuntimeError('The child session did not resolve the pinned fork launcher')
if (project / 'keep.txt').read_text() != 'existing project file\n' or agent_sentinel.read_text() != 'existing agent file\n':
    raise RuntimeError('Project setup changed an unrelated existing file')
before = command(['git', 'status', '--porcelain'])
working = command(['git', 'diff', '--', 'scope.txt'])
branch = command(['git', 'diff', 'main...HEAD', '--', 'scope.txt'])
if 'working tree change' not in working or 'branch change' not in branch:
    raise RuntimeError('The working-tree or branch diff did not show its fixture')
if command(['git', 'status', '--porcelain']) != before:
    raise RuntimeError('Diff inspection changed the repository')
interactive([launcher, 'config', 'profile'], 'profile', root)
preview = command([launcher, 'update', '--dry-run', '--json'])
if 'verify-scope' not in preview:
    raise RuntimeError('The opt-out preview did not name the selected skill')
command([launcher, 'update'])
if skill.exists():
    raise RuntimeError('The explicit opt-out update did not remove the skill')
print('Disposable project: opt-in, child shell, both diff baselines, opt-out preview and update passed.')
