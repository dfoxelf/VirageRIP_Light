# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Cooperative cancellation against a loopback receiver; never a printer."""
from pathlib import Path
import argparse, ctypes, json, random, re, socket, subprocess, threading, uuid
from ctypes import wintypes


def page_commands(data):
    """Count actual FF commands, skipping raster payload and REMOTE1 TLVs."""
    i = data.index(b'\x1b@')
    remote = False
    ejects = resets = packets = 0
    while i < len(data):
        if remote:
            if data[i:i+4] == b'\x1b\0\0\0':
                i += 4
                remote = False
                continue
            assert i+4 <= len(data), 'Truncated remote header'
            length = int.from_bytes(data[i+2:i+4], 'little')
            i += 4+length
        elif data[i] == 27:
            assert i+2 <= len(data), 'Truncated ESC'
            cmd = data[i+1]
            i += 2
            if cmd == ord('('):
                assert i+3 <= len(data), 'Truncated extended header'
                sub = data[i]
                length = int.from_bytes(data[i+1:i+3], 'little')
                payload = data[i+3:i+3+length]
                i += 3+length
                if sub == ord('R') and b'REMOTE1' in payload:
                    remote = True
            elif cmd == ord('i'):
                assert i+7 <= len(data), 'Truncated raster header'
                compression = data[i+1]
                size = int.from_bytes(data[i+3:i+5], 'little')*int.from_bytes(data[i+5:i+7], 'little')
                i += 7
                if compression == 0:
                    i += size
                else:
                    assert compression == 1
                    decoded = 0
                    while decoded < size:
                        assert i < len(data), 'Truncated PackBits control'
                        value = data[i]
                        i += 1
                        if value < 128:
                            i += value+1
                            decoded += value+1
                        elif value > 128:
                            i += 1
                            decoded += 257-value
                    assert decoded == size, 'Malformed raster packet'
                packets += 1
            elif cmd == ord('@'):
                resets += 1
            elif cmd in (ord('$'), ord('\\')):
                i += 2
            elif cmd in (ord('U'), ord('r'), 0x19):
                i += 1
            elif cmd == 6:
                pass
            else:
                raise AssertionError(f'Unknown ESC {cmd:x} at {i-2}')
        elif data[i] in (0, 10, 12, 13):
            ejects += data[i] == 12
            i += 1
        else:
            raise AssertionError(f'Unexpected byte {data[i]:x} at {i}')
        assert i <= len(data), 'Truncated command payload'
    assert not remote, 'Unclosed remote mode'
    return {'ejects': ejects, 'resets': resets, 'raster_packets': packets}


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--build', type=Path, required=True)
    build = p.parse_args().build.resolve()
    work = build/'cancel-results'
    work.mkdir(exist_ok=True)
    source = work/'source.pgm'
    row = random.Random(8642).randbytes(1200)
    with source.open('wb') as f:
        f.write(b'P5\n1200 6000\n255\n')
        for _ in range(6000):
            f.write(row)
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    kernel.CreateEventW.argtypes = [ctypes.c_void_p, wintypes.BOOL, wintypes.BOOL, wintypes.LPCWSTR]
    kernel.CreateEventW.restype = wintypes.HANDLE
    kernel.SetEvent.argtypes = [wintypes.HANDLE]
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    name = 'Local\\VirageRIP-Cancel-'+uuid.uuid4().hex
    event = kernel.CreateEventW(None, True, False, name)
    assert event
    exe = build/'windows/Release/virage-print.exe'
    base = [str(exe), '--datadir', str(build/'xml'), '--driver', 'escp2-p600',
            '--resolution', '720sw', '--page', 'A4', '--slot', 'Standard',
            '--dpi', '720', '--cal-slot', 'K', '--input', str(source), '--cancel-event', name]
    received = bytearray()
    errors = []
    server = socket.socket()
    server.bind(('127.0.0.1', 0))
    server.listen(1)
    server.settimeout(30)

    def receiver():
        try:
            with server.accept()[0] as client:
                client.settimeout(30)
                while data := client.recv(4096):
                    received.extend(data)
                    if len(received) >= 8192:
                        assert kernel.SetEvent(event)
        except Exception as exc:
            errors.append(repr(exc))

    try:
        thread = threading.Thread(target=receiver)
        thread.start()
        result = subprocess.run(base+['--host', '127.0.0.1', '--port', str(server.getsockname()[1]),
                                      '--buffer-kib', '4', '--copies', '3'], capture_output=True, timeout=90)
        thread.join(35)
        assert not thread.is_alive() and not errors, errors
        assert result.returncode == 130, result.stderr
        assert b'CANCEL requested=1 page_stream_finished=1' in result.stderr, result.stderr
        match = re.search(rb'STREAM (.*)', result.stderr)
        assert match, result.stderr
        stats = {k.decode(): int(v) for k, v in re.findall(rb'(\w+)=(-?\d+)', match[1])}
        assert stats['produced'] == stats['sent'] == len(received)
        assert stats['error'] == 0 and stats['cancelled'] == 0
        assert stats['output_capacity'] == 8192
        commands = page_commands(received)
        assert commands['ejects'] == 1 and commands['resets'] >= 2 and commands['raster_packets'] > 0, commands
        (work/'cancelled.prn').write_bytes(received)
        (work/'cancelled.log').write_bytes(result.stderr)
        # A pre-existing request must not even create an output destination.
        untouched = work/'must-not-open.prn'
        assert not untouched.exists()
        early = subprocess.run(base+['--output', str(untouched)], capture_output=True, timeout=30)
        assert early.returncode == 130 and not untouched.exists(), early.stderr
        report = {'physical_print_jobs': 0, 'transport': 'TCP loopback', 'exit_code': result.returncode,
                  'commands': commands, 'stats': stats, 'pre_cancel_opens_output': False}
        (work/'results.json').write_text(json.dumps(report, indent=2)+'\n')
        print(json.dumps(report, indent=2))
    finally:
        server.close()
        kernel.CloseHandle(event)


if __name__ == '__main__':
    main()
