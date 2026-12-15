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

import { BytesReader, BytesWriter, ProtocolError } from './Bytes';

/**
 * Attachment kinds carried inside a message.
 *
 * Numbers are wire values: they must never be reordered or renumbered, only
 * appended, because older clients reject unknown kinds instead of guessing.
 */
export enum MediaKind {
  Photo = 1,
  Document = 2,
  Voice = 3,
  Video = 4
}

/** Bit flags in the media header: which optional fields are present. */
export const MEDIA_FLAG_DIMENSIONS: number = 1 << 0;
export const MEDIA_FLAG_DURATION: number = 1 << 1;
export const MEDIA_FLAG_THUMBNAIL: number = 1 << 2;
export const MEDIA_FLAGS_ALL: number =
  MEDIA_FLAG_DIMENSIONS | MEDIA_FLAG_DURATION | MEDIA_FLAG_THUMBNAIL;

/** Maximum accepted mime length; anything longer is a protocol violation. */
const MAX_MIME_LENGTH: number = 128;

/**
 * Attachment descriptor. The bytes themselves live on the file service; a
 * message only carries the reference plus enough metadata to render a bubble
 * before the download finishes.
 */
export interface MessageMedia {
  readonly kind: MediaKind;
  readonly fileId: number;
  readonly size: number;
  readonly mime: string;
  readonly width?: number;
  readonly height?: number;
  readonly durationMs?: number;
  readonly thumbFileId?: number;
}

export interface MediaOptions {
  readonly width?: number;
  readonly height?: number;
  readonly durationMs?: number;
  readonly thumbFileId?: number;
}

/** Rejects anything the codec would otherwise encode into an unusable frame. */
export function validateMedia(media: MessageMedia): void {
  if (media.kind !== MediaKind.Photo && media.kind !== MediaKind.Document &&
      media.kind !== MediaKind.Voice && media.kind !== MediaKind.Video) {
    throw new ProtocolError(`unknown media kind ${media.kind}`);
  }
  if (!Number.isSafeInteger(media.fileId) || media.fileId <= 0) {
    throw new ProtocolError(`invalid media file id ${media.fileId}`);
  }
  if (!Number.isSafeInteger(media.size) || media.size < 0) {
    throw new ProtocolError(`invalid media size ${media.size}`);
  }
  if (media.mime.length === 0 || media.mime.length > MAX_MIME_LENGTH) {
    throw new ProtocolError(`invalid media mime "${media.mime}"`);
  }
  const hasWidth: boolean = media.width !== undefined;
  const hasHeight: boolean = media.height !== undefined;
  if (hasWidth !== hasHeight) {
    throw new ProtocolError('media dimensions must be set or omitted together');
  }
  if (hasWidth && ((media.width as number) <= 0 || (media.height as number) <= 0)) {
    throw new ProtocolError('media dimensions must be positive');
  }
  if (media.durationMs !== undefined && media.durationMs < 0) {
    throw new ProtocolError('media duration must not be negative');
  }
  if (media.thumbFileId !== undefined && media.thumbFileId <= 0) {
    throw new ProtocolError('thumbnail file id must be positive');
  }
}

/** Builds a descriptor and validates it in one step. */
export function makeMedia(
  kind: MediaKind,
  fileId: number,
  size: number,
  mime: string,
  options?: MediaOptions
): MessageMedia {
  const media: MessageMedia = {
    kind,
    fileId,
    size,
    mime,
    width: options?.width,
    height: options?.height,
    durationMs: options?.durationMs,
    thumbFileId: options?.thumbFileId
  };
  validateMedia(media);
  return media;
}

/** Encodes the descriptor; the caller already wrote the message header. */
export function writeMedia(writer: BytesWriter, media: MessageMedia): void {
  validateMedia(media);
  let flags: number = 0;
  if (media.width !== undefined) {
    flags |= MEDIA_FLAG_DIMENSIONS;
  }
  if (media.durationMs !== undefined) {
    flags |= MEDIA_FLAG_DURATION;
  }
  if (media.thumbFileId !== undefined) {
    flags |= MEDIA_FLAG_THUMBNAIL;
  }

  writer.u8(media.kind);
  writer.u8(flags);
  writer.u32(media.fileId);
  writer.u32(media.size);
  writer.string(media.mime);
  if ((flags & MEDIA_FLAG_DIMENSIONS) !== 0) {
    writer.u32(media.width as number);
    writer.u32(media.height as number);
  }
  if ((flags & MEDIA_FLAG_DURATION) !== 0) {
    writer.u32(media.durationMs as number);
  }
  if ((flags & MEDIA_FLAG_THUMBNAIL) !== 0) {
    writer.u32(media.thumbFileId as number);
  }
}

/** Decodes the descriptor written by {@link writeMedia}. */
export function readMedia(reader: BytesReader): MessageMedia {
  const kindValue: number = reader.u8();
  if (kindValue !== MediaKind.Photo && kindValue !== MediaKind.Document &&
      kindValue !== MediaKind.Voice && kindValue !== MediaKind.Video) {
    throw new ProtocolError(`unknown media kind ${kindValue}`);
  }
  const flags: number = reader.u8();
  if ((flags & ~MEDIA_FLAGS_ALL) !== 0) {
    throw new ProtocolError(`unknown media flag bits ${flags}`);
  }

  const fileId: number = reader.u32();
  const size: number = reader.u32();
  const mime: string = reader.string();

  let width: number | undefined = undefined;
  let height: number | undefined = undefined;
  let durationMs: number | undefined = undefined;
  let thumbFileId: number | undefined = undefined;

  if ((flags & MEDIA_FLAG_DIMENSIONS) !== 0) {
    width = reader.u32();
    height = reader.u32();
  }
  if ((flags & MEDIA_FLAG_DURATION) !== 0) {
    durationMs = reader.u32();
  }
  if ((flags & MEDIA_FLAG_THUMBNAIL) !== 0) {
    thumbFileId = reader.u32();
  }

  const media: MessageMedia = { kind: kindValue, fileId, size, mime, width, height, durationMs, thumbFileId };
  validateMedia(media);
  return media;
}

/** One-line chat-list preview for an attachment. */
export function describeMedia(media: MessageMedia): string {
  switch (media.kind) {
    case MediaKind.Photo:
      return '[照片]';
    case MediaKind.Video:
      return '[视频]';
    case MediaKind.Voice:
      return '[语音]';
    case MediaKind.Document:
      return `[文件] ${media.mime}`;
    default:
      return '[附件]';
  }
}

/** Human readable byte count, used by bubble subtitles. */
export function formatBytes(size: number): string {
  if (size < 1024) {
    return `${size} B`;
  }
  const units: ReadonlyArray<string> = ['KB', 'MB', 'GB', 'TB'];
  let value: number = size / 1024;
  let unit: number = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  const rounded: string = value >= 10 ? value.toFixed(0) : value.toFixed(1);
  return `${rounded} ${units[unit]}`;
}

/** `m:ss` duration label for voice/video bubbles. */
export function formatDuration(durationMs: number): string {
  const totalSeconds: number = Math.max(0, Math.round(durationMs / 1000));
  const minutes: number = Math.floor(totalSeconds / 60);
  const seconds: number = totalSeconds % 60;
  return `${minutes}:${seconds < 10 ? '0' : ''}${seconds}`;
}