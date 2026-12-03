# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Check the actual original escputil dispatch; use files and local TCP only."""
from pathlib import Path
import subprocess,os,json,socket,threading,argparse,tempfile
parser=argparse.ArgumentParser()
parser.add_argument('--runtime',type=Path,default=Path(__file__).resolve().parents[3]/'dist')
parser.add_argument('--data',type=Path)
args=parser.parse_args()
scratch=tempfile.TemporaryDirectory(prefix='VirageRIP escputil-')
s=Path(scratch.name);exe=args.runtime/'escputil.exe'
env=dict(os.environ,STP_DATA_PATH=str(args.data or args.runtime/'xml'))
def run(*args,ok=True,extra_env=None):
 r=subprocess.run([str(exe),*args],capture_output=True,text=True,env=env|(extra_env or {}),timeout=15)
 if ok:assert r.returncode==0,(args,r.returncode,r.stdout,r.stderr)
 else:assert r.returncode!=0,(args,r.stdout,r.stderr)
 return r
assert run('--protocol-version').stdout.strip()=='escputil-d4/1'
help_text=run('--help').stdout
for word in ['--clean-head','--nozzle-check','--align-head','--extended-ink-info','--identify','--json']:
 assert word in help_text,word
for unix_text in ['/dev/','default system printer','Stylus Color 740']:
 assert unix_text not in help_text,'Unix-only help leaked into Windows: '+unix_text
for option in ['--list-usb','--usb','--host','--port','--output','--status-queue']:
 assert option in help_text,option
assert '--reset-ink' not in help_text and '-X,' not in help_text
for retired in ['-X','--reset-ink','--reset-ink-levels']:
 result=run(retired,'--usb','DO NOT OPEN',ok=False)
 assert 'not supported by the VirageRIP Light printer catalog' in result.stderr,result.stderr
run('--list-usb') # Enumerate only; opens no printer or print job.
for options,message in [
 (['-q','-s'],'require --usb, --host or --printer-name'),
 (['--status-queue','VirageRIP nonexistent queue 92ec61'],'The Windows queue could not return ink levels'),
 (['-q','-d','--host','127.0.0.1'],'requires --usb'),
 (['-q','-e','--output',str(s/'invalid.prn')],'requires --usb'),
 (['-q','-s','--usb','/dev/usb/lp0'],'Windows expects'),
 (['-q','-s','--host','127.0.0.1','--port','9100'],'SNMP status uses UDP 161'),
 (['-q','-n','--short-name','--output',str(s/'invalid.prn')],'requires --identify'),
 (['-q','-n','--choices','2','--output',str(s/'invalid.prn')],'require --align-head'),
 (['-q','-a','--choices','2junk','--usb','DO NOT OPEN'],'integers from 1 to 255'),
 (['-q','-a','--patterns','256','--usb','DO NOT OPEN'],'integers from 1 to 255'),
 (['-q','-a','--output',str(s/'invalid.prn')],'requires a printer destination')]:
 result=run(*options,ok=False);assert message in result.stderr,(options,result.stderr)
assert not (s/'invalid.prn').exists()
models=run('--list-models').stdout
assert 'escp2-p600' in models and len(models.splitlines())>=42
bdc='40424443205354320D0A09000F070301002A03006E'
assert [x['percent'] for x in json.loads(run('--decode-bdc-hex',bdc).stdout)['inks']]==[42,-1]
for cut in range(0,len(bdc),2):run('--decode-bdc-hex',bdc[:cut],ok=False)
# Epson ST2: 0x10 Orange, 0x11 Green, 0x0e Gloss Optimizer.
# Keep the optimizer distinct from the common O abbreviation for Orange.
body=bytes.fromhex('0F0A0310002511003E0E0032')
blob=b'@BDC ST2\r\n'+len(body).to_bytes(2,'little')+body
inks=json.loads(run('--decode-bdc-hex',blob.hex()).stdout)['inks']
assert [ink['name'] for ink in inks]==['OR','G','GO'],inks
assert [ink['percent'] for ink in inks]==[37,62,50],inks

