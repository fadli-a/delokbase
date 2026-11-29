// Reads private Storage objects with the Firebase JS SDK's getBytes(), which
// sends the user's auth token and App Check token and is checked against
// storage.rules. FlutterFire's web getData() instead fetches a download URL
// with a plain GET, which fails when App Check is enforced on Storage.
// Uses FlutterFire's initialized app and the same JS SDK version.
(() => {
  let storage;

  async function instance() {
    if (!storage) {
      const core = globalThis.firebase_core;
      const sdk = await import(`https://www.gstatic.com/firebasejs/${core.SDK_VERSION}/firebase-storage.js`);
      storage = {sdk, service: sdk.getStorage(core.getApp())};
    }
    return storage;
  }

  globalThis.delokStorage = {
    // Resolves to a Uint8Array, or rejects with the Storage error code.
    async getBytes(path, maxSize) {
      const {sdk, service} = await instance();
      const buffer = await sdk.getBytes(sdk.ref(service, path), maxSize);
      return new Uint8Array(buffer);
    },
  };
})();
