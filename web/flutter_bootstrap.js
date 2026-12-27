{{flutter_js}}
{{flutter_build_config}}

// Fonts and CanvasKit ship with the application. Do not register an offline
// cache that could pin staff to an old application after deployment.
_flutter.loader.load({config: {canvasKitBaseUrl: 'canvaskit/'}});
