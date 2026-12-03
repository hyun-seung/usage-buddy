#!/usr/bin/python3
"""Synthetic RPC peer. Never reads real credentials or accesses the network."""
import json, os, sys, time, base64, atexit, signal, fcntl
from pathlib import Path
home=Path(os.environ['CODEX_HOME'])
scenario=(home/'scenario').read_text().strip()
auth=json.loads((home/'auth.json').read_text())
workspace=auth['tokens']['account_id']
claim=auth['tokens']['id_token'].split('.')[1]
email=json.loads(base64.urlsafe_b64decode(claim+'='*(-len(claim)%4))).get('email')
metrics=(home/'metrics-path')
def measure(enter):
 if not metrics.exists():return
 with open(metrics.read_text().strip(),'a+') as handle:
  fcntl.flock(handle,fcntl.LOCK_EX);handle.seek(0)
  state=json.loads(handle.read() or '{"active":[],"max":0}')
  pid=os.getpid()
  if enter:state['active'].append(pid)
  else:state['active']=[p for p in state['active'] if p!=pid]
  state['max']=max(state['max'],len(state['active']))
  handle.seek(0);handle.truncate();json.dump(state,handle);handle.flush()
measure(True)
atexit.register(lambda:measure(False))
signal.signal(signal.SIGTERM,lambda *_:sys.exit(0))
def emit(value):
 line=json.dumps(value)+'\n'
 cut=len(line)//2
 sys.stdout.write(line[:cut]);sys.stdout.flush()
 sys.stdout.write(line[cut:]);sys.stdout.flush()
for line in sys.stdin:
 request=json.loads(line)
 if 'id' not in request:continue
 rid=request['id'];method=request['method']
 if scenario=='timeout':time.sleep(3);continue
 if scenario=='broken':sys.stdout.write('not-json\n');sys.stdout.flush();continue
 if method=='initialize':
  if metrics.exists():time.sleep(.12)
  emit({'method':'example/notification','params':{}})
  emit({'id':rid,'result':{}})
 elif method=='account/read':
  emit({'id':rid,'result':{'account':{'type':'chatgpt','email':email,'planType':('plus' if scenario=='plus-two' else 'pro')}}})
 elif method=='account/rateLimits/read':
  if scenario=='pro-empty':
   emit({'id':rid,'result':{'accountId':workspace,'rateLimits':{},'rateLimitsByLimitId':{'codex':{'planType':'pro','primary':None,'secondary':None}}}});continue
  if scenario in ['pro-one','plus-two']:
   bucket={'planType':'pro' if scenario=='pro-one' else 'plus','primary':{'usedPercent':20,'windowDurationMins':60,'resetsAt':2000000000}}
   if scenario=='plus-two':bucket['secondary']={'usedPercent':60,'windowDurationMins':10080,'resetsAt':2000001000}
   emit({'id':rid,'result':{'accountId':workspace,'rateLimits':bucket}});continue
  if scenario=='rate-limit':
   emit({'id':rid,'error':{'code':-32603,'message':'429 rate limit','data':{'retryAfterSeconds':90}}});continue
  if scenario=='changed':
   a=json.loads((home/'auth.json').read_text());a['tokens']['account_id']='different-fixture-workspace';(home/'auth.json').write_text(json.dumps(a))
  emit({'id':rid,'result':{'accountId':workspace,'rateLimits':{'primary':{'usedPercent':99}},'rateLimitsByLimitId':{
   'codex':{'primary':{'usedPercent':25,'windowDurationMins':15,'resetsAt':2000000000}},
   'extra':{'limitName':'Additional','primary':{'usedPercent':0,'windowDurationMins':60,'resetsAt':None}}
  }}})
 else:emit({'id':rid,'error':{'code':-32601,'message':'unexpected method'}})
