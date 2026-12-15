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

import { describe, expect, it } from 'vitest';
import { Contact, ContactHit, initialsOf, normalizeSearchText, searchContacts } from '../src/main/ets/contacts/Contacts';

const directory: ReadonlyArray<Contact> = [
  { userId: 1, displayName: 'Alice Wang', username: 'alice' },
  { userId: 2, displayName: 'Bob', username: 'bobby', phone: '+86 138 0013 8000' },
  { userId: 3, displayName: '张伟', username: 'zhangwei' },
  { userId: 4, displayName: 'Émilie Durand', username: 'emilie' },
  { userId: 5, displayName: 'Alice Zhang', username: 'azhang' },
  { userId: 6, displayName: 'Carol', username: 'carol_w' }
];

function names(hits: ContactHit[]): string[] {
  return hits.map((hit: ContactHit) => hit.contact.displayName);
}

describe('contact normalization', () => {
  it('lowercases, strips accents and collapses whitespace', () => {
    expect(normalizeSearchText('  Émilie   DURAND ')).toBe('emilie durand');
    expect(normalizeSearchText('张  伟')).toBe('张 伟');
    expect(normalizeSearchText('')).toBe('');
  });

  it('derives initials for latin and CJK names', () => {
    expect(initialsOf('Alice Wang')).toBe('aw');
    expect(initialsOf('张伟')).toBe('张');
    expect(initialsOf('李 alice')).toBe('李a');
    expect(initialsOf('')).toBe('');
  });
});

describe('contact search ranking', () => {
  it('returns everyone for an empty query, ordered by name', () => {
    const hits: ContactHit[] = searchContacts(directory, '   ');
    expect(hits).toHaveLength(directory.length);
    expect(names(hits)).toEqual(['Alice Wang', 'Alice Zhang', 'Bob', 'Carol', 'Émilie Durand', '张伟']);
    expect(hits.every((hit: ContactHit) => hit.score === 0 && hit.reason === 'all')).toBe(true);
  });

  it('puts the exact name first', () => {
    const hits: ContactHit[] = searchContacts(directory, 'bob');
    expect(hits[0].contact.userId).toBe(2);
    expect(hits[0].reason).toBe('name-exact');
  });

  it('ranks prefixes above substrings', () => {
    const hits: ContactHit[] = searchContacts(directory, 'ali');
    expect(names(hits).slice(0, 2)).toEqual(['Alice Wang', 'Alice Zhang']);
    expect(hits[0].reason).toBe('name-prefix');
  });

  it('matches on word prefixes', () => {
    const hits: ContactHit[] = searchContacts(directory, 'wang');
    expect(hits[0].contact.userId).toBe(1);
    expect(hits[0].reason).toBe('word-prefix');
  });

  it('matches initials', () => {
    const hits: ContactHit[] = searchContacts(directory, 'aw');
    expect(hits[0].contact.userId).toBe(1);
    expect(hits[0].reason).toBe('initials');
    expect(hits[0].score).toBe(70);
  });

  it('matches CJK names', () => {
    const hits: ContactHit[] = searchContacts(directory, '张');
    expect(hits[0].contact.userId).toBe(3);
    expect(hits[0].reason).toBe('name-prefix');
  });

  it('ignores accents in the query and the name', () => {
    const byQuery: ContactHit[] = searchContacts(directory, 'emilie');
    const byAccented: ContactHit[] = searchContacts(directory, 'Émilie');
    expect(byQuery[0].contact.userId).toBe(4);
    expect(byAccented[0].contact.userId).toBe(4);
    // display name is only a prefix match here; the username is the exact one
    expect(byQuery[0].score).toBe(115);
    expect(byQuery[0].reason).toBe('username-exact');
  });

  it('matches usernames', () => {
    const hits: ContactHit[] = searchContacts(directory, 'carol_w');
    expect(hits[0].contact.userId).toBe(6);
    expect(hits[0].reason).toBe('username-exact');
  });

  it('matches a phone number fragment', () => {
    const hits: ContactHit[] = searchContacts(directory, '138 0013');
    expect(hits[0].contact.userId).toBe(2);
    expect(hits[0].reason).toBe('phone');
  });

  it('falls back to a fuzzy subsequence', () => {
    const hits: ContactHit[] = searchContacts(directory, 'alwg');
    expect(hits.some((hit: ContactHit) => hit.reason === 'fuzzy')).toBe(true);
  });

  it('is deterministic for equal scores', () => {
    const left: string[] = names(searchContacts(directory, 'a'));
    const right: string[] = names(searchContacts(directory, 'a'));
    expect(left).toEqual(right);
  });

  it('honours the limit', () => {
    expect(searchContacts(directory, 'a', 2)).toHaveLength(2);
    expect(searchContacts(directory, 'a', 0).length).toBeGreaterThan(2);
  });

  it('returns nothing when nothing matches', () => {
    expect(searchContacts(directory, 'zzzzz')).toEqual([]);
  });
});