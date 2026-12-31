// Copyright 2026 Vladimir N. Silyaev
// SPDX-License-Identifier: Apache-2.0

// The cases of js_bench.ml on the upstream TypeScript runtime.
import * as flatbuffers from 'flatbuffers';
import {Bar} from './gen/benchmarks-flatbuffers/bar.js';
import {Enum} from './gen/benchmarks-flatbuffers/enum.js';
import {FooBar} from './gen/benchmarks-flatbuffers/foo-bar.js';
import {FooBarContainer} from './gen/benchmarks-flatbuffers/foo-bar-container.js';
import {Root} from './gen/root.js';
import {Vec3} from './gen/vec3.js';
import {Monster} from './gen/my-game/example/monster.js';

declare const process: {cpuUsage(): {user: number, system: number}};

let sink: unknown;

function time(f: () => unknown, n: number): number {
  const start = process.cpuUsage();
  for (let i = 0; i < n; i++) sink = f();
  const end = process.cpuUsage();
  return (end.user - start.user + end.system - start.system) / 1e6;
}

function bench(name: string, f: () => unknown) {
  let n = 1;
  while (time(f, n) < 0.1) n *= 2;
  let best = Infinity;
  for (let i = 0; i < 5; i++) best = Math.min(best, time(f, n));
  console.log(name.padEnd(16) + (best * 1e9 / n).toFixed(1).padStart(13) + ' ns');
}

const fb = new flatbuffers.Builder(1024);

function fbWrite(): Uint8Array {
  fb.clear();
  const vec = [0, 1, 2].map((i) => {
    const name = fb.createString('Hello, world!');
    FooBar.startFooBar(fb);
    FooBar.addSibling(fb, Bar.createBar(
        fb, BigInt('0xABADCAFEABADCAFE') + BigInt(i), 10000 + i, 64 + i,
        1000000 + i, 123456 + i, 3.14159 + i, 10000 + i));
    FooBar.addName(fb, name);
    FooBar.addRating(fb, 3.1415432432445543543 + i);
    FooBar.addPostfix(fb, 33 + i);
    return FooBar.endFooBar(fb);
  });
  const location = fb.createString('http://google.com/flatbuffers/');
  const list = FooBarContainer.createListVector(fb, vec);
  FooBarContainer.startFooBarContainer(fb);
  FooBarContainer.addList(fb, list);
  FooBarContainer.addInitialized(fb, true);
  FooBarContainer.addFruit(fb, Enum.Bananas);
  FooBarContainer.addLocation(fb, location);
  fb.finish(FooBarContainer.endFooBarContainer(fb));
  return fb.asUint8Array().slice();
}

function fbUse(c: FooBarContainer): number {
  let sum = Number(c.initialized());
  sum += c.location()!.length;
  sum += c.fruit();
  for (let i = 0; i < c.listLength(); i++) {
    const foobar = c.list(i)!;
    sum += foobar.name()!.length;
    sum += foobar.postfix();
    sum += Math.trunc(foobar.rating());
    const bar = foobar.sibling()!;
    sum += Math.trunc(bar.ratio());
    sum += bar.size();
    sum += bar.time();
    const foo = bar.parent()!;
    sum += foo.count();
    sum += Number(foo.id());
    sum += foo.length();
    sum += foo.prefix();
  }
  return sum;
}

const load = (bytes: Uint8Array) => new flatbuffers.ByteBuffer(bytes);

const doubles = Array.from({length: 1000}, (_, i) => i * 1.25);
const bytes4k = Array.from({length: 4096}, (_, i) => i & 0xff);
const longString = Array.from(
    {length: 65536}, (_, i) => String.fromCharCode(32 + i % 95)).join('');
const shortStrings = Array.from({length: 100}, (_, i) => 'string number ' + i);

const sb = new flatbuffers.Builder(1 << 17);

function monster(add: () => () => void, name = 'bench'): Uint8Array {
  sb.clear();
  const offset = sb.createString(name);
  const last = add();
  Monster.startMonster(sb);
  Monster.addName(sb, offset);
  last();
  Monster.finishMonsterBuffer(sb, Monster.endMonster(sb));
  return sb.asUint8Array().slice();
}

function monsterCase(name: string, add: () => () => void): Monster {
  bench(name + ' write', () => monster(add));
  return Monster.getRootAsMonster(load(monster(add)));
}

console.log('backend upstream TypeScript');
const container = FooBarContainer.getRootAsFooBarContainer(load(fbWrite()));
bench('fb read', () => fbUse(container));
bench('fb write', fbWrite);

let m = monsterCase('double', () => {
  const v = Monster.createVectorOfDoublesVector(sb, doubles);
  return () => Monster.addVectorOfDoubles(sb, v);
});
bench('double read', () => {
  let sum = 0;
  for (let i = 0; i < m.vectorOfDoublesLength(); i++) {
    sum += m.vectorOfDoubles(i)!;
  }
  return sum;
});

const ubytes = monsterCase('ubyte', () => {
  const v = Monster.createInventoryVector(sb, bytes4k);
  return () => Monster.addInventory(sb, v);
});
bench('ubyte read', () => {
  let sum = 0;
  for (let i = 0; i < ubytes.inventoryLength(); i++) sum += ubytes.inventory(i)!;
  return sum;
});

const strings = monsterCase('strings', () => {
  const v = Monster.createTestarrayofstringVector(
      sb, shortStrings.map((s) => sb.createString(s)));
  return () => Monster.addTestarrayofstring(sb, v);
});
bench('strings read', () => {
  let sum = 0;
  for (let i = 0; i < strings.testarrayofstringLength(); i++) {
    sum += strings.testarrayofstring(i).length;
  }
  return sum;
});

const long = () => monster(() => () => {}, longString);
const longMonster = Monster.getRootAsMonster(load(long()));
bench('64k string read', () => longMonster.name()!.length);
bench('64k string write', long);

const vb = new flatbuffers.Builder(1 << 14);
function floats(): Uint8Array {
  vb.clear();
  Root.startVecsVector(vb, 1000);
  for (let i = 999; i >= 0; i--) Vec3.createVec3(vb, i, i + 0.5, i + 0.25);
  const v = vb.endVector();
  Root.startRoot(vb);
  Root.addVecs(vb, v);
  vb.finish(Root.endRoot(vb));
  return vb.asUint8Array().slice();
}
const root = Root.getRootAsRoot(load(floats()));
const vec3 = new Vec3();
bench('float read', () => {
  let sum = 0;
  for (let i = 0; i < root.vecsLength(); i++) {
    const e = root.vecs(i, vec3)!;
    sum += e.x() + e.y() + e.z();
  }
  return sum;
});
bench('float write', floats);
