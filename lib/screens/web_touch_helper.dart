// Web implementation for touch injection
import 'dart:html' as html;
import 'dart:js' as js;

class WebTouchHelper {
  static Future<bool> simulateClick(int x, int y) async {
    try {
      final window = js.context['window'];
      if (window != null && window.hasProperty('webTouchInjection')) {
        final webTouch = window['webTouchInjection'];
        if (webTouch != null) {
          final result = webTouch.callMethod('simulateClick', [x, y]);
          return result == true;
        }
      }
      return false;
    } catch (e) {
      print('[WebTouchHelper] Error simulating click: $e');
      return false;
    }
  }

  static Future<bool> simulateDrag(int startX, int startY, int endX, int endY) async {
    try {
      final window = js.context['window'];
      if (window != null && window.hasProperty('webTouchInjection')) {
        final webTouch = window['webTouchInjection'];
        if (webTouch != null) {
          final result = webTouch.callMethod('simulateDrag', [startX, startY, endX, endY]);
          return result == true;
        }
      }
      return false;
    } catch (e) {
      print('[WebTouchHelper] Error simulating drag: $e');
      return false;
    }
  }

  static Future<Map<String, int>> getScreenDimensions() async {
    try {
      final window = js.context['window'];
      if (window != null && window.hasProperty('webTouchInjection')) {
        final webTouch = window['webTouchInjection'];
        if (webTouch != null) {
          final dimensions = webTouch.callMethod('getScreenDimensions');
          if (dimensions != null) {
            final jsObj = dimensions as js.JsObject;
            return {
              'width': jsObj['width'] as int? ?? html.window.innerWidth ?? 1920,
              'height': jsObj['height'] as int? ?? html.window.innerHeight ?? 1080,
            };
          }
        }
      }
      // Fallback to window dimensions
      return {
        'width': html.window.innerWidth ?? 1920,
        'height': html.window.innerHeight ?? 1080,
      };
    } catch (e) {
      print('[WebTouchHelper] Error getting screen dimensions: $e');
      return {'width': 1920, 'height': 1080};
    }
  }
}
