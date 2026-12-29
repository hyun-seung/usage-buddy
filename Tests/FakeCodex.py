#!/usr/bin/python3
"""Synthetic RPC peer. Never reads real credentials or accesses the network."""
import json, os, sys, time, base64, signal, fcntl
from pathlib import Path
home=Path(os.environ['CODEX_HOME'])
scenario=(home/'scenario').read_text().strip()
auth=json.loads((home/'auth.json').read_text())
workspace=auth['tokens']['account_id']
claim=auth['tokens']['id_token'].split('.')[1]
email=json.loads(base64.urlsafe_b64decode(claim+'='*(-len(claim)%4))).get('email')
metrics=(home/'metrics-path')
signal.signal(signal.SIGTERM,lambda *_:sys.exit(0))
if scenario=='switch-at-exit':
 # Finish the staged replacement after the client closes stdin.
 signal.signal(signal.SIGTERM,signal.SIG_IGN)
if metrics.exists():
 # Keep the slot locked for the peer's entire lifetime. SIGTERM may
 # interrupt Python exit handlers, but the OS always releases file locks.
 path=Path(metrics.read_text().strip())
 with path.open('a+') as handle:
  fcntl.flock(handle,fcntl.LOCK_EX);handle.seek(0)
  state=json.loads(handle.read() or '{"max":0,"overlap":false}')
  profile_lock=(home/'running.lock').open('a')
  try:fcntl.flock(profile_lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
  except BlockingIOError:state['overlap']=True
  for slot in range(1,4):
   slot_lock=path.with_suffix('.slot'+str(slot)).open('a')
   try:
    fcntl.flock(slot_lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
    break
   except BlockingIOError:slot_lock.close()
  state['max']=max(state['max'],slot)
  handle.seek(0);handle.truncate();json.dump(state,handle);handle.flush()
 if scenario=='timeout':(home/'started').write_text(str(os.getpid()))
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
  if request.get('params',{}).get('refreshToken') is not False:
   emit({'id':rid,'error':{'code':-32602,'message':'unexpected forced refresh'}});continue
  emit({'id':rid,'result':{'account':{'type':'chatgpt','email':email,'planType':('plus' if scenario=='plus-two' else 'pro')}}})
 elif method=='account/rateLimits/read':
  if scenario in ('rotate','switch-on-error'):
   (home/'next-auth').replace(home/'auth.json')
  if scenario in ('expired','switch-on-error'):
   emit({'id':rid,'error':{'code':-32603,'message':'401 Unauthorized fixture-only'}});continue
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
if scenario=='switch-at-exit':
 (home/'next-auth').replace(home/'auth.json')
