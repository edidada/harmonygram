/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 *
 * Single entry point for @harmonygram/core.
 *
 * It is a `.ts` barrel on purpose: the HarmonyOS toolchain compiles it as part
 * of every consuming module, and the Node test harness resolves the very same
 * file through `paths` in tsconfig.node.json. One barrel means the ArkTS and
 * Node surfaces can never drift apart.
 */
export * from './src/main/ets/protocol';