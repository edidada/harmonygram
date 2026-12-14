/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import {
  formatBadge,
  formatBubbleTime,
  formatListTime,
  initialsOf
} from '../src/main/ets/format/TimeFormat';

// 2026-12-15 14:32:00 UTC+8, expressed as Unix seconds.
const NOW: number = 1797323520;

describe('formatListTime', () => {
  it('renders HH:mm for the same day', () => {
    expect(formatListTime(NOW - 60 * 30, NOW)).toMatch(/^\d{2}:\d{2}$/);
  });

  it('renders 昨天 for the previous day', () => {
    expect(formatListTime(NOW - 86400, NOW)).toBe('昨天');
  });

  it('renders M/D inside the week', () => {
    expect(formatListTime(NOW - 86400 * 3, NOW)).toMatch(/^\d{1,2}\/\d{1,2}$/);
  });

  it('renders YYYY/M/D beyond the week', () => {
    expect(formatListTime(NOW - 86400 * 40, NOW)).toMatch(/^\d{4}\/\d{1,2}\/\d{1,2}$/);
  });

  it('treats a future timestamp as today', () => {
    expect(formatListTime(NOW + 120, NOW)).toMatch(/^\d{2}:\d{2}$/);
  });
});

describe('formatBubbleTime', () => {
  it('always renders a zero-padded HH:mm', () => {
    expect(formatBubbleTime(NOW)).toMatch(/^\d{2}:\d{2}$/);
  });
});

describe('formatBadge', () => {
  it('hides empty badges and caps large ones', () => {
    expect(formatBadge(0)).toBe('');
    expect(formatBadge(-3)).toBe('');
    expect(formatBadge(7)).toBe('7');
    expect(formatBadge(99)).toBe('99');
    expect(formatBadge(120)).toBe('99+');
  });
});

describe('initialsOf', () => {
  it('uses two words when available', () => {
    expect(initialsOf('Ada Lovelace')).toBe('AL');
  });

  it('uses the first two glyphs of a single word', () => {
    expect(initialsOf('HarmonyGram')).toBe('HA');
  });

  it('handles CJK titles', () => {
    expect(initialsOf('聊天群组')).toBe('聊天');
  });

  it('falls back to a placeholder for empty titles', () => {
    expect(initialsOf('   ')).toBe('?');
  });
});