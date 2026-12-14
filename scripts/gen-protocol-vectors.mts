/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

/**
 * Emits `spec/hgtp1-vectors.json` from the reference TypeScript implementation.
 *
 * The vectors are the contract between clients: the ArkTS core, the Swift core
 * and anything added later must reproduce these bytes exactly. Regenerate with
 * `npm run vectors`; CI fails when the committed file differs.
 */
import { writeFileSync, mkdirSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { BytesWriter, encodeUtf8 } from '../commons/core/src/main/ets/protocol/Bytes.ts';
import { MsgIdGenerator } from '../commons/core/src/main/ets/protocol/MsgId.ts';

interface EncodeVector {
  readonly name: string;
  readonly msgIdHi: number;
  readonly msgIdLo: number;
  readonly method: string;
  readonly payloadHex: string;
  readonly expectedHex: string;
}

interface Utf8Vector {
  readonly name: string;
  readonly text: string;
  readonly expectedHex: string;
}

interface VarUintVector {
  readonly name: string;
  readonly values: number[];
  readonly expectedHex: string;
}

interface MsgIdVector {
  readonly name: string;
  readonly nowMs: number[];
  readonly expected: { hi: number; lo: number }[];
}

interface PtsVector {
  readonly name: string;
  readonly initial: { pts: number; qts: number; seq: number; date: number };
  readonly envelopes: { seq: number; pts: number; ptsCount: number; qts: number; date: number }[];
  readonly outcomes: string[];
}

const toHex = (bytes: Uint8Array): string =>
  Array.from(bytes)
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');

const fromHex = (hex: string): Uint8Array =>
  Uint8Array.from(hex.match(/.{2}/g)?.map((pair) => parseInt(pair, 16)) ?? []);

function frame(msgIdHi: number, msgIdLo: number, method: string, payloadHex: string): Uint8Array {
  return new BytesWriter()
    .u64(msgIdHi, msgIdLo)
    .string(method)
    .bytesBlock(fromHex(payloadHex))
    .toUint8Array();
}

const encodeFrames: EncodeVector[] = [
  {
    name: 'frame-empty-payload',
    msgIdHi: 1,
    msgIdLo: 4,
    method: 'ping',
    payloadHex: '',
    expectedHex: toHex(frame(1, 4, 'ping', ''))
  },
  {
    name: 'frame-auth-send-code',
    msgIdHi: 0x01020304,
    msgIdLo: 0x05060708,
    method: 'auth.sendCode',
    payloadHex: '0b3133383030313338303030',
    expectedHex: toHex(frame(0x01020304, 0x05060708, 'auth.sendCode', '0b3133383030313338303030'))
  },
  {
    name: 'frame-large-payload',
    msgIdHi: 1797323520,
    msgIdLo: 128,
    method: 'messages.sendMessage.2',
    payloadHex: '00ff10aabbccddeeff'.repeat(8),
    expectedHex: toHex(
      frame(1797323520, 128, 'messages.sendMessage.2', '00ff10aabbccddeeff'.repeat(8))
    )
  }
];

const utf8Texts: string[] = ['', 'ascii', '中文消息', 'Grüße', 'emoji 🎉'];
const utf8: Utf8Vector[] = utf8Texts.map((text, index) => ({
  name: `utf8-${index}`,
  text,
  expectedHex: toHex(encodeUtf8(text))
}));

const varUintGroups: { name: string; values: number[] }[] = [
  { name: 'varuint-small', values: [0, 1, 127] },
  { name: 'varuint-boundaries', values: [128, 16383, 16384, 2097151, 2097152] },
  { name: 'varuint-wide', values: [2 ** 31, 2 ** 40, 2 ** 53 - 1] }
];
const varUints: VarUintVector[] = varUintGroups.map((group) => {
  const writer = new BytesWriter();
  for (const value of group.values) {
    writer.varUint(value);
  }
  return { name: group.name, values: group.values, expectedHex: toHex(writer.toUint8Array()) };
});

const msgIdCases: { name: string; nowMs: number[] }[] = [
  { name: 'msgid-same-second', nowMs: [1797323520000, 1797323520000, 1797323520999] },
  { name: 'msgid-second-rollover', nowMs: [1797323520000, 1797323521000, 1797323521000] },
  { name: 'msgid-distinct-devices', nowMs: [1797323600000, 1797323600000, 1797323600000, 1797323600000] }
];
const msgIds: MsgIdVector[] = msgIdCases.map((testCase) => {
  let index = 0;
  const generator = new MsgIdGenerator(() => testCase.nowMs[Math.min(index, testCase.nowMs.length - 1)]);
  const expected = testCase.nowMs.map((_, position) => {
    index = position;
    const id = generator.next();
    return { hi: id.hi, lo: id.lo };
  });
  return { name: testCase.name, nowMs: testCase.nowMs, expected };
});

const ptsCases: PtsVector[] = [
  {
    name: 'pts-in-order',
    initial: { pts: 100, qts: 0, seq: 5, date: 0 },
    envelopes: [{ seq: 6, pts: 103, ptsCount: 3, qts: 0, date: 10 }],
    outcomes: ['applied']
  },
  {
    name: 'pts-gap',
    initial: { pts: 100, qts: 0, seq: 5, date: 0 },
    envelopes: [{ seq: 6, pts: 110, ptsCount: 3, qts: 0, date: 10 }],
    outcomes: ['pts-gap']
  },
  {
    name: 'pts-duplicate-and-seq-gap',
    initial: { pts: 100, qts: 0, seq: 5, date: 0 },
    envelopes: [
      { seq: 6, pts: 101, ptsCount: 1, qts: 0, date: 10 },
      { seq: 6, pts: 101, ptsCount: 1, qts: 0, date: 11 },
      { seq: 9, pts: 102, ptsCount: 1, qts: 0, date: 12 }
    ],
    outcomes: ['applied', 'duplicate', 'seq-gap']
  }
];

const document = {
  version: 1,
  generatedBy: 'scripts/gen-protocol-vectors.mts',
  encodeFrames,
  utf8,
  varUints,
  msgIds,
  pts: ptsCases
};

const target = resolve(process.cwd(), 'spec/hgtp1-vectors.json');
mkdirSync(dirname(target), { recursive: true });
writeFileSync(target, `${JSON.stringify(document, null, 2)}\n`, 'utf8');
console.log(`wrote ${target}`);
console.log(
  `  ${encodeFrames.length} frames, ${utf8.length} utf8, ${varUints.length} varuint, ` +
    `${msgIds.length} msgid, ${ptsCases.length} pts case(s)`
);