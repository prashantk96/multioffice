{{flutter_js}}
{{flutter_build_config}}

(function () {
  var safeBase;
  try {
    safeBase = new URL('./', window.location.href).href;
  } catch (_) {
    safeBase = window.location.origin + '/';
  }
  _flutter.loader.load({
    config: {
      entrypointBaseUrl: safeBase,
      assetBase: safeBase,
      canvasKitBaseUrl: safeBase + 'canvaskit/',
      renderer: 'canvaskit'
    }
  });
})();
