/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

/**
 * Local copies of attachments, keyed by the protocol's `fileId`.
 *
 * A message only ever carries a `fileId`; the bytes live on the file service
 * (or, before upload, in the picker's cache). Rendering needs a mapping back to
 * something the device can open, and that mapping is per-device and throwaway —
 * which is exactly why it is a side table instead of a protocol field.
 *
 * Deliberately not reactive: the page re-renders when the message list changes,
 * and a fresh `put` happens before the send that triggers that change.
 */
export class MediaUris {
  private readonly byFileId: Map<number, string> = new Map<number, string>();

  put(fileId: number, uri: string): void {
    if (fileId <= 0 || uri.length === 0) {
      return;
    }
    this.byFileId.set(fileId, uri);
  }

  /** Empty string when this device has no local copy. */
  uriOf(fileId: number | undefined): string {
    if (fileId === undefined) {
      return '';
    }
    const uri: string | undefined = this.byFileId.get(fileId);
    return uri === undefined ? '' : uri;
  }

  forget(fileId: number): void {
    this.byFileId.delete(fileId);
  }

  /** Number of cached entries; used by tests and the debug overlay. */
  get size(): number {
    return this.byFileId.size;
  }
}