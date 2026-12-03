# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Transport failures must retain their cause; loopback only, no printer jobs."""
from pathlib import Path
import argparse,json,os,re,socket,struct,subprocess,threading
p=argparse.ArgumentParser();p.add_argument('--build',required=True,type=Path);a=p.parse_args();b=a.build.resolve()
w=b/'tcp-errors-results';w.mkdir(exist_ok=True);exe=b/'windows/Release/virage-print.exe';submit=b/'windows/Release/virage-submit.exe'
source=w/'noise.pgm';source.write_bytes(b'P5\n2048 4096\n255\n'+os.urandom(2048*4096))
base=[str(exe),'--datadir',str(b/'xml'),'--driver','escp2-p600','--resolution','720sw','--page','A4','--dpi','720','--cal-slot','K','--buffer-kib','4','--input',str(source)]
results=[]
# A bound non-listening socket reserves the port while Windows refuses TCP.
with socket.socket() as closed:
 closed.bind(('127.0.0.1',0));port=closed.getsockname()[1]
 r=subprocess.run(base+['--host','127.0.0.1','--port',str(port)],capture_output=True,timeout=60)
 log=r.stderr.decode('utf-8',errors='replace');(w/'refused.log').write_text(log)
 assert r.returncode!=0 and 'TCP 127.0.0.1:'+str(port)+' connect failed (error 10061)' in log,log
 assert 'source row read failed' not in log and 'error=29 ' not in log,log
 results.append({'test':'connection-refused-preserved','error':10061})
 # Submission must also report the same transport failure.
 payload=w/'bytes.prn';payload.write_bytes(bytes(range(256))*32)
 r=subprocess.run([str(submit),'--input',str(payload),'--host','127.0.0.1','--port',str(port)],capture_output=True,timeout=30)
 assert r.returncode!=0 and b'connect failed (error 10061)' in r.stderr,r.stderr
 results.append({'test':'submission-connection-refused-preserved','error':10061})
# Accepted connection is deliberately reset, exercising errors during writes.
server=socket.socket();server.bind(('127.0.0.1',0));server.listen(1);port=server.getsockname()[1];errors=[]
def reset_peer():
 try:
  server.settimeout(30);conn,_=server.accept()
  conn.setsockopt(socket.SOL_SOCKET,socket.SO_LINGER,struct.pack('HH',1,0));conn.close()
 except Exception as e:errors.append(str(e))
 finally:server.close()
t=threading.Thread(target=reset_peer,daemon=True);t.start()
r=subprocess.run(base+['--host','127.0.0.1','--port',str(port)],capture_output=True,timeout=60);t.join(35)
log=r.stderr.decode('utf-8',errors='replace');(w/'reset.log').write_text(log)
assert not t.is_alive() and not errors,errors
assert r.returncode!=0 and 'TCP 127.0.0.1:'+str(port)+' send failed (error ' in log,log
assert 'source row read failed' not in log,log
results.append({'test':'connection-reset-preserved'})
(w/'results.json').write_text(json.dumps(results,indent=2)+'\n')
print('TCP error checks passed:',len(results))