# This complete P600 session was physically verified: pattern and page eject.
expected=bytes.fromhex(
 '0000001B0140454A4C20313238342E340A40454A4C20202020200A'
 '1B285208000052454D4F5445314A530400000000004E4302000000'
 '1B0000000C1B285208000052454D4F5445314C4400004A45010000'
 '1B000000')
assert len(expected)==85
if (args.runtime/'xml').is_dir():
 no_env={k:v for k,v in os.environ.items() if k.upper()!='STP_DATA_PATH'}
 query=subprocess.run([str(exe.resolve()),'--list-models'],cwd=s,env=no_env,
                      capture_output=True,text=True,timeout=15)
 assert query.returncode==0 and 'escp2-p600' in query.stdout,'Bundled catalog lookup failed'
 query=subprocess.run([str(exe.resolve()),'--emit-maintenance','nozzle','--model','SC-P600 Series'],
                      cwd=s,env=no_env,capture_output=True,text=True,timeout=15)
 assert query.returncode==0 and bytes.fromhex(query.stdout)==expected and not query.stderr,query
nozzle=bytes.fromhex(run('--emit-maintenance','nozzle','--model','escp2-p600').stdout)
assert nozzle==expected,'Original escputil nozzle differs from the physically verified session'
assert bytes.fromhex(run('--emit-maintenance','nozzle','--model','p600').stdout)==expected
assert bytes.fromhex(run('--emit-maintenance','nozzle','--model','SC-P600 Series').stdout)==expected
assert bytes.fromhex(run('--emit-maintenance','nozzle','--model','escp2-p600',extra_env={'STP_DEBUG':'1'}).stdout)==expected
clean=bytes.fromhex(run('--emit-maintenance','clean','--model','escp2-p600').stdout)
assert len(clean)==84 and b'CH\x02\x00\x00\x00' in clean and b'NC' not in clean
for action,flag,data in [('nozzle','-n',nozzle),('clean','-c',clean)]:
 path=s/(action+'-original-cli.prn')
 run('-q',flag,'-m','escp2-p600','--output',str(path))
 assert path.read_bytes()==data,'Legacy operation appended bytes to the audited complete session'
run('--emit-maintenance','nozzle','--model','escp2-p600','--usb','DO-NOT-OPEN',ok=False)
run('--emit-maintenance','nozzle','--model','escp2-r3000',ok=False)
run('-n','-c','-m','escp2-p600','--output',str(s/'invalid.prn'),ok=False)
assert not (s/'invalid.prn').exists()
# Real local TCP submission through the existing stream transport, never a printer.
with socket.socket() as server:
 server.bind(('127.0.0.1',0));server.listen(1);server.settimeout(10);received=bytearray();failures=[]
 def receive():
  try:
   client,_=server.accept()
   with client:
    client.settimeout(10)
    while data:=client.recv(4096):received.extend(data)
  except BaseException as e:failures.append(str(e))
 thread=threading.Thread(target=receive);thread.start()
 run('-q','--nozzle-check','--model','escp2-p600','--host','127.0.0.1','--port',str(server.getsockname()[1]))
 thread.join(12);assert not failures and bytes(received)==expected,(failures,received.hex())
print(json.dumps({'original_escputil_dispatch':True,'legacy_options':True,'models':True,
 'gui_json':True,'bounded_bdc':True,'nozzle_matches_physical_reference':True,
 'clean_command_unchanged':True,'tcp_and_file_transports':True,'physical_print_jobs':0},indent=2))

# Cancellation is a separate protocol request, without a form feed or job trailer.
abort=b'\0\0\0\x1b\x01@EJL 1284.4\n@EJL     \n\x1b@\x1b@'
assert len(abort)==31
cancel_path=s/'cancel.prn'
run('-q','--cancel-print','--model','escp2-p600','--output',str(cancel_path))
assert cancel_path.read_bytes()==abort
run('--cancel-print',ok=False)
run('--cancel-print','--printer-name','DO NOT OPEN',ok=False)
run('--cancel-print','--usb','DO NOT OPEN','--host','127.0.0.1',ok=False)
run('--cancel-print','--host','127.0.0.1','--port','9100',ok=False)
print('Direct cancellation: protocol bytes, no FF, destination validation passed; network control is covered by SNMP fixtures.')

scratch.cleanup()
