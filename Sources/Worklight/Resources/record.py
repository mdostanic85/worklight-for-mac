"""Writes the app's own block ("mac-app") in finished.json, the same way finished.py does it, and touches no other block.

  python3 -I record.py <folder> add '<json entry>'
  python3 -I record.py <folder> remove <card id>
"""
import fcntl, json, os, shutil, sys

folder, cmd, value = sys.argv[1:4]
store, backup = os.path.join(folder, 'finished.json'), os.path.join(folder, 'finished.backup.json')
# Two cards can be finished at almost the same time. Each run waits here for the one before it, so no entry is lost and the file never breaks.
lock = os.open(folder, os.O_RDONLY)
fcntl.flock(lock, fcntl.LOCK_EX)
data = json.load(open(store, encoding='utf-8')) if os.path.exists(store) else {}
block = data.get('mac-app', [])
if cmd == 'add':
    entry = json.loads(value)
    block = [d for d in block if d['task'] != entry['task']] + [entry]
elif cmd == 'remove':
    block = [d for d in block if d['task'] != value]
else:
    sys.exit('add or remove')
data['mac-app'] = block
if os.path.exists(store):
    shutil.copyfile(store, backup)
tmp = store + '.app.tmp'
with open(tmp, 'w', encoding='utf-8') as f:
    json.dump(data, f, ensure_ascii=False, indent=1)
os.replace(tmp, store)
