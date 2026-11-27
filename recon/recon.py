"""Offline, read-only inventory and evidence collection for this build."""
from collections import Counter
from pathlib import Path
from hashlib import sha1
import mmap
import os
import re
import struct

ROOT = Path(r"F:\SteamLibrary\steamapps\common\ALIGNMENT_Demo")
SAVED = Path(os.environ["LOCALAPPDATA"]) / "DSGame" / "Saved"
OUT = Path(__file__).resolve().parent
PACKS = ROOT / "DSGame/Content/Paks"
WIN = ROOT / "DSGame/Binaries/Win64"
EXE = WIN / "DSGame-Win64-Shipping.exe"
ROAD = re.compile(r"Road|Lane|Spline|Junction|Intersection|Ramp|Merge|Diverge|Split|Taper|CrossSection|Section|Width|Shoulder|Median|Curve|Alignment|Clothoid|Spiral|Superelevation|Gradient|Vertical|Node|Segment|Edge|Build|Tool|Brush|Camera|Pawn|Spectator|Save|Serializ|Json|Mesh|Procedural|Dynamic|Traffic|Vehicle|Profile", re.I)
CAMERA = re.compile(r"Camera|Pawn|Spectator|PlayerController|\b(?:IA|IMC)_[\w]+|Zoom|ArmLength|Pitch|EnhancedInput|MappingContext|DSInput_", re.I)
OTHER = re.compile(r"Release-5\.[0-9]|5\.8\.\d+-58902052|/Script/DSGame|\.pdb$|UE4SS|LuaMachine|UnLua|slua|PythonScriptPlugin|dwmapi|\bxinput[\w.]*|ConsoleKeys|DefaultConsole|ConsoleClass|(?:full)?directoryindex|BootstrapPackagedGame|DSGame-Win64-Shipping|dsarchive|SavedActorRecords|DSRecord|\bProcessEvent\b", re.I)
PRINTABLE = [('ascii', re.compile(rb'[ -~]{5,}')), ('utf-16le', re.compile(rb'(?:[ -~]\x00){5,}'))]


class Cursor:
    def __init__(self, data):
        self.data = data
        self.pos = 0

    def take(self, fmt):
        value = struct.unpack_from(fmt, self.data, self.pos)
        self.pos += struct.calcsize(fmt)
        return value

    def string(self, terminated=True):
        size, = self.take('<i')
        start = self.pos
        size_bytes = size if size >= 0 else -2 * size
        raw = self.data[start:start + size_bytes]
        self.pos += size_bytes
        assert len(raw) == size_bytes
        if size and terminated:
            assert raw.endswith(b'\0' if size > 0 else b'\0\0')
        return start, raw.decode('utf-8' if size > 0 else 'utf-16le').rstrip('\0')


def pak_index(out):
    path = PACKS / 'DSGame-Windows.pak'
    with path.open('rb') as f:
        f.seek(-512, 2)
        start = f.tell()
        tail = f.read()
        magic = tail.rindex(bytes.fromhex('e1126f5a'))
        version, offset, size, expected = struct.unpack_from('<Iqq20s', tail, magic + 4)
        print(f'{path.name} magic @0x{start+magic:x}, version={version}, index=(0x{offset:x},{size}), GUID={tail[magic-17:magic-1].hex()}, encrypted @0x{start+magic-1:x}={tail[magic-1]}, compression={tail[magic+44:magic+76].rstrip(bytes(1))!r}', file=out)
        assert version == 12 and tail[magic-1] == 0 and offset + size <= start + magic - 17
        f.seek(offset)
        data = f.read(size)
        assert sha1(data).digest() == expected
        cur = Cursor(data)
        _, mount = cur.string()
        entries, seed = cur.take('<IQ')
        print(f'primary index SHA1={expected.hex()}, mount={mount!r}, entries={entries}, seed={seed:#x}', file=out)
        for kind in ('path hash index', 'full directory index'):
            present, = cur.take('<I')
            assert present == 1
            aux, length, digest = cur.take('<qq20s')
            f.seek(aux)
            blob = f.read(length)
            assert sha1(blob).digest() == digest
            print(f'{kind} @0x{aux:x}, size={length}, SHA1={digest.hex()}', file=out)
        encoded_size, = cur.take('<I')
        encoded_start = cur.pos
        encoded = data[encoded_start:encoded_start + encoded_size]
        cur.pos += encoded_size
        unencoded, = cur.take('<I')
        assert cur.pos == len(data) and unencoded == 0
        cur = Cursor(blob)
        count, = cur.take('<I')
        rows = []
        entry_flags = Counter()
        entry_offsets = set()
        for _ in range(count):
            _, directory = cur.string()
            members, = cur.take('<I')
            for _ in range(members):
                name_pos, name = cur.string(terminated=False)
                entry, = cur.take('<i')
                assert 0 <= entry <= len(encoded) - 4 and entry not in entry_offsets
                entry_offsets.add(entry)
                bits, = struct.unpack_from('<I', encoded, entry)
                entry_flags[(bits >> 22 & 1, bits >> 23 & 63)] += 1
                rows.append((path, aux + name_pos, mount + directory.lstrip('/') + name))
        assert len(rows) == entries and cur.pos == len(blob), (len(rows), entries, cur.pos, len(blob))
        print(f'encoded entry data @0x{offset+encoded_start:x}, bytes={encoded_size}, (encrypted bit 22, method bits 23..28) counts={dict(sorted(entry_flags.items()))}', file=out)
        return rows


