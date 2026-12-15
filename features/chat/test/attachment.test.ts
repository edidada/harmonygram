/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import { MediaKind } from '@harmonygram/core';
import {
  MAX_ATTACHMENT_BYTES,
  PickedFile,
  describeProblem,
  inferKind,
  inferMime,
  toMedia
} from '../src/main/ets/AttachmentController';

interface FileOverrides {
  uri?: string;
  mime?: string;
  width?: number;
  height?: number;
  durationMs?: number;
}

function file(size: number, overrides?: FileOverrides): PickedFile {
  const extra: FileOverrides = overrides === undefined ? {} : overrides;
  return {
    uri: extra.uri === undefined ? 'file:///data/storage/photo.jpg' : extra.uri,
    name: 'photo.jpg',
    mime: extra.mime === undefined ? '' : extra.mime,
    size: size,
    width: extra.width,
    height: extra.height,
    durationMs: extra.durationMs
  };
}

function named(name: string, size: number, overrides?: FileOverrides): PickedFile {
  const base: PickedFile = file(size, overrides);
  return {
    uri: base.uri,
    name: name,
    mime: base.mime,
    size: base.size,
    width: base.width,
    height: base.height,
    durationMs: base.durationMs
  };
}

describe('inferMime', () => {
  it('maps the extensions the picker actually returns', () => {
    expect(inferMime('a.JPG')).toBe('image/jpeg');
    expect(inferMime('b.opus')).toBe('audio/opus');
    expect(inferMime('c.hap')).toBe('application/vnd.harmonyos.hap');
  });

  it('falls back to octet-stream for unknown or missing extensions', () => {
    expect(inferMime('noext')).toBe('application/octet-stream');
    expect(inferMime('weird.xyz')).toBe('application/octet-stream');
    expect(inferMime('.hidden')).toBe('application/octet-stream');
  });
});

describe('inferKind', () => {
  it('classifies by mime family and defaults to document', () => {
    expect(inferKind('image/heic')).toBe(MediaKind.Photo);
    expect(inferKind('video/quicktime')).toBe(MediaKind.Video);
    expect(inferKind('audio/ogg')).toBe(MediaKind.Voice);
    expect(inferKind('application/pdf')).toBe(MediaKind.Document);
    expect(inferKind('application/octet-stream')).toBe(MediaKind.Document);
  });
});

describe('describeProblem', () => {
  it('accepts a normal file', () => {
    expect(describeProblem(file(1024))).toBeNull();
  });

  it('reports the four ways a pick can be unusable', () => {
    expect(describeProblem(file(1024, { uri: '' }))).toMatch(/地址/);
    expect(describeProblem(named('  ', 1024))).toMatch(/文件名/);
    expect(describeProblem(file(0))).toMatch(/大小/);
    expect(describeProblem(file(MAX_ATTACHMENT_BYTES + 1))).toMatch(/2 GB/);
  });
});

describe('toMedia', () => {
  it('keeps dimensions for photos', () => {
    const media = toMedia(file(1024, { width: 1280, height: 720 }), 42, 43);
    expect(media.kind).toBe(MediaKind.Photo);
    expect(media.width).toBe(1280);
    expect(media.thumbFileId).toBe(43);
    expect(media.mime).toBe('image/jpeg');
  });

  it('drops half a dimension pair rather than sending an invalid descriptor', () => {
    const media = toMedia(file(1024, { width: 1280 }), 42);
    expect(media.width).toBeUndefined();
    expect(media.height).toBeUndefined();
  });

  it('never attaches dimensions or thumbnails to a document', () => {
    const media = toMedia(
      named('report.pdf', 4096, { width: 800, height: 600, durationMs: 1000 }),
      7,
      8
    );
    expect(media.kind).toBe(MediaKind.Document);
    expect(media.width).toBeUndefined();
    expect(media.height).toBeUndefined();
    expect(media.durationMs).toBeUndefined();
    expect(media.thumbFileId).toBeUndefined();
  });

  it('keeps voice duration so the bubble can show a length', () => {
    const media = toMedia(named('voice.ogg', 2048, { mime: 'audio/ogg', durationMs: 9400 }), 9);
    expect(media.kind).toBe(MediaKind.Voice);
    expect(media.durationMs).toBe(9400);
  });

  it('throws the same reason the sheet would show', () => {
    expect(() => toMedia(file(0), 1)).toThrow(/大小/);
  });
});