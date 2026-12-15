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

/**
 * Contact directory and search ranking.
 *
 * The ranking is deliberately a pure function of (contact, query): the UI
 * debounces keystrokes and calls it, the tests call it, and both clients must
 * return the same order for the same input. Matching behaviour that differs
 * between platforms is worse than no matching at all — users see a list that
 * reshuffles when they switch devices.
 */

/** A person known to this account. */
export interface Contact {
  readonly userId: number;
  readonly displayName: string;
  readonly username: string;
  readonly phone?: string;
  readonly lastSeen?: number;
}

export type ContactMatchReason =
  | 'name-exact'
  | 'name-prefix'
  | 'word-prefix'
  | 'name-substring'
  | 'initials'
  | 'fuzzy'
  | 'username-exact'
  | 'username-prefix'
  | 'username-substring'
  | 'phone'
  | 'all';

export interface ContactHit {
  readonly contact: Contact;
  readonly score: number;
  readonly reason: ContactMatchReason;
}

const SCORE_NAME_EXACT: number = 120;
const SCORE_NAME_PREFIX: number = 110;
const SCORE_WORD_PREFIX: number = 100;
const SCORE_USERNAME_EXACT: number = 115;
const SCORE_USERNAME_PREFIX: number = 95;
const SCORE_NAME_SUBSTRING: number = 80;
const SCORE_USERNAME_SUBSTRING: number = 75;
const SCORE_INITIALS: number = 70;
const SCORE_PHONE: number = 60;
const SCORE_FUZZY: number = 50;

/** Combining diacritical marks removed by normalization. */
const COMBINING_START: number = 0x0300;
const COMBINING_END: number = 0x036f;

/**
 * Lowercase, accent-stripped form used for every comparison.
 *
 * The exact pipeline is part of the contract: NFD, drop U+0300..U+036F, lower
 * case, trim, collapse runs of whitespace. The Swift side implements the same
 * five steps so both clients tokenize identically.
 */
export function normalizeSearchText(text: string): string {
  const decomposed: string = text.normalize('NFD');
  let stripped: string = '';
  for (let i = 0; i < decomposed.length; i++) {
    const code: number = decomposed.charCodeAt(i);
    if (code >= COMBINING_START && code <= COMBINING_END) {
      continue;
    }
    stripped += decomposed.charAt(i);
  }
  return stripped.toLowerCase().trim().replace(/\s+/g, ' ');
}

function words(normalized: string): string[] {
  return normalized.length === 0 ? [] : normalized.split(' ');
}

/** True when every character of `needle` appears in `haystack`, in order. */
export function isSubsequence(needle: string, haystack: string): boolean {
  if (needle.length === 0) {
    return true;
  }
  let cursor: number = 0;
  for (let i = 0; i < haystack.length && cursor < needle.length; i++) {
    if (haystack.charAt(i) === needle.charAt(cursor)) {
      cursor += 1;
    }
  }
  return cursor === needle.length;
}

/**
 * First character of every word, CJK aware.
 *
 * "张伟" -> "张", "Alice Wang" -> "AW", "李 alice" -> "李a".
 */
export function initialsOf(name: string): string {
  const normalized: string = normalizeSearchText(name);
  let result: string = '';
  for (const word of words(normalized)) {
    if (word.length === 0) {
      continue;
    }
    result += word.charAt(0);
  }
  return result;
}

function digitsOf(text: string): string {
  let digits: string = '';
  for (let i = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    if (ch >= '0' && ch <= '9') {
      digits += ch;
    }
  }
  return digits;
}

interface Scored {
  readonly score: number;
  readonly reason: ContactMatchReason;
}

function best(candidates: ReadonlyArray<Scored>): Scored {
  let winner: Scored = { score: 0, reason: 'all' };
  for (const candidate of candidates) {
    if (candidate.score > winner.score) {
      winner = candidate;
    }
  }
  return winner;
}

/** Score one contact against an already-normalized query. */
export function scoreContact(contact: Contact, normalizedQuery: string): Scored {
  if (normalizedQuery.length === 0) {
    return { score: 0, reason: 'all' };
  }
  const name: string = normalizeSearchText(contact.displayName);
  const username: string = normalizeSearchText(contact.username);
  const candidates: Scored[] = [];
  const push = (hit: boolean, score: number, reason: ContactMatchReason): void => {
    if (hit) {
      candidates.push({ score, reason });
    }
  };

  push(name === normalizedQuery, SCORE_NAME_EXACT, 'name-exact');
  push(name.startsWith(normalizedQuery), SCORE_NAME_PREFIX, 'name-prefix');
  push(
    words(name).some((word: string) => word.startsWith(normalizedQuery)),
    SCORE_WORD_PREFIX,
    'word-prefix'
  );
  push(name.includes(normalizedQuery), SCORE_NAME_SUBSTRING, 'name-substring');
  push(initialsOf(contact.displayName).startsWith(normalizedQuery), SCORE_INITIALS, 'initials');
  push(isSubsequence(normalizedQuery, name), SCORE_FUZZY, 'fuzzy');

  push(username === normalizedQuery, SCORE_USERNAME_EXACT, 'username-exact');
  push(username.startsWith(normalizedQuery), SCORE_USERNAME_PREFIX, 'username-prefix');
  push(username.includes(normalizedQuery), SCORE_USERNAME_SUBSTRING, 'username-substring');

  if (contact.phone !== undefined) {
    const digits: string = digitsOf(contact.phone);
    const queryDigits: string = digitsOf(normalizedQuery);
    push(queryDigits.length >= 3 && digits.includes(queryDigits), SCORE_PHONE, 'phone');
  }

  return best(candidates);
}

/**
 * Search the directory.
 *
 * Ordering: score desc, then display name asc, then user id asc. The trailing
 * tie-breakers matter — without them two identically scoring contacts would
 * swap places between keystrokes and the list would visibly jitter.
 */
export function searchContacts(
  contacts: ReadonlyArray<Contact>,
  query: string,
  limit: number = 20
): ContactHit[] {
  const normalized: string = normalizeSearchText(query);
  const hits: ContactHit[] = [];
  for (const contact of contacts) {
    const scored: Scored = scoreContact(contact, normalized);
    if (normalized.length === 0 || scored.score > 0) {
      hits.push({ contact, score: scored.score, reason: scored.reason });
    }
  }
  hits.sort((left: ContactHit, right: ContactHit): number => {
    if (left.score !== right.score) {
      return right.score - left.score;
    }
    const leftName: string = normalizeSearchText(left.contact.displayName);
    const rightName: string = normalizeSearchText(right.contact.displayName);
    if (leftName !== rightName) {
      return leftName < rightName ? -1 : 1;
    }
    return left.contact.userId - right.contact.userId;
  });
  const safeLimit: number = limit > 0 ? limit : 0;
  return safeLimit === 0 ? hits : hits.slice(0, safeLimit);
}