/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { webSocket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '@harmonygram/core';
import { FrameTransport, TransportError } from './Transport';

const TAG: string = 'WsTransport';

interface PendingFrame {
  readonly resolve: (frame: Uint8Array) => void;
  readonly reject: (error: TransportError) => void;
}

/**
 * WebSocket carrier for the update stream.
 *
 * Exactly one outstanding request is kept on the wire: HGTP is a
 * request/response protocol per session, which keeps ordering deterministic and
 * makes the pending queue a single slot instead of a map.
 */
export class WsTransport implements FrameTransport {
  private readonly url: string;
  private socket: webSocket.WebSocket | null = null;
  private pending: PendingFrame | null = null;
  private connected: boolean = false;

  constructor(url: string) {
    this.url = url;
  }

  async connect(): Promise<void> {
    if (this.connected) {
      return;
    }
    const socket: webSocket.WebSocket = webSocket.createWebSocket();
    this.socket = socket;
    socket.on('open', () => {
      this.connected = true;
      Logger.info(TAG, 'update channel open');
    });
    socket.on('message', (error: BusinessError, data: string | ArrayBuffer) => {
      if (error) {
        this.failPending(new TransportError(`socket message error: ${error.message}`, true));
        return;
      }
      const frame: Uint8Array =
        typeof data === 'string' ? new Uint8Array() : new Uint8Array(data as ArrayBuffer);
      const slot: PendingFrame | null = this.pending;
      this.pending = null;
      if (slot !== null) {
        slot.resolve(frame);
      }
    });
    socket.on('close', () => {
      this.connected = false;
      this.failPending(new TransportError('update channel closed', true));
    });
    await socket.connect(this.url);
  }

  async send(payload: Uint8Array): Promise<Uint8Array> {
    if (!this.connected || this.socket === null) {
      await this.connect();
    }
    const socket: webSocket.WebSocket = this.socket as webSocket.WebSocket;
    return new Promise<Uint8Array>((resolve: (frame: Uint8Array) => void, reject: (error: TransportError) => void) => {
      if (this.pending !== null) {
        reject(new TransportError('concurrent frame on a single-slot channel', false));
        return;
      }
      this.pending = {
        resolve: (frame: Uint8Array): void => {
          resolve(frame);
        },
        reject: (error: TransportError): void => {
          reject(error);
        }
      };
      socket.send(payload.buffer as ArrayBuffer, (error: BusinessError) => {
        if (error) {
          const slot: PendingFrame | null = this.pending;
          this.pending = null;
          if (slot !== null) {
            slot.reject(new TransportError(`socket send failed: ${error.message}`, true));
          }
        }
      });
    });
  }

  close(): void {
    const socket: webSocket.WebSocket | null = this.socket;
    this.socket = null;
    this.connected = false;
    this.failPending(new TransportError('transport closed by caller', false));
    if (socket !== null) {
      socket.close({ code: 1000, reason: 'client shutdown' });
    }
  }

  private failPending(error: TransportError): void {
    const slot: PendingFrame | null = this.pending;
    this.pending = null;
    if (slot !== null) {
      slot.reject(error);
    }
  }
}