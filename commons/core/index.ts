/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 *
 * Node-side entry point for @harmonygram/core.
 *
 * The HarmonyOS toolchain consumes `index.ets`; the Node test harness cannot
 * parse `.ets`, so it resolves the same sources through this barrel (wired up
 * with `paths` in tsconfig.node.json and `resolve.alias` in vitest.config.ts).
 */
export * from './src/main/ets/protocol';