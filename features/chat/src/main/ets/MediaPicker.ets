/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { picker, fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '@harmonygram/core';
import { PickedFile, inferMime } from './AttachmentController';

const TAG: string = 'MediaPicker';

/**
 * Platform file access for the attachment sheet.
 *
 * This is the only place in the chat feature that touches `@ohos`/`@kit` APIs.
 * Everything downstream — kind inference, size validation, descriptor
 * construction — lives in `AttachmentController`, which is plain TypeScript and
 * therefore unit-tested on every push. The split exists because picker APIs
 * cannot be exercised off-device; keeping the untestable part this small is the
 * whole point.
 *
 * Every method returns `null` for "user cancelled" and never throws into the
 * UI: a denied permission and a cancelled dialog look the same to the person
 * holding the phone, and neither should be an error dialog.
 */
export class MediaPicker {
  /** Photos and videos; the sheet's "照片" and "视频" entries both land here. */
  static async pickImageOrVideo(acceptVideo: boolean): Promise<PickedFile | null> {
    try {
      const options: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      options.MIMEType = acceptVideo
        ? photoAccessHelper.PhotoViewMIMETypes.IMAGE_VIDEO_TYPE
        : photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = 1;
      const result: photoAccessHelper.PhotoSelectResult =
        await new photoAccessHelper.PhotoViewPicker().select(options);
      if (result.photoUris.length === 0) {
        return null;
      }
      return await MediaPicker.describe(result.photoUris[0]);
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      Logger.warn(TAG, `photo pick failed: ${failure.message}`);
      return null;
    }
  }

  /** Any file; the kind is decided from the resulting mime type. */
  static async pickDocument(): Promise<PickedFile | null> {
    try {
      const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      const uris: string[] = await new picker.DocumentViewPicker().select(options);
      if (uris.length === 0) {
        return null;
      }
      return await MediaPicker.describe(uris[0]);
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      Logger.warn(TAG, `document pick failed: ${failure.message}`);
      return null;
    }
  }

  /**
   * Reads what the descriptor needs from a local uri.
   *
   * Dimensions come from the image decoder and are best-effort: a corrupt
   * header must still produce a sendable file, just without a size hint.
   */
  private static async describe(uri: string): Promise<PickedFile | null> {
    const name: string = MediaPicker.nameOf(uri);
    const mime: string = inferMime(name);
    let size: number = 0;
    try {
      size = fs.statSync(uri).size;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      Logger.warn(TAG, `stat failed for ${name}: ${failure.message}`);
      return null;
    }
    const dimensions: image.Size | null = mime.startsWith('image/')
      ? MediaPicker.dimensionsOf(uri)
      : null;
    return {
      uri: uri,
      name: name,
      mime: mime,
      size: size,
      width: dimensions === null ? undefined : dimensions.width,
      height: dimensions === null ? undefined : dimensions.height
    };
  }

  private static nameOf(uri: string): string {
    const slash: number = uri.lastIndexOf('/');
    const raw: string = slash < 0 ? uri : uri.slice(slash + 1);
    // Media library uris sometimes carry a query string; the file name does not.
    const query: number = raw.indexOf('?');
    return query < 0 ? raw : raw.slice(0, query);
  }

  private static dimensionsOf(uri: string): image.Size | null {
    let file: fs.File | null = null;
    let source: image.ImageSource | null = null;
    try {
      file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      source = image.createImageSource(file.fd);
      const info: image.ImageInfo = source.getImageInfoSync();
      return info.size;
    } catch (error) {
      const failure: BusinessError = error as BusinessError;
      Logger.debug(TAG, `image size unavailable: ${failure.message}`);
      return null;
    } finally {
      if (source !== null) {
        source.release();
      }
      if (file !== null) {
        fs.closeSync(file);
      }
    }
  }
}