/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { Logger } from '@harmonygram/core';
import { CREATE_TABLES, MIGRATIONS, SCHEMA_VERSION } from './Schema';

const TAG: string = 'DatabaseHelper';

/**
 * Owns the single `RdbStore` instance for the process.
 *
 * Opening is idempotent and guarded by a promise so concurrent ViewModels at
 * cold start cannot race two stores into existence.
 */
export class DatabaseHelper {
  private static store: relationalStore.RdbStore | null = null;
  private static opening: Promise<relationalStore.RdbStore> | null = null;

  static open(context: common.Context): Promise<relationalStore.RdbStore> {
    const existing: relationalStore.RdbStore | null = DatabaseHelper.store;
    if (existing !== null) {
      return Promise.resolve(existing);
    }
    const pending: Promise<relationalStore.RdbStore> | null = DatabaseHelper.opening;
    if (pending !== null) {
      return pending;
    }
    const config: relationalStore.StoreConfig = {
      name: 'harmonygram.db',
      securityLevel: relationalStore.SecurityLevel.S2,
      encrypt: true
    };
    const task: Promise<relationalStore.RdbStore> = relationalStore
      .getRdbStore(context, config)
      .then(async (store: relationalStore.RdbStore): Promise<relationalStore.RdbStore> => {
        await DatabaseHelper.migrate(store);
        DatabaseHelper.store = store;
        DatabaseHelper.opening = null;
        Logger.info(TAG, `store ready at schema v${SCHEMA_VERSION}`);
        return store;
      })
      .catch((error: Error) => {
        DatabaseHelper.opening = null;
        Logger.error(TAG, `failed to open store: ${error.message}`);
        throw error;
      });
    DatabaseHelper.opening = task;
    return task;
  }

  static async close(): Promise<void> {
    const store: relationalStore.RdbStore | null = DatabaseHelper.store;
    DatabaseHelper.store = null;
    if (store !== null) {
      await store.close();
      Logger.info(TAG, 'store closed');
    }
  }

  private static async migrate(store: relationalStore.RdbStore): Promise<void> {
    const version: number = store.version;
    if (version === 0) {
      for (const statement of CREATE_TABLES) {
        await store.executeSql(statement);
      }
      store.version = SCHEMA_VERSION;
      return;
    }
    if (version > SCHEMA_VERSION) {
      throw new Error(`database schema v${version} is newer than the app (v${SCHEMA_VERSION})`);
    }
    for (let step: number = version; step < SCHEMA_VERSION; step++) {
      const statements: string[] = MIGRATIONS[step - 1] === undefined ? [] : MIGRATIONS[step - 1];
      for (const statement of statements) {
        await store.executeSql(statement);
      }
      store.version = step + 1;
      Logger.info(TAG, `migrated store to v${step + 1}`);
    }
  }
}