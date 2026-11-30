#!/usr/bin/env python3
"""Lists the fwtool metadata/signature blocks at the end of a sysupgrade image and checks their CRCs."""
import struct, sys, zlib, json
MAGIC = 0x46577830
def walk(path):
    d = open(path, 'rb').read()
    end = len(d)
    while end >= 16:
        magic, crc, typ, size = struct.unpack('>IIB3xI', d[end-16:end])
        if magic != MAGIC:
            break
        raw = zlib.crc32(d[:end-16]) ^ 0xffffffff
        start = end - size
        body = d[start:end-16]
        kind = {0: 'signature', 1: 'metadata'}.get(typ, typ)
        print(f'{kind}: block {start}..{end} crc_ok={raw == crc}')
        if typ == 1:
            print('  header', body[:8].hex(), json.dumps(json.loads(body[8:]))[:400])
        end = start
    print('payload length', end, 'tar blocks?', end % 512 == 0)
for p in sys.argv[1:]:
    print('==', p); walk(p)
