/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { BytesReader, BytesWriter, Logger, MsgId, MsgIdGenerator } from '@harmonygram/core';
import { FrameTransport, TransportError } from './Transport';
import { RetryPolicy } from './policy/RetryPolicy';

const TAG: string = 'RpcClient';

export interface RpcCall {
  readonly method: string;
  readonly payload: Uint8Array;
}

export interface RpcReply {
  readonly method: string;
  readonly payload: Uint8Array;
}

function sleep(milliseconds: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(resolve, milliseconds);
  });
}

/**
 * Unary request/response client: frames a call, correlates the reply, and
 * retries only what the policy marks as retryable.
 *
 * Retries are deliberately blind to application errors: a business rejection
 * carries `retryable = false` and is surfaced to the caller immediately so the
 * UI can render the real reason instead of a timeout.
 */
export class RpcClient {
  private readonly transport: FrameTransport;
  private readonly ids: MsgIdGenerator;
  private readonly policy: RetryPolicy;

  constructor(transport: FrameTransport, ids: MsgIdGenerator, policy: RetryPolicy) {
    this.transport = transport;
    this.ids = ids;
    this.policy = policy;
  }

  async invoke(call: RpcCall): Promise<RpcReply> {
    let attempt: number = 1;
    for (;;) {
      const requestId: MsgId = this.ids.next();
      try {
        const frame: Uint8Array = new BytesWriter()
          .msgId(requestId)
          .string(call.method)
          .bytesBlock(call.payload)
          .toUint8Array();
        const response: Uint8Array = await this.transport.send(frame);
        const reader: BytesReader = new BytesReader(response);
        const echoed: MsgId = reader.u64();
        const method: string = reader.string();
        if (echoed.hi !== requestId.hi || echoed.lo !== requestId.lo) {
          throw new TransportError('reply id does not match the request id', false);
        }
        return { method: method, payload: reader.bytesBlock() };
      } catch (error) {
        const failure: TransportError =
          error instanceof TransportError
            ? error
            : new TransportError(`rpc ${call.method} failed: ${String(error)}`, false);
        if (!failure.retryable || !this.policy.hasAttemptsLeft(attempt)) {
          Logger.error(TAG, `${call.method} failed after ${attempt} attempt(s): ${failure.message}`);
          throw failure;
        }
        const backoff: number = this.policy.delayFor(attempt, Math.random);
        Logger.warn(TAG, `${call.method} retry ${attempt} in ${backoff}ms: ${failure.message}`);
        await sleep(backoff);
        attempt++;
      }
    }
  }
}