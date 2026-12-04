import 'dart:typed_data';

/// Which counters of a session's direction have arrived (docs/protocol-v2.md, section 4): each
/// is taken once, and none more than [size] behind the newest. UDP reorders and repeats
/// datagrams, and someone on the network can send a recorded one again.
class ReplayWindow {
  static const size = 1024;

  int _top = -1;
  final _seen = Uint32List(size ~/ 32); // bit (counter mod size): that counter arrived

  /// True when [counter] has not arrived yet and is not too old to tell.
  bool fresh(int counter) {
    if (counter < 0) return false;
    if (counter > _top) return true;
    if (_top - counter >= size) return false;
    return _seen[_word(counter)] & _bit(counter) == 0;
  }

  /// Remembers [counter]. Call it only for a datagram whose seal was right.
  void mark(int counter) {
    if (counter > _top) {
      // the window moves on: the places it moves over start empty
      final steps = counter - _top < size ? counter - _top : size;
      for (var i = 0; i < steps; i++) {
        final passed = counter - i;
        _seen[_word(passed)] &= ~_bit(passed);
      }
      _top = counter;
    }
    _seen[_word(counter)] |= _bit(counter);
  }

  static int _word(int counter) => (counter % size) >> 5;
  static int _bit(int counter) => 1 << (counter & 31);
}
