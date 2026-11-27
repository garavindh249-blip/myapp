import { handler, type TelegramFileDeps } from './index.ts';

function assert(condition: unknown, message = 'assertion failed'): asserts condition {
  if (!condition) throw new Error(message);
}

function assertEquals<T>(actual: T, expected: T, message?: string): void {
  if (!Object.is(actual, expected)) {
    throw new Error(message ?? `expected ${String(expected)} but got ${String(actual)}`);
  }
}

function jsonReq(url: string, init?: RequestInit): Request {
  return new Request(url, init);
}

function baseDeps(overrides: Partial<TelegramFileDeps> = {}): TelegramFileDeps {
  return {
    extractBearerToken: () => null,
    isOwnerCaller: () => false,
    verifyFirebaseToken: async () => {
      throw new Error('verifyFirebaseToken should not be called');
    },
    getDoc: async () => ({ exists: false, data: {} }),
    getTelegramFileStream: async () => {
      throw new Error('getTelegramFileStream should not be called');
    },
    ...overrides,
  };
}

function projectDoc(fileId: string, extra: Record<string, unknown> = {}) {
  return {
    exists: true,
    data: {
      published: true,
      homeImage: { fileId, thumbFileId: `thumb_${fileId}` },
      images: [{ fileId, thumbFileId: `thumb_${fileId}` }],
      previewImages: [],
      ...extra,
    },
  };
}

function streamResponse(fileId: string) {
  return {
    stream: new ReadableStream({
      start(controller) {
        controller.enqueue(new Uint8Array([1, 2, 3]));
        controller.close();
      },
    }),
    mime: 'image/jpeg',
    fileName: `${fileId}.jpg`,
    size: 3,
  };
}

Deno.test('guest purpose=project succeeds for published project image', async () => {
  const calls: string[] = [];
  const res = await handler(
    jsonReq('https://example.test/telegram-file?fileId=img1&purpose=project&projectId=p1'),
    baseDeps({
      getDoc: async (path) => {
        calls.push(`getDoc:${path}`);
        return projectDoc('img1');
      },
      getTelegramFileStream: async (fileId) => {
        calls.push(`stream:${fileId}`);
        return streamResponse(fileId);
      },
    }),
  );

  assertEquals(res.status, 200);
  assertEquals(res.headers.get('Content-Type'), 'image/jpeg');
  assertEquals(await res.text(), '\u0001\u0002\u0003');
  assert(calls.includes('getDoc:projects/p1'));
  assert(calls.includes('stream:img1'));
});

Deno.test('signed-in purpose=project still succeeds', async () => {
  const res = await handler(
    jsonReq('https://example.test/telegram-file?fileId=img1&purpose=project&projectId=p1', {
      headers: { Authorization: 'Bearer valid-token' },
    }),
    baseDeps({
      extractBearerToken: () => 'valid-token',
      verifyFirebaseToken: async () => ({ uid: 'u1', email: 'u1@example.com' } as any),
      getTelegramFileStream: async (fileId) => streamResponse(fileId),
    }),
  );

  assertEquals(res.status, 200);
});

Deno.test('guest purpose=project rejects missing projectId', async () => {
  const res = await handler(
    jsonReq('https://example.test/telegram-file?fileId=img1&purpose=project'),
    baseDeps(),
  );
  assertEquals(res.status, 400);
});

Deno.test('guest purpose=project rejects fileId not in published project images', async () => {
  const res = await handler(
    jsonReq('https://example.test/telegram-file?fileId=secret-archive&purpose=project&projectId=p1'),
    baseDeps({
      getDoc: async () => projectDoc('img1'),
    }),
  );
  assertEquals(res.status, 403);
});

Deno.test('guest purpose=project rejects unpublished project', async () => {
  const res = await handler(
    jsonReq('https://example.test/telegram-file?fileId=img1&purpose=project&projectId=p1'),
    baseDeps({
      getDoc: async () => projectDoc('img1', { published: false }),
    }),
  );
  assertEquals(res.status, 403);
});

Deno.test('guest purpose=chat is rejected', async () => {
  const res = await handler(
    jsonReq('https://example.test/telegram-file?fileId=f1&purpose=chat&chatId=c1'),
    baseDeps(),
  );
  assertEquals(res.status, 401);
});

Deno.test('purpose=chat missing chatId is rejected', async () => {
  const res = await handler(
    jsonReq('https://example.test/telegram-file?fileId=f1&purpose=chat', {
      headers: { Authorization: 'Bearer valid-token' },
    }),
    baseDeps({
      extractBearerToken: () => 'valid-token',
      verifyFirebaseToken: async () => ({ uid: 'u1' } as any),
      isOwnerCaller: () => false,
    }),
  );
  assertEquals(res.status, 400);
});

Deno.test('purpose=chat invalid chat authorization is rejected', async () => {
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async () => new Response('forbidden', { status: 403 });
  try {
    const res = await handler(
      jsonReq('https://example.test/telegram-file?fileId=f1&purpose=chat&chatId=c-nope', {
        headers: { Authorization: 'Bearer valid-token' },
      }),
      baseDeps({
        extractBearerToken: () => 'valid-token',
        verifyFirebaseToken: async () => ({ uid: 'u1' } as any),
        isOwnerCaller: () => false,
      }),
    );
    assertEquals(res.status, 403);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

Deno.test('purpose=archive is rejected for guests', async () => {
  const res = await handler(
    jsonReq('https://example.test/telegram-file?fileId=a1&purpose=archive&projectId=p1'),
    baseDeps(),
  );
  assertEquals(res.status, 403);
});

Deno.test('purpose=archive is rejected even with auth', async () => {
  const res = await handler(
    jsonReq('https://example.test/telegram-file?fileId=a1&purpose=archive&projectId=p1', {
      headers: { Authorization: 'Bearer valid-token' },
    }),
    baseDeps({
      extractBearerToken: () => 'valid-token',
      verifyFirebaseToken: async () => ({ uid: 'u1' } as any),
    }),
  );
  assertEquals(res.status, 403);
});

Deno.test('invalid fileId is rejected', async () => {
  const res = await handler(
    jsonReq('https://example.test/telegram-file?purpose=project&projectId=p1'),
    baseDeps(),
  );
  assertEquals(res.status, 400);
});

Deno.test('purpose=chat allows authorized signed-in user', async () => {
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async () => new Response('ok', { status: 200 });
  try {
    const res = await handler(
      jsonReq('https://example.test/telegram-file?fileId=f1&purpose=chat&chatId=c-ok', {
        headers: { Authorization: 'Bearer valid-token' },
      }),
      baseDeps({
        extractBearerToken: () => 'valid-token',
        verifyFirebaseToken: async () => ({ uid: 'u1' } as any),
        isOwnerCaller: () => false,
        getTelegramFileStream: async (fileId) => streamResponse(fileId),
      }),
    );
    assertEquals(res.status, 200);
  } finally {
    globalThis.fetch = originalFetch;
  }
});
