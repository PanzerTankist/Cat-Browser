(() => {
  'use strict';

  const defineProp = (obj, prop, descriptor) => {
    try {
      Object.defineProperty(obj, prop, Object.assign({ configurable: true }, descriptor));
    } catch (_) {}
  };

  // 1. Жёсткая блокировка Geolocation API (сайты никогда не получат координаты)
  try {
    if (navigator.geolocation) {
      const denyGeo = (success, error) => {
        if (typeof error === 'function') {
          try {
            error({
              code: 1,
              PERMISSION_DENIED: 1,
              POSITION_UNAVAILABLE: 2,
              TIMEOUT: 3,
              message: 'User denied Geolocation'
            });
          } catch (_) {}
        }
      };
      defineProp(navigator.geolocation, 'getCurrentPosition', { value: denyGeo });
      defineProp(navigator.geolocation, 'watchPosition', {
        value: (success, error) => {
          denyGeo(success, error);
          return 0;
        }
      });
      defineProp(navigator.geolocation, 'clearWatch', { value: () => {} });
    }
  } catch (_) {}

  // 2. Permissions API: для geolocation/notifications/sensors всегда возвращаем 'denied'
  try {
    if (navigator.permissions && typeof navigator.permissions.query === 'function') {
      const origQuery = navigator.permissions.query.bind(navigator.permissions);
      const blockedNames = new Set([
        'geolocation', 'notifications', 'push', 'midi',
        'accelerometer', 'gyroscope', 'magnetometer', 'ambient-light-sensor',
        'idle-detection', 'local-fonts', 'window-management'
      ]);
      navigator.permissions.query = function (desc) {
        if (desc && blockedNames.has(desc.name)) {
          return Promise.resolve({
            state: 'denied',
            name: desc.name,
            onchange: null,
            addEventListener: () => {},
            removeEventListener: () => {},
            dispatchEvent: () => false
          });
        }
        return origQuery(desc);
      };
    }
  } catch (_) {}

  // 3. Защита от WebRTC IP-утечек (блокируем локальные/srflx ICE-кандидаты)
  try {
    const wrapRTC = (CtorName) => {
      const OrigRTC = window[CtorName];
      if (typeof OrigRTC !== 'function') return;

      const PatchedRTC = function (config, constraints) {
        const safeConfig = Object.assign({}, config || {}, {
          iceTransportPolicy: 'relay'
        });
        const pc = new OrigRTC(safeConfig, constraints);

        const origAddEvent = pc.addEventListener.bind(pc);
        pc.addEventListener = function (type, listener, options) {
          if (type === 'icecandidate' && typeof listener === 'function') {
            return origAddEvent(type, function (ev) {
              if (ev && ev.candidate && ev.candidate.candidate) {
                const c = ev.candidate.candidate;
                if (/\btyp\s+(host|srflx|prflx)\b/i.test(c)) {
                  return;
                }
              }
              return listener.call(this, ev);
            }, options);
          }
          return origAddEvent(type, listener, options);
        };

        return pc;
      };
      PatchedRTC.prototype = OrigRTC.prototype;
      try {
        Object.setPrototypeOf(PatchedRTC, OrigRTC);
      } catch (_) {}
      window[CtorName] = PatchedRTC;
    };

    wrapRTC('RTCPeerConnection');
    wrapRTC('webkitRTCPeerConnection');
  } catch (_) {}

  // 4. Маскировка GPU в WebGL / WebGL2 (убирает уникальный отпечаток видеокарты)
  try {
    const patchWebGL = (Ctor) => {
      if (!Ctor || !Ctor.prototype || typeof Ctor.prototype.getParameter !== 'function') return;
      const origGetParam = Ctor.prototype.getParameter;
      Ctor.prototype.getParameter = function (param) {
        // UNMASKED_VENDOR_WEBGL (0x9245) & UNMASKED_RENDERER_WEBGL (0x9246)
        if (param === 0x9245) return 'Google Inc. (ANGLE)';
        if (param === 0x9246) return 'ANGLE (Direct3D11 vs_5_0 ps_5_0)';
        return origGetParam.call(this, param);
      };
    };
    patchWebGL(window.WebGLRenderingContext);
    patchWebGL(window.WebGL2RenderingContext);
  } catch (_) {}

  // 5. Лёгкий шум в AudioBuffer.getChannelData (ломает AudioContext fingerprinting, неслышим)
  try {
    if (window.AudioBuffer && AudioBuffer.prototype && AudioBuffer.prototype.getChannelData) {
      const sessionSalt = (Math.random() - 0.5) * 1e-7;
      const origGetChannelData = AudioBuffer.prototype.getChannelData;
      const touched = new WeakSet();
      AudioBuffer.prototype.getChannelData = function (channel) {
        const data = origGetChannelData.call(this, channel);
        if (data && data.length > 0 && !touched.has(data)) {
          touched.add(data);
          const step = Math.max(1, Math.floor(data.length / 64));
          for (let i = 0; i < data.length; i += step) {
            data[i] = data[i] + sessionSalt;
          }
        }
        return data;
      };
    }
  } catch (_) {}

  // 6. Унификация аппаратных характеристик и отключение телеметрии сети/батареи
  try {
    const navProto = Object.getPrototypeOf(navigator);
    defineProp(navProto, 'hardwareConcurrency', { get: () => 4 });
    defineProp(navProto, 'deviceMemory', { get: () => 8 });
    defineProp(navProto, 'globalPrivacyControl', { get: () => true });
    defineProp(navProto, 'doNotTrack', { get: () => '1' });
    defineProp(navProto, 'connection', { get: () => undefined });
    if ('getBattery' in navProto) {
      defineProp(navProto, 'getBattery', {
        value: () => Promise.reject(new DOMException('Blocked by Cat Privacy Shield', 'NotAllowedError'))
      });
    }
  } catch (_) {}
})();
