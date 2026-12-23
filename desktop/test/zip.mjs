// A game archive written by hand, stored without compression.
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';
import { crc32, deflateSync } from 'node:zlib';

export function zip(path, files) {
  const parts = [];
  const central = [];
  let at = 0;
  for (const [name, data] of files) {
    const n = Buffer.from(name);
    const d = Buffer.from(data);
    const h = Buffer.alloc(26);
    h.writeUInt16LE(20, 0);
    h.writeUInt16LE(0x5a21, 8);
    h.writeUInt32LE(crc32(d), 10);
    h.writeUInt32LE(d.length, 14);
    h.writeUInt32LE(d.length, 18);
    h.writeUInt16LE(n.length, 22);
    parts.push(Buffer.from('PK\x03\x04', 'latin1'), h, n, d);
    const tail = Buffer.alloc(14);
    tail.writeUInt32LE(at, 10);
    central.push(Buffer.from('PK\x01\x02\x14\x00', 'latin1'), h, tail, n);
    at += 30 + n.length + d.length;
  }
  const dir = Buffer.concat(central);
  const end = Buffer.alloc(22);
  end.write('PK\x05\x06', 'latin1');
  end.writeUInt16LE(files.length, 8);
  end.writeUInt16LE(files.length, 10);
  end.writeUInt32LE(dir.length, 12);
  end.writeUInt32LE(at, 16);
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, Buffer.concat([...parts, dir, end]));
  return path;
}

/** Scripts.rxdata with one script. */
export const scripts = (code) => {
  const z = deflateSync(Buffer.from(code));
  const n = z.length < 123 ? [z.length + 5] : z.length < 256 ? [1, z.length] : [2, z.length & 255, z.length >> 8];
  return Buffer.concat([Buffer.from([4, 8, 0x5b, 6, 0x5b, 8, 0x69, 6, 0x22, 6, 0x61, 0x22, ...n]), z]);
};
