/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import { MediaUris } from '../src/main/ets/MediaUris';

describe('MediaUris', () => {
  it('remembers the local copy of an attachment by file id', () => {
    const uris: MediaUris = new MediaUris();
    uris.put(1001, 'file:///cache/a.jpg');
    expect(uris.uriOf(1001)).toBe('file:///cache/a.jpg');
    expect(uris.size).toBe(1);
  });

  it('reports an empty string for anything it has not seen', () => {
    const uris: MediaUris = new MediaUris();
    expect(uris.uriOf(undefined)).toBe('');
    expect(uris.uriOf(4242)).toBe('');
  });

  it('ignores unusable entries instead of storing them', () => {
    const uris: MediaUris = new MediaUris();
    uris.put(0, 'file:///cache/a.jpg');
    uris.put(-1, 'file:///cache/a.jpg');
    uris.put(7, '');
    expect(uris.size).toBe(0);
  });

  it('forgets a single entry', () => {
    const uris: MediaUris = new MediaUris();
    uris.put(1, 'file:///one');
    uris.put(2, 'file:///two');
    uris.forget(1);
    expect(uris.uriOf(1)).toBe('');
    expect(uris.uriOf(2)).toBe('file:///two');
  });
});