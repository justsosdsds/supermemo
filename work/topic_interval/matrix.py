# -*- coding: utf-8 -*-
"""Batch runner: several chain sets under ONE gui_lock hold.
Usage:  python matrix.py matrix_cfg.json
Config: {"sets":[{"name":..., "targets":{"7":1,...}, "rounds":N}, ...]}"""
import json
import os
import sys
import time
import traceback

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import driver  # noqa: E402
import rig  # noqa: E402
import gui  # noqa: E402


def main():
    with open(sys.argv[1], encoding='utf-8-sig') as fh:
        cfg = json.load(fh)
    fp0 = rig.fingerprint_systems()
    gui.lock('acquire', owner=rig.OWNER, purpose='topic interval matrix')
    results = {}
    try:
        for item in cfg['sets']:
            name = item['name']
            targets = {}
            for k, v in item['targets'].items():
                if isinstance(v, dict):
                    targets[int(k)] = v
                else:
                    targets[int(k)] = int(v)
            rounds = int(item['rounds'])
            print('\n===== SET %s targets=%r rounds=%d =====' % (name, targets, rounds))
            try:
                hist = driver.run_set(name, targets, rounds)
                results[name] = 'ok'
            except Exception as exc:
                print('[SET FAILED] %r' % (exc,))
                traceback.print_exc()
                results[name] = 'failed: %r' % (exc,)
            # close any stray sm19 from this set before the next
            rig.wait_no_foreign_sm19(timeout=30)
            time.sleep(1.0)
    finally:
        gui.lock('release', owner=rig.OWNER)
    fp1 = rig.fingerprint_systems()
    d = rig.diff_fingerprint(fp0, fp1)
    print('SYSTEMS CHANGED:', len(d))
    for x in d[:10]:
        print('  ', x)
    print('RESULTS', json.dumps(results, ensure_ascii=False))


if __name__ == '__main__':
    main()
