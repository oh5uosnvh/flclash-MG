part of 'profiles.dart';

const _sortEdgeDepth = 24.0;
const _sortScrollPixelsPerSecond = 1000.0;

class _ProfileEdgeDrag extends Drag {
  _ProfileEdgeDrag({
    required Drag drag,
    required this.scrollable,
    required Offset point,
    required this.topInset,
    required this.bottomInset,
    required this.onStop,
  }) : _drag = drag,
       _point = point,
       _position = scrollable.position {
    _position.addListener(_refreshAfterLayout);
  }

  final Drag _drag;
  final ScrollableState scrollable;
  final ScrollPosition _position;
  final double topInset;
  final double bottomInset;
  final VoidCallback onStop;
  Offset _point;
  int _direction = 0;
  int _revision = 0;
  bool _refreshPending = false;
  bool _attached = true;

  int _edgeAt(Offset point) {
    final box = scrollable.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return 0;
    final y = box.globalToLocal(point).dy;
    final top = topInset.clamp(0.0, box.size.height);
    final bottom = box.size.height - bottomInset;
    if (bottom <= top) return 0;
    final edge = math.min(_sortEdgeDepth, (bottom - top) / 3);
    if (y <= top + edge) return -1;
    if (y >= bottom - edge) return 1;
    return 0;
  }

  void _drive(int revision) {
    if (!_attached || !scrollable.mounted || !_position.hasContentDimensions) {
      return;
    }
    final target = _direction < 0
        ? _position.minScrollExtent
        : _position.maxScrollExtent;
    final distance = (target - _position.pixels) * _direction;
    if (distance <= 0.01) return;
    final duration = Duration(
      microseconds: math.max(
        1,
        (distance * Duration.microsecondsPerSecond / _sortScrollPixelsPerSecond)
            .round(),
      ),
    );
    unawaited(
      _position
          .animateTo(target, duration: duration, curve: Curves.linear)
          .then((_) {
            if (_attached &&
                revision == _revision &&
                scrollable.mounted &&
                (_position.pixels - target).abs() < 0.01) {
              _drive(revision);
            }
          }),
    );
  }

  void _refreshAfterLayout() {
    if (_refreshPending || !_attached) return;
    _refreshPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshPending = false;
      if (_attached && scrollable.mounted) {
        // Recompute the native insertion gap using the freshly laid-out rows.
        _drag.update(DragUpdateDetails(globalPosition: _point));
      }
    });
  }

  @override
  void update(DragUpdateDetails details) {
    if (!_attached) return;
    _point += details.delta;
    _drag.update(details);
    final direction = _edgeAt(_point);
    if (_direction == direction) return;
    if (_direction != 0) _position.jumpTo(_position.pixels);
    _direction = direction;
    final revision = ++_revision;
    if (direction != 0) _drive(revision);
  }

  void detach({bool stopScroll = false}) {
    if (!_attached) return;
    _attached = false;
    _position.removeListener(_refreshAfterLayout);
    if (stopScroll && _direction != 0 && scrollable.mounted) {
      _position.jumpTo(_position.pixels);
    }
    onStop();
  }

  @override
  void end(DragEndDetails details) {
    if (!_attached) return;
    detach(stopScroll: true);
    _drag.end(details);
  }

  @override
  void cancel() {
    if (!_attached) return;
    detach(stopScroll: true);
    _drag.cancel();
  }
}
