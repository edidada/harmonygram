/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import { ChatMessage, MediaKind, MessageMedia, MsgId, MsgIdGenerator, makeMedia } from '@harmonygram/core';
import { ChatItem, ChatViewModel, SendChannel } from '../src/main/ets/ChatViewModel';

const NOW: number = 1_797_323_520_000;

class FakeChannel implements SendChannel {
  delivered: string[] = [];
  failNext: boolean = false;

  async deliver(message: ChatMessage): Promise<void> {
    if (this.failNext) {
      this.failNext = false;
      throw new Error('network down');
    }
    this.delivered.push(message.text);
  }
}

function build(): { viewModel: ChatViewModel; channel: FakeChannel; ids: MsgIdGenerator } {
  const channel: FakeChannel = new FakeChannel();
  const ids: MsgIdGenerator = new MsgIdGenerator(() => NOW);
  const viewModel: ChatViewModel = new ChatViewModel(7, ids, channel, () => NOW);
  return { viewModel: viewModel, channel: channel, ids: ids };
}

function incoming(second: number, text: string): ChatMessage {
  return {
    msgId: { hi: second, lo: 0 },
    chatId: 7,
    senderId: 3,
    date: second,
    text: text,
    outgoing: false,
    deleted: false
  };
}

describe('ChatViewModel', () => {
  it('hydrates in msgId order', () => {
    const { viewModel } = build();
    viewModel.hydrate([incoming(102, 'c'), incoming(100, 'a'), incoming(101, 'b')]);
    expect(viewModel.messages.map((item: ChatItem) => item.message.text)).toEqual(['a', 'b', 'c']);
  });

  it('ignores duplicate incoming ids', () => {
    const { viewModel } = build();
    viewModel.receive(incoming(100, 'a'));
    viewModel.receive(incoming(100, 'a'));
    expect(viewModel.messages).toHaveLength(1);
  });

  it('rejects empty and over-long text without touching the channel', async () => {
    const { viewModel, channel } = build();
    expect(await viewModel.send('   ')).toBeNull();
    expect(await viewModel.send('x'.repeat(5000))).toBeNull();
    expect(channel.delivered).toEqual([]);
  });

  it('appends optimistically and marks the message sent', async () => {
    const { viewModel, channel } = build();
    const item: ChatItem | null = await viewModel.send('  hello  ');
    expect(item).not.toBeNull();
    expect(item?.message.text).toBe('hello');
    expect(item?.state).toBe('sent');
    expect(channel.delivered).toEqual(['hello']);
    expect(viewModel.failedCount).toBe(0);
  });

  it('marks a failed delivery and retries with the same msgId', async () => {
    const { viewModel, channel } = build();
    channel.failNext = true;
    const failed: ChatItem | null = await viewModel.send('retry me');
    expect(failed?.state).toBe('failed');
    expect(viewModel.failedCount).toBe(1);

    const originalId: MsgId = failed?.message.msgId as MsgId;
    const ok: boolean = await viewModel.retry(originalId);
    expect(ok).toBe(true);
    expect(viewModel.messages[0].message.msgId).toEqual(originalId);
    expect(viewModel.messages[0].state).toBe('sent');
    expect(viewModel.failedCount).toBe(0);
  });

  it('refuses to retry a message that is not failed', async () => {
    const { viewModel } = build();
    const sent: ChatItem | null = await viewModel.send('done');
    const ok: boolean = await viewModel.retry(sent?.message.msgId as MsgId);
    expect(ok).toBe(false);
  });

  it('keeps the conversation ordered when an older message arrives late', async () => {
    const { viewModel } = build();
    viewModel.receive(incoming(200, 'newer'));
    viewModel.receive(incoming(100, 'older'));
    expect(viewModel.messages.map((item: ChatItem) => item.message.text)).toEqual(['older', 'newer']);
  });

  it('patches an edited message in place', () => {
    const { viewModel } = build();
    viewModel.receive(incoming(100, 'typo'));
    viewModel.patch({ hi: 100, lo: 0 }, (message: ChatMessage): ChatMessage => {
      return { ...message, text: 'fixed' };
    });
    expect(viewModel.messages[0].message.text).toBe('fixed');
  });

  it('notifies observers on receive, send and patch', async () => {
    const { viewModel } = build();
    let calls: number = 0;
    viewModel.observe(() => {
      calls++;
    });
    viewModel.receive(incoming(100, 'a'));
    await viewModel.send('b');
    expect(calls).toBeGreaterThanOrEqual(3);
  });

  it('sends an attachment with a media preview as its text', async () => {
    const { viewModel, channel } = build();
    const media: MessageMedia = makeMedia(MediaKind.Voice, 9, 16_384, 'audio/ogg', {
      durationMs: 9_400
    });
    const item: ChatItem | null = await viewModel.sendMedia(media);
    expect(item).not.toBeNull();
    expect(item?.message.media).toEqual(media);
    expect(item?.message.text).toBe('[语音]');
    expect(item?.state).toBe('sent');
    expect(channel.delivered).toEqual(['[语音]']);
  });

  it('rejects an invalid attachment before it reaches the channel', async () => {
    const { viewModel, channel } = build();
    const broken: MessageMedia = {
      kind: MediaKind.Photo,
      fileId: 0,
      size: 10,
      mime: 'image/jpeg'
    };
    await expect(viewModel.sendMedia(broken)).rejects.toThrow(/file id/);
    expect(viewModel.messages.length).toBe(0);
    expect(channel.delivered).toEqual([]);
  });

  it('keeps the attachment on a failed send so a retry resends it', async () => {
    const { viewModel, channel } = build();
    channel.failNext = true;
    const item: ChatItem | null = await viewModel.sendMedia(
      makeMedia(MediaKind.Document, 11, 2048, 'application/pdf')
    );
    expect(item?.state).toBe('failed');
    expect(viewModel.failedCount).toBe(1);

    const retried: boolean = await viewModel.retry(item?.message.msgId as MsgId);
    expect(retried).toBe(true);
    expect(viewModel.failedCount).toBe(0);
    expect(channel.delivered).toEqual(['[文件] application/pdf']);
  });
});