import { defineConfig } from 'vitest/config';

const coreBarrel: string = new URL('./commons/core/index.ts', import.meta.url).pathname;

export default defineConfig({
  resolve: {
    alias: {
      '@harmonygram/core': coreBarrel
    }
  },
  test: {
    include: ['commons/**/test/**/*.test.ts', 'features/**/test/**/*.test.ts'],
    exclude: ['**/node_modules/**', '**/oh_modules/**', '**/build/**', '**/.hvigor/**'],
    environment: 'node',
    reporters: ['default'],
    coverage: {
      provider: 'v8',
      reporter: ['text', 'lcov'],
      include: [
        'commons/core/src/main/ets/protocol/**/*.ts',
        'commons/core/src/main/ets/contacts/**/*.ts',
        'commons/core/src/main/ets/crypto/Sha256.ts',
        'commons/core/src/main/ets/crypto/DoubleRatchet.ts',
        'commons/core/src/main/ets/files/**/*.ts',
        'commons/network/src/main/ets/policy/**/*.ts',
        'commons/network/src/main/ets/Transport.ts',
        'commons/ui/src/main/ets/format/**/*.ts',
        'features/auth/src/main/ets/AuthViewModel.ts',
        'features/auth/src/main/ets/AuthApi.ts',
        'features/chat/src/main/ets/ChatViewModel.ts',
        'features/chat/src/main/ets/SecretChatViewModel.ts',
        'features/chat/src/main/ets/AttachmentController.ts',
        'features/chatlist/src/main/ets/ChatListViewModel.ts',
        'features/contacts/src/main/ets/ContactsViewModel.ts'
      ],
      exclude: ['**/index.ts', '**/Types.ts'],
      thresholds: {
        lines: 85,
        functions: 85,
        branches: 80,
        statements: 85
      }
    }
  }
});