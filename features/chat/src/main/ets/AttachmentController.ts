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

import { MediaKind, MessageMedia, makeMedia } from '@harmonygram/core';

/**
 * What the platform picker hands back.
 *
 * `uri` is a local reference (`file://...`) the upload layer turns into a file
 * service id; nothing about it goes on the wire, so it is not part of
 * {@link MessageMedia}.
 */
export interface PickedFile {
  readonly uri: string;
  readonly name: string;
  readonly mime: string;
  readonly size: number;
  readonly width?: number;
  readonly height?: number;
  readonly durationMs?: number;
}

/** Hard ceiling for one attachment; the file service rejects bigger uploads. */
export const MAX_ATTACHMENT_BYTES: number = 2 * 1024 * 1024 * 1024;

const EXTENSION_MIME: ReadonlyArray<string> = [
  'jpg:image/jpeg',
  'jpeg:image/jpeg',
  'png:image/png',
  'gif:image/gif',
  'webp:image/webp',
  'heic:image/heic',
  'mp4:video/mp4',
  'mov:video/quicktime',
  'webm:video/webm',
  'm4a:audio/mp4',
  'mp3:audio/mpeg',
  'ogg:audio/ogg',
  'opus:audio/opus',
  'amr:audio/amr',
  'pdf:application/pdf',
  'txt:text/plain',
  'zip:application/zip',
  'apk:application/vnd.android.package-archive',
  'hap:application/vnd.harmonyos.hap'
];

const DEFAULT_MIME: string = 'application/octet-stream';

function extensionOf(name: string): string {
  const dot: number = name.lastIndexOf('.');
  return dot < 0 ? '' : name.slice(dot + 1).toLowerCase();
}

/** Mime type from the file extension; the picker often does not supply one. */
export function inferMime(name: string): string {
  const extension: string = extensionOf(name);
  for (const entry of EXTENSION_MIME) {
    const separator: number = entry.indexOf(':');
    if (entry.slice(0, separator) === extension) {
      return entry.slice(separator + 1);
    }
  }
  return DEFAULT_MIME;
}

/** Maps a mime type onto the wire kind. Unknown types are documents. */
export function inferKind(mime: string): MediaKind {
  if (mime.startsWith('image/')) {
    return MediaKind.Photo;
  }
  if (mime.startsWith('video/')) {
    return MediaKind.Video;
  }
  if (mime.startsWith('audio/')) {
    return MediaKind.Voice;
  }
  return MediaKind.Document;
}

/**
 * Why this file cannot be attached, or `null` when it can.
 *
 * Returning a reason instead of throwing keeps the caller in control: the
 * picker cancels by returning `null` for every branch, and the sheet shows the
 * reason inline rather than as a crash.
 */
export function describeProblem(file: PickedFile): string | null {
  if (file.uri.length === 0) {
    return '没有拿到文件地址';
  }
  if (file.name.trim().length === 0) {
    return '文件名是空的';
  }
  if (!Number.isSafeInteger(file.size) || file.size <= 0) {
    return '文件大小异常';
  }
  if (file.size > MAX_ATTACHMENT_BYTES) {
    return '文件超过 2 GB，暂不支持';
  }
  return null;
}

/**
 * Builds the wire descriptor for a picked file.
 *
 * Dimensions are only kept for photos and videos: a document with a width is
 * a decoding bug upstream, and the codec would happily transmit it.
 */
export function toMedia(file: PickedFile, fileId: number, thumbFileId?: number): MessageMedia {
  const problem: string | null = describeProblem(file);
  if (problem !== null) {
    throw new Error(problem);
  }
  const mime: string = file.mime.length > 0 ? file.mime : inferMime(file.name);
  const kind: MediaKind = inferKind(mime);
  const keepsDimensions: boolean = kind === MediaKind.Photo || kind === MediaKind.Video;
  const width: number | undefined =
    keepsDimensions && file.width !== undefined && file.width > 0 ? file.width : undefined;
  const height: number | undefined =
    keepsDimensions && file.height !== undefined && file.height > 0 ? file.height : undefined;
  const hasBoth: boolean = width !== undefined && height !== undefined;
  return makeMedia(kind, fileId, file.size, mime, {
    width: hasBoth ? width : undefined,
    height: hasBoth ? height : undefined,
    durationMs: kind === MediaKind.Document ? undefined : file.durationMs,
    thumbFileId: kind === MediaKind.Document ? undefined : thumbFileId
  });
}