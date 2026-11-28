// Use FlutterFire's initialized app, App Check provider and exact JS SDK version.
(() => {
  const models = new Map();
  const options = image => ({
    expectedInputs: image ? [{ type: 'text', languages: ['en'] }, { type: 'image' }] : [{ type: 'text', languages: ['en'] }],
    expectedOutputs: [{ type: 'text', languages: ['en'] }]
  });

  async function available(image) {
    return (await globalThis.LanguageModel?.availability(options(image))) === 'available';
  }

  async function initialize(image) {
    const core = globalThis.firebase_core;
    const sdk = await import(`https://www.gstatic.com/firebasejs/${core.SDK_VERSION}/firebase-ai.js`);
    const ai = sdk.getAI(core.getApp(), { backend: new sdk.GoogleAIBackend() });
    const model = sdk.getGenerativeModel(ai, {
      mode: sdk.InferenceMode.ONLY_ON_DEVICE,
      onDeviceParams: { createOptions: options(image) }
    });
    await model.initializeDeviceModel();
    return model;
  }

  globalThis.delokLocalAI = {
    available,
    async generate(prompt, base64, mimeType) {
      const image = base64 !== null;
      if (!models.has(image)) {
        models.set(image, initialize(image).catch(error => { models.delete(image); throw error; }));
      }
      const model = await models.get(image);
      const parts = image ? [prompt, { inlineData: { data: base64, mimeType } }] : prompt;
      const result = await model.generateContent(parts);
      const text = result.response.text();
      if (!text?.trim()) throw new Error('Empty on-device response.');
      return text;
    }
  };
})();