def toc_index(path, out):
    data = path.read_bytes()
    assert data[:16] == b'-==-' * 4
    version = data[16]
    header, chunks, blocks, block_entry, methods, method_len, block_bytes, dir_bytes, parts = struct.unpack_from('<9I', data, 20)
    flags = data[80]
    seeds, = struct.unpack_from('<I', data, 84)
    overflow, = struct.unpack_from('<I', data, 96)
    method_pos = header + chunks * 22 + 4 * (seeds + overflow) + blocks * block_entry
    start = method_pos + methods * method_len
    print(f'{path.name} version @0x10={version}, header={header}, chunks={chunks}, blocks={blocks}, partitions={parts}, block bytes={block_bytes}, flags @0x50={flags:#04x}, GUID={data[64:80].hex()}, seeds={seeds}, overflow={overflow}, methods={data[method_pos:start].rstrip(bytes(1))!r}, dir=({start:#x},{dir_bytes})', file=out)
    assert version == 8 and flags & 6 == 0
    if not dir_bytes:
        return []
    cur = Cursor(data[start:start + dir_bytes])
    _, mount = cur.string()
    directories = [cur.take('<4I') for _ in range(cur.take('<I')[0])]
    files = [cur.take('<3I') for _ in range(cur.take('<I')[0])]
    names = [cur.string() for _ in range(cur.take('<I')[0])]
    assert cur.pos == dir_bytes, (cur.pos, dir_bytes)
    rows, directory_seen, file_seen = [], set(), set()
    invalid = 0xffffffff

    def walk(index, base):
        while index != invalid:
            assert index not in directory_seen
            directory_seen.add(index)
            name, child, sibling, first = directories[index]
            directory = base if name == invalid else base + names[name][1] + '/'
            if child != invalid:
                walk(child, directory)
            while first != invalid:
                assert first not in file_seen
                file_seen.add(first)
                name, first, chunk = files[first]
                assert chunk < chunks
                pos, value = names[name]
                rows.append((path, start + pos, directory + value))
            index = sibling

    walk(0, mount)
    assert len(file_seen) == len(files) and len(directory_seen) == len(directories)
    print(f'mount={mount!r}, directories={len(directories)}, files={len(files)}, string table={len(names)}', file=out)
    return rows


def pe_summary(path, data, out):
    u32 = lambda off: struct.unpack_from('<I', data, off)[0]
    p = u32(60)
    assert data[p:p+4] == b'PE\0\0'
    machine, count, _, _, _, opt_size, _ = struct.unpack_from('<HHIIIHH', data, p + 4)
    opt = p + 24
    pe_type, = struct.unpack_from('<H', data, opt)
    table = opt + (112 if pe_type == 0x20b else 96)
    sections = [struct.unpack_from('<IIII', data, opt + opt_size + i * 40 + 8) for i in range(count)]

    def offset(rva):
        return next(raw + rva - va for _, va, size, raw in sections if va <= rva < va + size)

    def directory(index):
        rva, size = struct.unpack_from('<II', data, table + index * 8)
        return (offset(rva), size) if rva and size else (0, 0)

    def cstr(pos):
        end = data.find(b'\0', pos)
        assert end >= pos
        return data[pos:end].decode('ascii', 'replace')

    imports = []
    imp, size = directory(1)
    for i in range(imp, imp + size, 20):
        name = u32(i + 12)
        if not name:
            break
        imports.append(cstr(offset(name)))
    delay, size = directory(13)
    delayed = []
    if delay:
        for i in range(delay, delay + size, 32):
            attr, name = struct.unpack_from('<II', data, i)
            if not name:
                break
            assert attr & 1
            delayed.append(cstr(offset(name)))
    exp, _ = directory(0)
    exports = []
    if exp:
        for j in range(min(u32(exp + 24), 40 if path.name == 'dll.dll' else 3)):
            exports.append(cstr(offset(u32(offset(u32(exp + 32)) + j * 4))))
    print(f'{path.relative_to(ROOT)} PE @0x{p:x}, machine={machine:#x}, type={pe_type:#x}; imports @0x{imp:x}={imports}; delay @0x{delay:x}={delayed}; exports @0x{exp:x} count={u32(exp+24) if exp else 0} sample={exports}', file=out)
    dbg, size = directory(6)
    for i in range(dbg, dbg + size, 28):
        kind, length, _, raw = struct.unpack_from('<IIII', data, i + 12)
        if kind == 2 and data[raw:raw+4] == b'RSDS':
            print(f'  RSDS @0x{raw:x}, size={length}, PDB={cstr(raw+24)}', file=out)


