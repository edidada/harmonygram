/*
 * Copyright 2026 The HarmonyGram Authors
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { describe, expect, it } from 'vitest';
import { BytesReader, BytesWriter, ProtocolError } from '../src/main/ets/protocol/Bytes';
import {
  MediaKind,
  MessageMedia,
  describeMedia,
  formatBytes,
  formatDuration,
  makeMedia,
  readMedia,
  writeMedia
} from '../src/main/ets/protocol/Media';

function roundTrip(media: MessageMedia): MessageMedia {
  const writer: BytesWriter = new BytesWriter();
  writeMedia(writer, media);
  return readMedia(new BytesReader(writer.toUint8Array()));
}

describe('media codec', () => {
  it('round-trips a photo with dimensions and thumbnail', () => {
    const media: MessageMedia = makeMedia(MediaKind.Photo, 42, 1_048_576, 'image/jpeg', {
      width: 1080,
      height: 1920,
      thumbFileId: 43
    });
    const decoded: MessageMedia = roundTrip(media);
    expect(decoded).toEqual(media);
  });

  it('round-trips a document without optional fields', () => {
    const media: MessageMedia = makeMedia(MediaKind.Document, 7, 4096, 'application/pdf');
    const decoded: MessageMedia = roundTrip(media);
    expect(decoded).toEqual(media);
    expect(decoded.width).toBeUndefined();
    expect(decoded.durationMs).toBeUndefined();
  });

  it('round-trips a voice note with duration only', () => {
    const media: MessageMedia = makeMedia(MediaKind.Voice, 11, 65_536, 'audio/ogg', { durationMs: 12_500 });
    expect(roundTrip(media).durationMs).toBe(12_500);
  });

  it('writes the documented header layout', () => {
    const writer: BytesWriter = new BytesWriter();
    writeMedia(writer, makeMedia(MediaKind.Photo, 0x0102_0304, 0x0a, 'image/png', { width: 1, height: 2 }));
    // kind=01 flags=01 fileId=04030201 size=0a000000 len=09 "image/png" w=01000000 h=02000000
    expect(Buffer.from(writer.toUint8Array()).toString('hex')).toBe(
      '0101' + '04030201' + '0a000000' + '09' + '696d6167652f706e67' + '01000000' + '02000000'
    );
  });

  it('rejects an unknown kind on encode', () => {
    expect(() => makeMedia(9 as MediaKind, 1, 1, 'x/y')).toThrow(ProtocolError);
  });

  it('rejects half-specified dimensions', () => {
    expect(() => makeMedia(MediaKind.Photo, 1, 1, 'image/png', { width: 10 })).toThrow(ProtocolError);
  });

  it('rejects an empty mime', () => {
    expect(() => makeMedia(MediaKind.Document, 1, 1, '')).toThrow(ProtocolError);
  });

  it('rejects a negative size', () => {
    expect(() => makeMedia(MediaKind.Document, 1, -1, 'text/plain')).toThrow(ProtocolError);
  });

  it('rejects unknown kind bytes on the wire', () => {
    const bytes: Uint8Array = new Uint8Array([9, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0x61]);
    expect(() => readMedia(new BytesReader(bytes))).toThrow(/unknown media kind/);
  });

  it('rejects unknown flag bits on the wire', () => {
    const writer: BytesWriter = new BytesWriter();
    writeMedia(writer, makeMedia(MediaKind.Document, 1, 1, 'text/plain'));
    const bytes: Uint8Array = writer.toUint8Array();
    bytes[1] = 0x80;
    expect(() => readMedia(new BytesReader(bytes))).toThrow(/unknown media flag/);
  });

  it('rejects a truncated descriptor', () => {
    const writer: BytesWriter = new BytesWriter();
    writeMedia(writer, makeMedia(MediaKind.Photo, 1, 1, 'image/png', { width: 4, height: 5 }));
    const truncated: Uint8Array = writer.toUint8Array().slice(0, 12);
    expect(() => readMedia(new BytesReader(truncated))).toThrow(ProtocolError);
  });
});

describe('media presentation', () => {
  it('describes each kind for the chat list', () => {
    expect(describeMedia(makeMedia(MediaKind.Photo, 1, 1, 'image/png'))).toBe('[照片]');
    expect(describeMedia(makeMedia(MediaKind.Video, 1, 1, 'video/mp4'))).toBe('[视频]');
    expect(describeMedia(makeMedia(MediaKind.Voice, 1, 1, 'audio/ogg'))).toBe('[语音]');
    expect(describeMedia(makeMedia(MediaKind.Document, 1, 1, 'application/pdf'))).toBe('[文件] application/pdf');
  });

  it('formats byte counts', () => {
    expect(formatBytes(0)).toBe('0 B');
    expect(formatBytes(999)).toBe('999 B');
    expect(formatBytes(1024)).toBe('1.0 KB');
    expect(formatBytes(1024 * 1024 * 3.5)).toBe('3.5 MB');
    expect(formatBytes(1024 * 1024 * 1024 * 12)).toBe('12 GB');
  });

  it('formats durations', () => {
    expect(formatDuration(0)).toBe('0:00');
    expect(formatDuration(9_400)).toBe('0:09');
    expect(formatDuration(65_000)).toBe('1:05');
    expect(formatDuration(600_000)).toBe('10:00');
  });
});