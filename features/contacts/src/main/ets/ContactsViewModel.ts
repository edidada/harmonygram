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

import { Contact, ContactHit, normalizeSearchText, searchContacts } from '@harmonygram/core';

export type ContactsListener = (viewModel: ContactsViewModel) => void;

/** One alphabetic bucket in the sectioned directory. */
export interface ContactSection {
  /** Single upper-case letter, or `#` for anything that is not a Latin letter. */
  readonly letter: string;
  readonly hits: ReadonlyArray<ContactHit>;
}

const HASH_LETTER: string = '#';
const LATIN_LOWER: string = 'a';
const LATIN_UPPER: string = 'z';
const DEFAULT_LIMIT: number = 50;

/**
 * Directory state for the contacts tab.
 *
 * The ranking itself lives in `@harmonygram/core` (shared with the Swift
 * client); this class only owns the mutable bits a screen needs: the current
 * query, the last result set, the section split and the multi-select set used
 * when starting a group chat.
 *
 * Search is synchronous on purpose. With a few thousand contacts the pure
 * scorer is well under a frame, and a synchronous call keeps the list and the
 * text field from ever disagreeing about which query produced the rows.
 */
export class ContactsViewModel {
  private readonly directory: Contact[];
  private readonly limit: number;
  private query: string = '';
  private results: ContactHit[] = [];
  private selected: Set<number> = new Set<number>();
  private listeners: ContactsListener[] = [];

  constructor(directory: ReadonlyArray<Contact>, limit: number = DEFAULT_LIMIT) {
    this.directory = directory.slice();
    this.limit = limit;
    this.results = searchContacts(this.directory, '', this.limit);
  }

  observe(listener: ContactsListener): void {
    this.listeners.push(listener);
  }

  dispose(): void {
    this.listeners = [];
  }

  get searchQuery(): string {
    return this.query;
  }

  /** Current rows, already ranked when a query is present. */
  get hits(): ReadonlyArray<ContactHit> {
    return this.results;
  }

  get isEmpty(): boolean {
    return this.results.length === 0;
  }

  /** True while the list is showing the full directory rather than results. */
  get browsing(): boolean {
    return this.query.length === 0;
  }

  get selectedIds(): ReadonlyArray<number> {
    const ids: number[] = [];
    this.selected.forEach((userId: number) => {
      ids.push(userId);
    });
    ids.sort((left: number, right: number): number => left - right);
    return ids;
  }

  get selectedCount(): number {
    return this.selected.size;
  }

  search(query: string): void {
    this.query = normalizeSearchText(query);
    this.results = searchContacts(this.directory, query, this.limit);
    this.notify();
  }

  clearSearch(): void {
    if (this.query.length === 0) {
      return;
    }
    this.query = '';
    this.results = searchContacts(this.directory, '', this.limit);
    this.notify();
  }

  replaceDirectory(directory: ReadonlyArray<Contact>): void {
    this.directory.length = 0;
    for (const contact of directory) {
      this.directory.push(contact);
    }
    this.pruneSelection();
    this.results = searchContacts(this.directory, this.query, this.limit);
    this.notify();
  }

  toggleSelection(userId: number): void {
    if (this.selected.has(userId)) {
      this.selected.delete(userId);
    } else {
      this.selected.add(userId);
    }
    this.notify();
  }

  isSelected(userId: number): boolean {
    return this.selected.has(userId);
  }

  clearSelection(): void {
    if (this.selected.size === 0) {
      return;
    }
    this.selected = new Set<number>();
    this.notify();
  }

  /**
   * Splits the current rows into letter buckets.
   *
   * Only meaningful while browsing: a ranked result list has no meaningful
   * alphabetical order, and showing headers over it would be a lie.
   */
  sections(): ContactSection[] {
    if (!this.browsing) {
      return [];
    }
    const buckets: Map<string, ContactHit[]> = new Map<string, ContactHit[]>();
    for (const hit of this.results) {
      const letter: string = this.letterOf(hit.contact);
      const bucket: ContactHit[] | undefined = buckets.get(letter);
      if (bucket === undefined) {
        buckets.set(letter, [hit]);
      } else {
        bucket.push(hit);
      }
    }
    const letters: string[] = [];
    buckets.forEach((ignored: ContactHit[], letter: string) => {
      letters.push(letter);
    });
    // Latin letters first, then the `#` catch-all, so CJK contacts sit together.
    letters.sort((left: string, right: string): number => {
      if (left === right) {
        return 0;
      }
      if (left === HASH_LETTER) {
        return 1;
      }
      if (right === HASH_LETTER) {
        return -1;
      }
      return left < right ? -1 : 1;
    });
    return letters.map((letter: string): ContactSection => {
      const hits: ContactHit[] | undefined = buckets.get(letter);
      return { letter, hits: hits === undefined ? [] : hits };
    });
  }

  private letterOf(contact: Contact): string {
    const normalized: string = normalizeSearchText(contact.displayName);
    if (normalized.length === 0) {
      return HASH_LETTER;
    }
    const head: string = normalized.charAt(0);
    if (head >= LATIN_LOWER && head <= LATIN_UPPER) {
      return head.toUpperCase();
    }
    return HASH_LETTER;
  }

  private pruneSelection(): void {
    const alive: Set<number> = new Set<number>();
    for (const contact of this.directory) {
      if (this.selected.has(contact.userId)) {
        alive.add(contact.userId);
      }
    }
    this.selected = alive;
  }

  private notify(): void {
    for (const listener of this.listeners) {
      listener(this);
    }
  }
}