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
import {
  MediaKind,
  makeMedia,
  writeMedia
} from '../commons/core/src/main/ets/protocol/Media.ts';
import { Contact, searchContacts } from '../commons/core/src/main/ets/contacts/Contacts.ts';
import {
  SecretChatSession,
  advanceChain,
  deriveSessionKeys
} from '../commons/core/src/main/ets/crypto/ChainRatchet.ts';
import { encodeUtf8 as encodeSecretUtf8 } from '../commons/core/src/main/ets/protocol/Bytes.ts';
import { nodePrimitives, x25519Public, x25519Shared } from '../commons/core/test/support/node-primitives.ts';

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


interface MediaVector {
  readonly name: string;
  readonly kind: number;
  readonly fileId: number;
  readonly size: number;
  readonly mime: string;
  readonly width: number | null;
  readonly height: number | null;
  readonly durationMs: number | null;
  readonly thumbFileId: number | null;
  readonly expectedHex: string;
}

interface ContactQueryVector {
  readonly query: string;
  readonly expectedUserIds: number[];
}

interface ContactVectors {
  readonly directory: Contact[];
  readonly queries: ContactQueryVector[];
}

interface SecretStepVector {
  readonly counter: number;
  readonly messageKeyHex: string;
  readonly nextChainHex: string;
  readonly nonceHex: string;
  readonly aadHex: string;
  readonly plaintextHex: string;
  readonly ciphertextHex: string;
}

