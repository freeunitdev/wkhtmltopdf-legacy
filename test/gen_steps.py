#!/usr/bin/env python3
"""This script extracts the run steps of the official workflow into shell scripts
for the local replay.

Each script contains the step text as is. Only the matrix version is different.
Thus test/local.sh runs the same commands as GitHub. A step that the replay cannot
mirror (a condition, a working directory, or an expression) stops the replay.
"""
import pathlib
import re
import sys

import yaml

NOT_MIRRORED = ('continue-on-error', 'env', 'if', 'shell', 'working-directory')


def main():
    workflow, out_dir, version = sys.argv[1:4]
    with open(workflow) as f:
        job = yaml.safe_load(f)['jobs']['linux']
    for key in ('defaults', 'env'):
        if job.get(key):
            sys.exit(f'the job sets {key}. The local replay cannot mirror it')
    out = pathlib.Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    for old in out.glob('*.sh'):
        old.unlink()
    count = 0
    for index, step in enumerate(job['steps'], 1):
        if 'run' not in step:
            continue
        name = step.get('name', f'step {index}')
        not_mirrored = [key for key in NOT_MIRRORED if key in step]
        if not_mirrored:
            sys.exit(f'the local replay cannot mirror "{name}": {", ".join(not_mirrored)}')
        body = step['run'].replace('${{ matrix.ubuntu }}', version)
        if '${{' in body:
            sys.exit(f'the local replay cannot fill in an expression of "{name}"')
        slug = re.sub(r'[^a-z0-9]+', '-', name.lower()).strip('-')
        (out / f'{index:02d}-{slug}.sh').write_text(body)
        count += 1
    print(f'{count} steps extracted from {workflow}')


if __name__ == '__main__':
    main()
