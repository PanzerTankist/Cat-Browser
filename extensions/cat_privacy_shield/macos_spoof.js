(() => {
  'use strict';

  const MACOS_UA =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36';
  const MACOS_APP_VERSION =
    '5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36';

  const defineProp = (obj, prop, descriptor) => {
    try {
      Object.defineProperty(obj, prop, Object.assign({ configurable: true }, descriptor));
    } catch (_) {}
  };

  try {
    const navProto = Object.getPrototypeOf(navigator);
    defineProp(navProto, 'platform', { get: () => 'MacIntel' });
    defineProp(navProto, 'userAgent', { get: () => MACOS_UA });
    defineProp(navProto, 'appVersion', { get: () => MACOS_APP_VERSION });
    defineProp(navProto, 'oscpu', { get: () => undefined });

    if (navigator.userAgentData) {
      const origUAD = navigator.userAgentData;
      const origGetHigh = typeof origUAD.getHighEntropyValues === 'function'
        ? origUAD.getHighEntropyValues.bind(origUAD)
        : null;

      const spoofedUAD = {
        brands: origUAD.brands || [
          { brand: 'Chromium', version: '158' },
          { brand: 'Cat Browser', version: '158' },
          { brand: 'Not;A=Brand', version: '24' }
        ],
        mobile: false,
        platform: 'macOS',
        toJSON() {
          return { brands: this.brands, mobile: false, platform: 'macOS' };
        },
        async getHighEntropyValues(hints) {
          const base = origGetHigh ? await origGetHigh(hints).catch(() => ({})) : {};
          return Object.assign({}, base, {
            architecture: 'arm',
            bitness: '64',
            fullVersionList: this.brands.map((b) => ({ brand: b.brand, version: '158.0.8127.107' })),
            mobile: false,
            model: '',
            platform: 'macOS',
            platformVersion: '15.4.0',
            uaFullVersion: '158.0.8127.107'
          });
        }
      };
      defineProp(navProto, 'userAgentData', { get: () => spoofedUAD });
    }
  } catch (_) {}

  // Align WebGL GPU string with Apple Silicon macOS
  try {
    const patchWebGL = (Ctor) => {
      if (!Ctor || !Ctor.prototype || typeof Ctor.prototype.getParameter !== 'function') return;
      const origGetParam = Ctor.prototype.getParameter;
      Ctor.prototype.getParameter = function (param) {
        if (param === 0x9245) return 'Google Inc. (Apple)';
        if (param === 0x9246) return 'ANGLE (Apple, Apple M2, OpenGL 4.1)';
        return origGetParam.call(this, param);
      };
    };
    patchWebGL(window.WebGLRenderingContext);
    patchWebGL(window.WebGL2RenderingContext);
  } catch (_) {}
})();
