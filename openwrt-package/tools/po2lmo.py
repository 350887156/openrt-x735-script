#!/usr/bin/env python3
"""po2lmo.py - compile a gettext .po file into a LuCI .lmo catalog.

Byte-exact reimplementation of openwrt/luci modules/luci-base/src/po2lmo.c:
  - SuperFastHash (sfh_hash, init = len) over the key
  - values area first, each msgstr padded to a 4-byte boundary
  - index entries {key_id, val_id, offset, length} as big-endian uint32,
    sorted ascending by key_id (val_id stores plural-form count + 1)
  - trailing big-endian uint32 holding the offset where the index starts
  - untranslated entries (key hash == value hash) are skipped
  - the Plural-Forms header is stored with key_id 0

Usage: po2lmo.py input.po output.lmo
"""

import sys


def sfh_hash(data: bytes, init: int) -> int:
    h = init & 0xFFFFFFFF
    n = len(data)
    if n <= 0:
        return 0

    rem = n & 3
    cnt = n >> 2
    i = 0

    while cnt > 0:
        h = (h + (data[i] | (data[i + 1] << 8))) & 0xFFFFFFFF
        tmp = (((data[i + 2] | (data[i + 3] << 8)) << 11) ^ h) & 0xFFFFFFFF
        h = ((h << 16) ^ tmp) & 0xFFFFFFFF
        i += 4
        h = (h + (h >> 11)) & 0xFFFFFFFF
        cnt -= 1

    if rem == 3:
        h = (h + (data[i] | (data[i + 1] << 8))) & 0xFFFFFFFF
        h = h ^ ((h << 16) & 0xFFFFFFFF)
        b = data[i + 2]
        b = b - 256 if b >= 128 else b  # (signed char)
        h = h ^ ((b << 18) & 0xFFFFFFFF)
        h = (h + (h >> 11)) & 0xFFFFFFFF
    elif rem == 2:
        h = (h + (data[i] | (data[i + 1] << 8))) & 0xFFFFFFFF
        h = h ^ ((h << 11) & 0xFFFFFFFF)
        h = (h + (h >> 17)) & 0xFFFFFFFF
    elif rem == 1:
        b = data[i]
        b = b - 256 if b >= 128 else b  # (signed char)
        h = (h + b) & 0xFFFFFFFF
        h = h ^ ((h << 10) & 0xFFFFFFFF)
        h = (h + (h >> 1)) & 0xFFFFFFFF

    h = h ^ ((h << 3) & 0xFFFFFFFF)
    h = (h + (h >> 5)) & 0xFFFFFFFF
    h = h ^ ((h << 4) & 0xFFFFFFFF)
    h = (h + (h >> 17)) & 0xFFFFFFFF
    h = h ^ ((h << 25) & 0xFFFFFFFF)
    h = (h + (h >> 6)) & 0xFFFFFFFF
    return h


def po_unescape(raw: str) -> str:
    """Mimic po2lmo.c extract_string(): unescape \\\" and \\\\ only,
    keep every other escape sequence literally (no \\n expansion)."""
    out = []
    i = 0
    while i < len(raw):
        c = raw[i]
        if c == '\\' and i + 1 < len(raw) and raw[i + 1] in ('"', '\\'):
            out.append(raw[i + 1])
            i += 2
        else:
            out.append(c)
            i += 1
    return ''.join(out)