interface SecretVectors {
  readonly sessionId: number;
  readonly sharedSecretHex: string;
  readonly saltHex: string;
  readonly initiatorChainHex: string;
  readonly responderChainHex: string;
  readonly steps: SecretStepVector[];
  readonly x25519: {
    readonly aliceSecretHex: string;
    readonly alicePublicHex: string;
    readonly bobSecretHex: string;
    readonly bobPublicHex: string;
    readonly sharedHex: string;
  };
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


const mediaVectors: MediaVector[] = [
  {
    name: 'media-photo-with-thumb',
    kind: MediaKind.Photo,
    fileId: 42,
    size: 1_048_576,
    mime: 'image/jpeg',
    width: 1080,
    height: 1920,
    durationMs: null,
    thumbFileId: 43
  },
  {
    name: 'media-document-plain',
    kind: MediaKind.Document,
    fileId: 7,
    size: 4096,
    mime: 'application/pdf',
    width: null,
    height: null,
    durationMs: null,
    thumbFileId: null
  },
  {
    name: 'media-voice-duration',
    kind: MediaKind.Voice,
    fileId: 11,
    size: 65_536,
    mime: 'audio/ogg',
    width: null,
    height: null,
    durationMs: 12_500,
    thumbFileId: null
  },
  {
    name: 'media-video-full',
    kind: MediaKind.Video,
    fileId: 12,
    size: 52_428_800,
    mime: 'video/mp4',
    width: 1920,
    height: 1080,
    durationMs: 61_000,
    thumbFileId: 13
  }
].map((vector) => {
  const media = makeMedia(
    vector.kind,
    vector.fileId,
    vector.size,
    vector.mime,
    {
      width: vector.width ?? undefined,
      height: vector.height ?? undefined,
      durationMs: vector.durationMs ?? undefined,
      thumbFileId: vector.thumbFileId ?? undefined
    }
  );
  const writer = new BytesWriter();
  writeMedia(writer, media);
  return { ...vector, expectedHex: toHex(writer.toUint8Array()) };
});

const contactDirectory: Contact[] = [
  { userId: 1, displayName: 'Alice Wang', username: 'alice' },
  { userId: 2, displayName: 'Bob', username: 'bobby', phone: '+86 138 0013 8000' },
  { userId: 3, displayName: '张伟', username: 'zhangwei' },
  { userId: 4, displayName: 'Émilie Durand', username: 'emilie' },
  { userId: 5, displayName: 'Alice Zhang', username: 'azhang' },
  { userId: 6, displayName: 'Carol', username: 'carol_w' }
];

const contacts: ContactVectors = {
  directory: contactDirectory,
  queries: ['', 'ali', 'alice', 'bob', 'wang', 'aw', 'emilie', 'Émilie', '138 0013', 'carol_w', 'alwg', 'zzzzz'].map(
    (query) => ({
      query,
      expectedUserIds: searchContacts(contactDirectory, query).map((hit) => hit.contact.userId)
    })
  )
};

const secretShared: Uint8Array = Uint8Array.from({ length: 32 }, (_, index) => (7 + index) & 0xff);
const secretSalt: Uint8Array = Uint8Array.from({ length: 16 }, (_, index) => (3 + index) & 0xff);
const chains = deriveSessionKeys(secretShared, secretSalt, nodePrimitives);
const secretSession = SecretChatSession.fromSharedSecret(9, secretShared, secretSalt, 'initiator', nodePrimitives);
const secretPlaintexts: string[] = ['hgtp1 secret vector 0', 'hgtp1 secret vector 1', '中文密聊测试'];
let chainCursor: Uint8Array = chains.initiator;
const secretSteps: SecretStepVector[] = secretPlaintexts.map((plaintext) => {
  const step = advanceChain(chainCursor, nodePrimitives);
  chainCursor = step.nextChainKey;
  const envelope = secretSession.encrypt(encodeSecretUtf8(plaintext));
  return {
    counter: envelope.counter,
    messageKeyHex: toHex(step.messageKey),
    nextChainHex: toHex(step.nextChainKey),
    nonceHex: toHex(envelope.nonce),
    aadHex: toHex(
      Uint8Array.from([
        1,
        envelope.sessionId & 0xff,
        (envelope.sessionId >>> 8) & 0xff,
        (envelope.sessionId >>> 16) & 0xff,
        (envelope.sessionId >>> 24) & 0xff,
        envelope.counter & 0xff,
        (envelope.counter >>> 8) & 0xff,
        (envelope.counter >>> 16) & 0xff,
        (envelope.counter >>> 24) & 0xff
      ])
    ),
    plaintextHex: toHex(encodeSecretUtf8(plaintext)),
    ciphertextHex: toHex(envelope.ciphertext)
  };
});

const aliceSecret = fromHex('77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a');
const alicePublic = fromHex('8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a');
const bobSecret = fromHex('5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb');
const bobPublic = fromHex('de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f');

const secret: SecretVectors = {
  sessionId: 9,
  sharedSecretHex: toHex(secretShared),
  saltHex: toHex(secretSalt),
  initiatorChainHex: toHex(chains.initiator),
  responderChainHex: toHex(chains.responder),
  steps: secretSteps,
  x25519: {
    aliceSecretHex: toHex(aliceSecret),
    alicePublicHex: toHex(x25519Public(aliceSecret)),
    bobSecretHex: toHex(bobSecret),
    bobPublicHex: toHex(x25519Public(bobSecret)),
    sharedHex: toHex(x25519Shared(aliceSecret, bobPublic))
  }
};

const document = {
  version: 1,
  generatedBy: 'scripts/gen-protocol-vectors.mts',
  encodeFrames,
  utf8,
  varUints,
  msgIds,
  pts: ptsCases,
  media: mediaVectors,
  contacts,
  secret
};

const target = resolve(process.cwd(), 'spec/hgtp1-vectors.json');
mkdirSync(dirname(target), { recursive: true });
writeFileSync(target, `${JSON.stringify(document, null, 2)}\n`, 'utf8');
console.log(`wrote ${target}`);
console.log(
  `  ${encodeFrames.length} frames, ${utf8.length} utf8, ${varUints.length} varuint, ` +
    `${msgIds.length} msgid, ${ptsCases.length} pts, ${mediaVectors.length} media, ` +
    `${contacts.queries.length} contact queries, ${secretSteps.length} secret steps`
);