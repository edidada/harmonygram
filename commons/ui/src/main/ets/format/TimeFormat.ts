/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

const MINUTE: number = 60;
const HOUR: number = 60 * MINUTE;
const DAY: number = 24 * HOUR;

function pad(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

/**
 * Chat-list timestamp, matching the convention users already expect:
 * `14:32` today, `昨天` for yesterday, `3/14` within the week, `2025/9/1` beyond.
 *
 * Both inputs are Unix seconds; `nowSec` is injected so the function is pure and
 * unit-testable.
 */
export function formatListTime(dateSec: number, nowSec: number): string {
  const date: Date = new Date(dateSec * 1000);
  const now: Date = new Date(nowSec * 1000);
  const startOfToday: number = Math.floor(nowSec / DAY) * DAY;
  const startOfDate: number = Math.floor(dateSec / DAY) * DAY;
  const daysAgo: number = Math.round((startOfToday - startOfDate) / DAY);

  if (daysAgo <= 0) {
    return `${pad(date.getHours())}:${pad(date.getMinutes())}`;
  }
  if (daysAgo === 1) {
    return '昨天';
  }
  if (daysAgo < 7) {
    return `${date.getMonth() + 1}/${date.getDate()}`;
  }
  return `${date.getFullYear()}/${date.getMonth() + 1}/${date.getDate()}`;
}

/** In-bubble timestamp, always `HH:mm`. */
export function formatBubbleTime(dateSec: number): string {
  const date: Date = new Date(dateSec * 1000);
  return `${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

/** Compact unread badge: `99+` above the cap. */
export function formatBadge(count: number): string {
  if (count <= 0) {
    return '';
  }
  return count > 99 ? '99+' : `${count}`;
}

/** Two-character fallback for avatars: first glyph of the first two words. */
export function initialsOf(title: string): string {
  const trimmed: string = title.trim();
  if (trimmed.length === 0) {
    return '?';
  }
  const words: string[] = trimmed.split(/\s+/);
  if (words.length >= 2) {
    const first: string = words[0];
    const second: string = words[1];
    return `${first.slice(0, 1)}${second.slice(0, 1)}`.toUpperCase();
  }
  return trimmed.slice(0, 2).toUpperCase();
}