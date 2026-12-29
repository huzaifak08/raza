import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Marks what can be pressed in a picture. Whoever shows the picture has to notice the press.
class PressArea extends StatelessWidget {
  const PressArea({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Draws widgets into a picture instead of the app's window, also while that is minimized.
class Offscreen {
  final _boundary = RenderRepaintBoundary();
  final _pipeline = PipelineOwner();
  final _builder = BuildOwner(focusManager: FocusManager());
  late final RenderView _view = RenderView(
    view: WidgetsBinding.instance.platformDispatcher.views.first,
    child: RenderPositionedBox(alignment: Alignment.topLeft, child: _boundary),
  );
  RenderObjectToWidgetElement<RenderBox>? _root;

  /// The picture's pixels and size, and the places of the [PressArea]s in it.
  Future<Map<String, Object>> draw(Widget widget, double scale) async {
    final first = _root == null;
    _view.configuration = ViewConfiguration(
      logicalConstraints: const BoxConstraints(maxWidth: 600, maxHeight: 600),
      physicalConstraints: const BoxConstraints(maxWidth: 600, maxHeight: 600) * scale,
      devicePixelRatio: scale,
    );
    if (first) {
      _pipeline.rootNode = _view;
      _view.prepareInitialFrame();
    }
    _root = RenderObjectToWidgetAdapter<RenderBox>(
      container: _boundary,
      child: MediaQuery(
        data: MediaQueryData(devicePixelRatio: scale),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Theme(
            data: razaTheme,
            child: DefaultTextStyle(
              style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: Look.text),
              child: widget,
            ),
          ),
        ),
      ),
    ).attachToRenderTree(_builder, _root);
    _builder.buildScope(_root!);
    _pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
    _builder.finalizeTree();

    final buttons = <Map<String, Object>>[];
    void visit(Element element) {
      if (element.widget case PressArea(:final id)) {
        final box = element.findRenderObject()! as RenderBox;
        final at = box.localToGlobal(Offset.zero, ancestor: _boundary) * scale;
        buttons.add({
          'id': id,
          'x': at.dx,
          'y': at.dy,
          'width': box.size.width * scale,
          'height': box.size.height * scale,
        });
      }
      element.visitChildren(visit);
    }

    _root!.visitChildren(visit);

    final image = await _boundary.toImage(pixelRatio: scale);
    try {
      final pixels = await image.toByteData();
      return {
        'pixels': pixels!.buffer.asUint8List(pixels.offsetInBytes, pixels.lengthInBytes),
        'width': image.width,
        'height': image.height,
        'buttons': buttons,
      };
    } finally {
      image.dispose();
    }
  }
}
