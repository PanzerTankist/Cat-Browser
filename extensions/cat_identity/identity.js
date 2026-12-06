(() => {
  "use strict";

  const MAJOR = "__MAJOR__";
  const FULL = `${MAJOR}.0.0.0`;
  const UA = `Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) CatBrowser/${FULL} Safari/537.36`;

  const BRANDS = Object.freeze([
    Object.freeze({ brand: "Cat Browser", version: MAJOR }),
    Object.freeze({ brand: "Not:A-Brand", version: "99" })
  ]);

  const FULL_BRANDS = Object.freeze([
    Object.freeze({ brand: "Cat Browser", version: FULL }),
    Object.freeze({ brand: "Not:A-Brand", version: "99.0.0.0" })
  ]);

  try {
    Object.defineProperty(Navigator.prototype, "userAgent", {
      get: () => UA,
      configurable: true
    });
    Object.defineProperty(Navigator.prototype, "appVersion", {
      get: () => UA.replace(/^Mozilla\//, ""),
      configurable: true
    });
  } catch {}

  try {
    const orig = navigator.userAgentData;
    const origGetHigh = orig && typeof orig.getHighEntropyValues === "function"
      ? orig.getHighEntropyValues.bind(orig)
      : null;

    const catUAData = {
      get brands() { return BRANDS; },
      get mobile() { return false; },
      get platform() { return "Windows"; },
      toJSON() {
        return { brands: BRANDS, mobile: false, platform: "Windows" };
      },
      async getHighEntropyValues(hints) {
        let base = {};
        if (origGetHigh) {
          try { base = await origGetHigh(hints); } catch {}
        }
        const out = Object.assign({}, base, {
          brands: BRANDS,
          mobile: false,
          platform: "Windows"
        });
        if (Array.isArray(hints)) {
          if (hints.includes("fullVersionList")) out.fullVersionList = FULL_BRANDS;
          if (hints.includes("uaFullVersion")) out.uaFullVersion = FULL;
        }
        return out;
      }
    };

    Object.defineProperty(Navigator.prototype, "userAgentData", {
      get: () => catUAData,
      configurable: true
    });
  } catch {}
})();