def saved_evidence(out):
    samples = {
        'SaveGames/EnhancedInputUserSettings.sav': (64, (b'GVAS', b'++UE5+Release-5.7')),
        'DSRecord/Mission/Global/Level-0-Main.record': (64, (b'State', b'EnumProperty', b'EDSMissionState')),
        'DSRecord/Archive/Level_4/Auto_20261123_2252_14865.dsarchive': (384, (b'\x04\x22\x4d\x18', b'SavedActorRecords', b'ArrayProperty', b'/Script/DSGame', b'DSTerrain', b'Transform')),
        'DSRecord/Archive/Level_5/Auto_20261127_2100_50258.dsarchive': (384, (b'\x04\x22\x4d\x18', b'SavedActorRecords', b'ArrayProperty', b'/Script/DSGame', b'DSTerrain', b'Transform')),
    }
    print(f'\nSaved evidence relative to %LOCALAPPDATA%/DSGame/Saved', file=out)
    for relative, (head_size, markers) in samples.items():
        path = SAVED / relative
        with path.open('rb') as source:
            head = source.read(head_size)
        print(f'{relative}, bytes={path.stat().st_size}, first 64 bytes={head[:64].hex(" ")}', file=out)
        for marker in markers:
            pos = head.find(marker)
            if pos >= 0:
                print(f'  0x{pos:x}\t{marker!r}', file=out)


def main():
    files = sorted((p for p in ROOT.rglob('*') if p.is_file()), key=lambda p: str(p).casefold())
    with (OUT / 'files.txt').open('w', encoding='utf-8') as out:
        print('bytes\tpath (relative to ' + str(ROOT) + ')', file=out)
        for path in files:
            print(f'{path.stat().st_size}\t{path.relative_to(ROOT)}', file=out)
    with (OUT / 'files_win64.txt').open('w', encoding='utf-8') as out:
        print('bytes\tpath (relative to DSGame/Binaries/Win64)', file=out)
        for path in files:
            if path.is_relative_to(WIN):
                print(f'{path.stat().st_size}\t{path.relative_to(WIN)}', file=out)
    print(f'Installation files: {len(files)}')
    with (OUT / 'evidence.txt').open('w', encoding='utf-8') as evidence, \
         (OUT / 'package_index.txt').open('w', encoding='utf-8') as index, \
         (OUT / 'strings_road.txt').open('w', encoding='utf-8') as road, \
         (OUT / 'strings_camera.txt').open('w', encoding='utf-8') as camera:
        traces = re.compile(r'^(?:~?mods|ue4ss.*|dwmapi\.dll|xinput.*\.dll|DSGame\.dll|Build\.version|.*\.(?:pdb|sig|modules|lua|luac|py|pyd))$', re.I)
        print('Loose installation candidates (basename filter): ' +
              repr([str(p.relative_to(ROOT)) for p in ROOT.rglob('*') if traces.fullmatch(p.name)]), file=evidence)
        rows = pak_index(evidence)
        for path in sorted(PACKS.glob('*.utoc')):
            rows.extend(toc_index(path, evidence))
        for path, pos, value in sorted(rows, key=lambda row: (row[0], row[2])):
            row = f'{path.relative_to(ROOT)}\t0x{pos:x}\tindex-name\t{value}'
            print(row, file=index)
            if ROAD.search(value):
                print(row, file=road)
            if CAMERA.search(value):
                print(row, file=camera)
        print(f'Package index paths: {len(rows)}')
        binaries = [ROOT / 'DSGame.exe', EXE, *sorted(WIN.rglob('*.dll'))]
        print(f'Scanning {len(binaries)} PE files')
        for path in binaries:
            with path.open('rb') as binary, mmap.mmap(binary.fileno(), 0, access=mmap.ACCESS_READ) as data:
                if path in (ROOT / 'DSGame.exe', EXE, WIN / 'dll.dll'):
                    pe_summary(path, data, evidence)
                for encoding, pattern in PRINTABLE:
                    seen = set()
                    for match in pattern.finditer(data):
                        value = match[0].decode(encoding)
                        if value in seen:
                            continue
                        road_hit = ROAD.search(value)
                        camera_hit = CAMERA.search(value)
                        other_hit = OTHER.search(value)
                        if not (road_hit or camera_hit or other_hit):
                            continue
                        seen.add(value)
                        row = f'{path.relative_to(ROOT)}\t0x{match.start():x}\t{encoding}\t{value}'
                        if road_hit:
                            print(row, file=road)
                        if camera_hit:
                            print(row, file=camera)
                        if other_hit:
                            print(row, file=evidence)
        saved_evidence(evidence)


if __name__ == '__main__':
    main()
