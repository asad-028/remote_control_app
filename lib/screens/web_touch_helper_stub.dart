// Stub file for non-web platforms
class WebTouchHelper {
  static Future<bool> simulateClick(int x, int y) async {
    return false;
  }

  static Future<bool> simulateDrag(int startX, int startY, int endX, int endY) async {
    return false;
  }

  static Future<Map<String, int>> getScreenDimensions() async {
    return {'width': 1920, 'height': 1080};
  }
}
