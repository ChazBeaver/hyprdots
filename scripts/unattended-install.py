#!/usr/bin/env python3
"""Run this repository's install stages without stdin or a controlling terminal."""
import argparse
import fcntl
import json
import os
import re
from pathlib import Path
import signal
import subprocess
import sys
import tempfile


NAME = re.compile(r'[a-z][a-z0-9-]*')


def names(values, parser, option):
    """Flatten repeated, comma-separated option values into validated names."""
    result = []
    for value in values or []:
        for name in value.split(','):
            if not NAME.fullmatch(name):
                parser.error(f'{option}: invalid name {name!r}')
            if name not in result:
                result.append(name)
    return result


def run_stage(repo, stage, env, log=None, quiet=False):
    if not quiet:
        print(f"==> {stage}", flush=True)
    if log:
        log.write(f"==> {stage}\n".encode())
    child = subprocess.Popen(
        ["bash", str(repo / "scripts/install-stage.sh"), stage], cwd=repo,
        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        start_new_session=True, env=env,
    )
    try:
        while True:
            block = child.stdout.read1(65536)
            if not block:
                break
            if log:
                log.write(block)
                log.flush()
            try:
                sys.stdout.buffer.write(block)
                sys.stdout.buffer.flush()
            except BrokenPipeError:
                pass
        result = child.wait()
        return result if result >= 0 else 128 - result
    except BaseException:
        try:
            os.killpg(child.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            child.wait(timeout=5)
        except subprocess.TimeoutExpired:
            os.killpg(child.pid, signal.SIGKILL)
            child.wait()
        raise
    finally:
        child.stdout.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--non-interactive', action='store_true', help='Run the unattended installation')
    parser.add_argument('--check', action='store_true', help='Read-only prerequisite check; no log files')
    parser.add_argument('--log-dir', type=Path, help='Parent directory for private per-run logs')
    parser.add_argument('--list', action='store_true', help='Print profiles and groups; changes nothing')
    parser.add_argument('--profile', help='Profile to install; starts a fresh selection')
    parser.add_argument('--with', dest='with_groups', action='append', metavar='GROUP',
                        help='Add a group to the selection (repeatable or comma-separated)')
    parser.add_argument('--without', dest='without_groups', action='append', metavar='GROUP',
                        help='Remove a group from the selection')
    parser.add_argument('--packages', choices=('install', 'check'),
                        help='install: use the package manager; check: only report missing programs')
    args = parser.parse_args()
    selection = {
        'profile': names([args.profile] if args.profile else [], parser, '--profile'),
        'with': names(args.with_groups, parser, '--with'),
        'without': names(args.without_groups, parser, '--without'),
    }
    both = [name for name in selection['with'] if name in selection['without']]
    if both:
        parser.error('--with and --without name the same group: ' + ', '.join(both))
    if args.list:
        if args.non_interactive or args.check or args.log_dir or any(selection.values()) or args.packages:
            parser.error('--list takes no other options')
    elif not args.non_interactive and not args.check:
        parser.error('specify --non-interactive, --check, or --list')
    if args.check and args.log_dir:
        parser.error('--check does not write logs')
    repo = Path(__file__).resolve().parents[1]
    name = (repo / 'scripts/install-name').read_text().strip()
    env = os.environ.copy()
    env.update(DOTFILES_NONINTERACTIVE='1', NONINTERACTIVE='1',
               GIT_TERMINAL_PROMPT='0', GCM_INTERACTIVE='Never',
               GIT_ASKPASS='/usr/bin/false', SSH_ASKPASS='/usr/bin/false',
               SSH_ASKPASS_REQUIRE='never', SUDO_ASKPASS='/usr/bin/false',
               GIT_SSH_COMMAND='ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=15')
    env.update(DOTFILES_INSTALL_PROFILE=''.join(selection['profile']),
               DOTFILES_INSTALL_WITH=' '.join(selection['with']),
               DOTFILES_INSTALL_WITHOUT=' '.join(selection['without']),
               DOTFILES_INSTALL_PACKAGES=args.packages or '')
    if args.list:
        return run_stage(repo, 'list', env, quiet=True)
    if args.check:
        return run_stage(repo, 'preflight', env)
    os.umask(0o077)
    state = Path(env.get('XDG_STATE_HOME', str(Path.home() / '.local/state'))) / name
    state.mkdir(parents=True, exist_ok=True)
    with (state / 'install.lock').open('a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print(f'{name}: another installer is running', file=sys.stderr)
            return 75
        logs = args.log_dir or state / 'install-logs'
        logs.mkdir(parents=True, exist_ok=True)
        run = Path(tempfile.mkdtemp(prefix='run-', dir=logs))
        print(f'Install log: {run / "output.log"}', flush=True)
        records = []
        result = 1
        stage = 'preflight'
        with (run / 'output.log').open('wb') as log:
            try:
                for stage in ('preflight', 'install', 'verify'):
                    result = run_stage(repo, stage, env, log)
                    records.append({'stage': stage, 'exit_code': result})
                    if result:
                        break
            except KeyboardInterrupt:
                result = 130
                records.append({'stage': stage, 'exit_code': result})
            except InterruptedError:
                result = 143
                records.append({'stage': stage, 'exit_code': result})
            except (OSError, ValueError) as error:
                result = 1
                records.append({'stage': stage, 'exit_code': result})
                message = f'Installer error during {stage}: {error}\n'
                log.write(message.encode())
                print(message, end='', file=sys.stderr)
            finally:
                (run / 'result.json').write_text(json.dumps({
                    'repository': name, 'exit_code': result, 'stages': records,
                    'request': dict(selection, profile=''.join(selection['profile']),
                                    packages=args.packages or ''),
                }, indent=2) + '\n')
        print(f'{name}: {"complete" if result == 0 else "incomplete"} (exit {result}); log: {run / "output.log"}')
        return result


def interrupted(_signum, _frame):
    raise InterruptedError('Installation interrupted')


if __name__ == '__main__':
    signal.signal(signal.SIGTERM, interrupted)
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except InterruptedError:
        sys.exit(143)
    except (OSError, ValueError) as error:
        print(f'Installer error: {error}', file=sys.stderr)
        sys.exit(1)