def parse_po(path):
    """Yield dicts: {ctxt, id, id_plural, vals:[str or None]}."""
    msg = {'ctxt': None, 'id': None, 'id_plural': None, 'vals': [None] * 10, 'plural': -1}
    cur = None  # list target key ('ctxt','id','id_plural') or ('val', n)

    def flush():
        nonlocal msg, cur
        m = msg
        msg = {'ctxt': None, 'id': None, 'id_plural': None, 'vals': [None] * 10, 'plural': -1}
        cur = None
        return m

    def extract(line):
        q = line.find('"')
        if q < 0:
            return None
        # take from first quote to last quote
        e = line.rfind('"')
        body = line[q + 1:e] if e > q else line[q + 1:]
        return po_unescape(body)

    for line in open(path, encoding='utf-8'):
        line = line.rstrip('\n')
        if line.startswith('msgctxt '):
            m = flush()
            yield m
            cur = 'ctxt'
            v = extract(line)
            if v is not None:
                msg['ctxt'] = (msg['ctxt'] or '') + v
        elif line.startswith('msgid_plural '):
            cur = 'id_plural'
            v = extract(line)
            if v is not None:
                msg['id_plural'] = (msg['id_plural'] or '') + v
        elif line.startswith('msgid '):
            m = flush()
            yield m
            cur = 'id'
            v = extract(line)
            if v is not None:
                msg['id'] = (msg['id'] or '') + v
        elif line.startswith('msgstr['):
            n = int(line[7:line.index(']')])
            msg['plural'] = n
            cur = ('val', n)
            v = extract(line)
            if v is not None:
                msg['vals'][n] = (msg['vals'][n] or '') + v
        elif line.startswith('msgstr '):
            msg['plural'] = 0
            cur = ('val', 0)
            v = extract(line)
            if v is not None:
                msg['vals'][0] = (msg['vals'][0] or '') + v
        elif line.startswith('"'):
            v = extract(line)
            if v is None:
                continue
            if cur == 'ctxt':
                msg['ctxt'] = (msg['ctxt'] or '') + v
            elif cur == 'id':
                msg['id'] = (msg['id'] or '') + v
            elif cur == 'id_plural':
                msg['id_plural'] = (msg['id_plural'] or '') + v
            elif isinstance(cur, tuple) and cur[0] == 'val':
                n = cur[1]
                msg['vals'][n] = (msg['vals'][n] or '') + v
    yield flush()


def main():
    if len(sys.argv) != 3:
        sys.stderr.write('Usage: %s input.po output.lmo\n' % sys.argv[0])
        return 1

    values = bytearray()
    entries = []

    for m in parse_po(sys.argv[1]):
        val = m['vals'][0]
        if m['id'] and val:
            for i in range(m['plural'] + 1):
                v = m['vals'][i]
                if v is None:
                    continue
                if m['ctxt'] and m['id_plural']:
                    key = '%s\1%s\2%d' % (m['ctxt'], m['id'], i)
                elif m['ctxt']:
                    key = '%s\1%s' % (m['ctxt'], m['id'])
                elif m['id_plural']:
                    key = '%s\2%d' % (m['id'], i)
                else:
                    key = m['id']

                kb = key.encode('utf-8')
                vb = v.encode('utf-8')
                key_id = sfh_hash(kb, len(kb))
                val_id = sfh_hash(vb, len(vb))
                if key_id == val_id:
                    continue  # untranslated

                entries.append((key_id, m['plural'] + 1, len(values), len(vb)))
                values += vb
                values += b'\0' * ((4 - (len(vb) % 4)) % 4)
        elif val and not m['id']:
            # header: store "Plural-Forms: ..." (without prefix) under key 0
            for field in val.split('\\n'):
                if field.lower().startswith('plural-forms: '):
                    fb = field[14:].encode('utf-8')
                    entries.append((0, 0, len(values), len(fb)))
                    values += fb
                    values += b'\0' * ((4 - (len(fb) % 4)) % 4)
                    break

    entries.sort(key=lambda e: e[0])

    out = bytearray(values)
    for key_id, val_id, off, length in entries:
        out += key_id.to_bytes(4, 'big')
        out += val_id.to_bytes(4, 'big')
        out += off.to_bytes(4, 'big')
        out += length.to_bytes(4, 'big')
    out += len(values).to_bytes(4, 'big')

    with open(sys.argv[2], 'wb') as f:
        f.write(bytes(out))
    return 0


if __name__ == '__main__':
    sys.exit(main())
