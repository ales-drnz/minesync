{{flutter_js}}
{{flutter_build_config}}
// Startup of the web UI served by the hub (docs/design/protocol.md, "Static
// web UI"). Everything comes from /b/<build-id>/ (immutable cache): no
// resources from external CDNs, the ZeroTier network may have no internet.
// The hub writes the build id into index.html (<meta name="minesync-build">);
// if it is missing (file opened outside the hub) the root is used.
(function () {
  'use strict';
  const meta = document.querySelector('meta[name="minesync-build"]');
  const id = meta && /^[0-9a-f]{12}$/.test(meta.content) ? meta.content : '';
  const base = id ? '/b/' + id + '/' : '/';

  // Splash text in the browser language (IT or EN).
  const it = (navigator.language || '').toLowerCase().startsWith('it');
  document.documentElement.lang = it ? 'it' : 'en';
  const msg = document.querySelector('#splash .msg');
  if (msg) msg.textContent = it ? "Caricamento dell'hub…" : 'Loading the hub…';

  const config = {
    entrypointBaseUrl: base,
    assetBase: base,
    // Local CanvasKit and skwasm: needs `flutter build web --no-web-resources-cdn`
    canvasKitBaseUrl: base + 'canvaskit/',
    // no fonts.gstatic.com: the app fonts are in the assets
    fontFallbackBaseUrl: base + 'fallback-fonts/',
    // the hub is plain HTTP: no SharedArrayBuffer, single-thread skwasm
    suppressMultithreadingWarning: true,
  };

  _flutter.loader.load({
    config,
    onEntrypointLoaded: async function (engineInitializer) {
      // the config must be passed to the engine again (assetBase,
      // fontFallbackBaseUrl)
      const appRunner = await engineInitializer.initializeEngine(config);
      await appRunner.runApp();
      document.body.classList.add('ready');
    },
  });
})();
