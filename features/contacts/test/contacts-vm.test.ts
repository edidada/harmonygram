/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { describe, expect, it } from 'vitest';
import { Contact } from '@harmonygram/core';
import { ContactSection, ContactsViewModel } from '../src/main/ets/ContactsViewModel';

const DIRECTORY: Contact[] = [
  { userId: 1, displayName: 'Alice Wang', username: 'alice', phone: '+8613800000001' },
  { userId: 2, displayName: 'Bob', username: 'bob' },
  { userId: 3, displayName: '张伟', username: 'zhangwei', phone: '13900000003' },
  { userId: 4, displayName: 'dave', username: 'dave_x' },
  { userId: 5, displayName: 'Alicia Keys', username: 'aliciak' }
];

function viewModel(): ContactsViewModel {
  return new ContactsViewModel(DIRECTORY);
}

describe('ContactsViewModel', () => {
  it('starts by browsing the whole directory in name order', () => {
    const model: ContactsViewModel = viewModel();
    expect(model.browsing).toBe(true);
    expect(model.hits.map((hit) => hit.contact.userId)).toEqual([1, 5, 2, 4, 3]);
  });

  it('delegates ranking to the shared scorer and marks the query as active', () => {
    const model: ContactsViewModel = viewModel();
    model.search('ali');
    expect(model.browsing).toBe(false);
    expect(model.searchQuery).toBe('ali');
    expect(model.hits.map((hit) => hit.contact.userId)).toEqual([1, 5]);
    expect(model.hits[0].reason).toBe('name-prefix');
  });

  it('normalizes the query so accents and casing do not matter', () => {
    const model: ContactsViewModel = viewModel();
    model.search('  ALICE   WANG ');
    expect(model.searchQuery).toBe('alice wang');
    expect(model.hits[0].contact.userId).toBe(1);
  });

  it('reports an empty result instead of silently keeping stale rows', () => {
    const model: ContactsViewModel = viewModel();
    model.search('zzzz-nobody');
    expect(model.isEmpty).toBe(true);
    expect(model.hits).toEqual([]);
  });

  it('clearing the search returns to the sectioned directory', () => {
    const model: ContactsViewModel = viewModel();
    model.search('bob');
    expect(model.sections()).toEqual([]);
    model.clearSearch();
    expect(model.browsing).toBe(true);
    expect(model.sections().map((section: ContactSection) => section.letter)).toEqual([
      'A',
      'B',
      'D',
      '#'
    ]);
  });

  it('buckets non-Latin names under #', () => {
    const sections: ContactSection[] = viewModel().sections();
    const last: ContactSection = sections[sections.length - 1];
    expect(last.letter).toBe('#');
    expect(last.hits.map((hit) => hit.contact.userId)).toEqual([3]);
  });

  it('keeps selection sorted, idempotent and pruned to the live directory', () => {
    const model: ContactsViewModel = viewModel();
    model.toggleSelection(5);
    model.toggleSelection(1);
    expect(model.selectedIds).toEqual([1, 5]);
    expect(model.selectedCount).toBe(2);

    model.toggleSelection(5);
    expect(model.selectedIds).toEqual([1]);

    model.replaceDirectory([DIRECTORY[1]]);
    expect(model.selectedIds).toEqual([]);

    model.toggleSelection(2);
    model.clearSelection();
    expect(model.selectedCount).toBe(0);
  });

  it('notifies observers on every visible change but not on no-op clears', () => {
    const model: ContactsViewModel = viewModel();
    let calls: number = 0;
    model.observe(() => {
      calls += 1;
    });
    model.search('a');
    model.clearSearch();
    model.clearSearch();
    model.clearSelection();
    model.toggleSelection(2);
    expect(calls).toBe(3);
  });

  it('honours the result limit without touching the directory', () => {
    const model: ContactsViewModel = new ContactsViewModel(DIRECTORY, 2);
    expect(model.hits.length).toBe(2);
    model.search('a');
    expect(model.hits.length).toBeLessThanOrEqual(2);
  });
});