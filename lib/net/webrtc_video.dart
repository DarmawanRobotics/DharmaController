import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show
        createLocalMediaStream,
        createPeerConnection,
        MediaStream,
        RTCIceGatheringState,
        RTCPeerConnection,
        RTCPeerConnectionState,
        RTCRtpMediaType,
        RTCRtpTransceiverInit,
        RTCSessionDescription,
        RTCTrackEvent,
        RTCVideoRenderer,
        TransceiverDirection;

import 'whep.dart';

enum VideoLink {
  /// Not wanted, or the robot offers no WebRTC: the JPEG frames show the camera.
  off,

  /// Asking the robot, which may start its encoder first. The JPEG frames show meanwhile only
  /// after a failure, or once this takes [JpegFallback.patience].
  connecting,

  /// The WebRTC video plays.
  playing,

  /// It did not work; tried again later, the JPEG frames show meanwhile.
  failed,
}

/// When the camera needs the robot's JPEG frames although WebRTC is wanted for it.
///
/// The JPEG frames cost the robot an encoder (each start takes nearly half a core for some 20 s)
/// and the bridge the sealing of every frame, so they only fill the gaps of WebRTC ([wanted]):
/// - an attempt failed (also when its picture stalled), and no frame has played since; this holds
///   through the next attempt's connecting, so the view never goes black between attempts;
/// - the current attempt has connected for [patience] without a first frame.
/// A first frame ends both. All of it is for one endpoint: another one starts over ([reset]).
///
/// Each attempt also gets its `[timing] video` line when it plays its first frame or fails
/// ([played], [failed]).
///
/// It reads no clock and sets no timer: the caller gives the times.
class JpegFallback {
  /// How long an attempt may connect before the JPEG frames show meanwhile.
  static const patience = Duration(seconds: 2);

  int _failures = 0;
  DateTime? _connecting;

  /// The current attempt's camera id, its MediaMTX path and its ICE gathering time.
  String _camera = '';
  String _path = '';
  int? _iceMs;

  /// The attempts that failed since a frame last played.
  int get failures => _failures;

  /// Another endpoint (camera or robot), or none: nothing has failed for it yet.
  void reset() {
    _failures = 0;
    _connecting = null;
  }

  /// An attempt for [camera] on its MediaMTX [path] starts connecting at [now].
  void start(DateTime now, {String camera = '', String path = ''}) {
    _connecting = now;
    _camera = camera;
    _path = path;
    _iceMs = null;
  }

  /// The attempt's ICE gathering took [time]: from setting the local description until it
  /// completed, or until the wait for it ended.
  void iceGathered(Duration time) => _iceMs = time.inMilliseconds;

  /// Whether the camera needs the JPEG frames at [now].
  bool wanted(DateTime now) {
    final connecting = _connecting;
    return _failures > 0 || (connecting != null && now.difference(connecting) >= patience);
  }

  /// The attempt shows its first frame at [now]: its timing line, or null when no attempt was
  /// connecting.
  String? played(DateTime now) {
    final line = _line(now, played: true);
    _failures = 0;
    _connecting = null;
    return line;
  }

  /// The attempt failed at [now], or its picture stalled: its timing line, or null when it had
  /// played (its line came with its first frame).
  String? failed(DateTime now) {
    final line = _line(now, played: false);
    _failures++;
    _connecting = null;
    return line;
  }

  /// The timing line of the attempt connecting, at its end [now]: its first frame ([played]) or
  /// its failure. One per attempt, for `adb logcat -v epoch -s flutter`:
  ///
  ///     [timing] video cam=<id> path=<path> ice_ms=<n|-> first_frame_ms=<n|-> jpeg=<0|1>
  ///
  /// - cam, path: the camera id and its MediaMTX path; `-` when there is none;
  /// - ice_ms: the ICE gathering, from setting the local description until it completed or the
  ///   900 ms the attempt waits for it; `-` when the attempt failed before;
  /// - first_frame_ms: from the attempt's start to its first frame; `-` when it failed first;
  /// - jpeg: 1 when the camera asked for the JPEG frames at any time during the attempt, that is
  ///   when it followed a failure with no frame since, or lasted [patience] or longer; else 0
  ///   (WebRTC alone showed the camera, or nothing did until the attempt failed).
  String? _line(DateTime now, {required bool played}) {
    final started = _connecting;
    if (started == null) return null;
    String orDash(String value) => value.isEmpty ? '-' : value;
    final firstFrame = played ? '${now.difference(started).inMilliseconds}' : '-';
    return '[timing] video cam=${orDash(_camera)} path=${orDash(_path)} ice_ms=${_iceMs ?? '-'} '
        'first_frame_ms=$firstFrame jpeg=${wanted(now) ? 1 : 0}';
  }
}

/// The robot camera over WebRTC: H.264 from the robot's MediaMTX, signalled with WHEP.
///
/// [want] names the robot to play (or none); this keeps trying with growing pauses and reports
/// [link], and [needsJpeg] while the camera needs the JPEG frames meanwhile. Every attempt gets
/// its own renderer, so its first-frame event is always fresh.
class WebRtcVideo extends ChangeNotifier {
  /// [clock]: the time now (a test gives its own).
  WebRtcVideo({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  static const _iceGathering = Duration(milliseconds: 900);
  static const _firstFrame = Duration(seconds: 10);
  static const _disconnectGrace = Duration(seconds: 4);
  static const _statsEvery = Duration(seconds: 2);

  /// Stats polls without a new decoded frame before the video counts as stalled.
  static const _stalledPolls = 3;
  static const _retrySeconds = [2, 5, 10, 30];

  VideoLink link = VideoLink.off;

  /// Why the last attempt failed.
  String error = '';

  final DateTime Function() _now;

  /// The failures since the last frame and the current attempt's start: when the JPEG frames
  /// show, and how long to pause before the next attempt.
  final _fallback = JpegFallback();

  Uri? _endpoint;
  String _user = Whep.defaultUser;
  String _token = '';
  String _camera = '';
  int _attempt = 0;
  RTCVideoRenderer? _renderer;
  RTCPeerConnection? _peer;
  Whep? _whep;
  Timer? _retry;
  Timer? _watchdog;
  Timer? _disconnected;
  Timer? _stats;

  /// Tells the listeners when the current attempt has connected for [JpegFallback.patience]
  /// without a first frame: [needsJpeg] turns true then.
  Timer? _patience;
  bool _disposed = false;

  /// The renderer while the video plays, else null.
  RTCVideoRenderer? get renderer => link == VideoLink.playing ? _renderer : null;

  /// The camera needs the robot's JPEG frames now: WebRTC is not wanted, or it shows nothing and
  /// may not soon ([JpegFallback]). False while it plays, and while an attempt that follows no
  /// failure is younger than [JpegFallback.patience].
  bool get needsJpeg => switch (link) {
    VideoLink.off => true,
    VideoLink.playing => false,
    VideoLink.connecting || VideoLink.failed => _fallback.wanted(_now()),
  };

  /// Plays the WHEP [endpoint] as [user] with [token], or stops for null. Repeating the same call
  /// is free; another endpoint (another camera) starts over. [camera]: its id, for the timing
  /// line.
  void want(Uri? endpoint, String token, {String user = Whep.defaultUser, String camera = ''}) {
    _camera = camera;
    if (endpoint == _endpoint && token == _token && user == _user) return;
    _endpoint = endpoint;
    _user = user;
    _token = token;
    _fallback.reset();
    _start();
  }

  @override
  void dispose() {
    _disposed = true;
    _attempt++;
    _retry?.cancel();
    _patience?.cancel();
    unawaited(_close());
    super.dispose();
  }

  void _start() {
    _retry?.cancel();
    _patience?.cancel();
    final attempt = ++_attempt;
    unawaited(_run(attempt));
  }

  bool _stale(int attempt) => attempt != _attempt || _disposed;

  Future<void> _run(int attempt) async {
    // the robot and credentials of this attempt: want() may change the fields while it awaits
    final endpoint = _endpoint, user = _user, token = _token;
    if (endpoint != null) {
      _fallback.start(_now(), camera: _camera, path: _pathOf(endpoint));
      // the listeners ask needsJpeg again when this takes long
      _patience = Timer(JpegFallback.patience, () {
        if (!_stale(attempt) && link == VideoLink.connecting) notifyListeners();
      });
    }
    // first, so the screen stops showing the old renderer
    _set(endpoint == null ? VideoLink.off : VideoLink.connecting, endpoint == null ? '' : error);
    await _close();
    if (_stale(attempt) || endpoint == null) return;
    try {
      await open(endpoint, user, token, attempt);
    } on WhepException catch (e) {
      failed(attempt, e.message);
    } catch (e) {
      failed(attempt, '$e'); // flutter_webrtc reports platform errors as strings
    }
  }

  /// Connects [attempt] to [endpoint] as [user] with [token]: its renderer, the peer connection
  /// and the WHEP exchange. Its first frame comes back through [played], a failure through
  /// [failed] or as an error. A test overrides it to play or fail an attempt itself.
  @protected
  Future<void> open(Uri endpoint, String user, String token, int attempt) async {
    final renderer = RTCVideoRenderer();
    await renderer.initialize();
    if (_stale(attempt)) {
      await _dispose(renderer);
      return;
    }
    _renderer = renderer;
    // the first frame, or its size: whichever the platform reports first
    renderer.onFirstFrameRendered = () => played(attempt);
    renderer.onResize = () => played(attempt);

    final peer = await createPeerConnection({
      'iceServers': <Object>[], // same network as the robot: host candidates are enough
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
    });
    if (_stale(attempt)) {
      await _closePeer(peer);
      return;
    }
    _peer = peer;
    final gathered = Completer<void>();
    peer.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) {
        gathered.complete();
      }
    };
    peer.onConnectionState = (state) => _onConnectionState(attempt, state);
    peer.onTrack = (event) => _onTrack(attempt, renderer, event);
    await peer.addTransceiver(
      kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
    );
    final offer = await peer.createOffer({
      'mandatory': {'OfferToReceiveAudio': false, 'OfferToReceiveVideo': true},
      'optional': <Object>[],
    });
    final gathering = _now(); // ICE gathers from the local description on
    await peer.setLocalDescription(offer);
    // the offer carries every candidate (no trickle ICE); on a LAN they are there at once
    await gathered.future.timeout(_iceGathering, onTimeout: () {});
    if (_stale(attempt)) return;
    _fallback.iceGathered(_now().difference(gathering));
    final local = await peer.getLocalDescription();
    if (_stale(attempt)) return;

    final whep = Whep(endpoint, token, user: user);
    _whep = whep;
    final answer = await whep.offer(local?.sdp ?? offer.sdp ?? '');
    if (_stale(attempt)) {
      unawaited(whep.close());
      return;
    }
    await peer.setRemoteDescription(RTCSessionDescription(answer, 'answer'));
    if (!_stale(attempt) && link == VideoLink.connecting) {
      _watchdog = Timer(_firstFrame, () => failed(attempt, 'no video'));
    }
  }

  Future<void> _onTrack(int attempt, RTCVideoRenderer renderer, RTCTrackEvent event) async {
    if (_stale(attempt) || event.track.kind != 'video') return;
    try {
      MediaStream stream;
      if (event.streams.isNotEmpty) {
        stream = event.streams.first;
      } else {
        stream = await createLocalMediaStream('robot');
        await stream.addTrack(event.track);
      }
      if (!_stale(attempt)) renderer.srcObject = stream;
    } catch (e) {
      failed(attempt, '$e');
    }
  }

  void _onConnectionState(int attempt, RTCPeerConnectionState state) {
    if (_stale(attempt)) return;
    switch (state) {
      case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
      case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
        failed(attempt, 'connection ${state.name.replaceFirst('RTCPeerConnectionState', '')}');
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        // often a short Wi-Fi gap that ICE bridges by itself
        _disconnected ??= Timer(_disconnectGrace, () => failed(attempt, 'connection lost'));
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        _disconnected?.cancel();
        _disconnected = null;
      case RTCPeerConnectionState.RTCPeerConnectionStateNew:
      case RTCPeerConnectionState.RTCPeerConnectionStateConnecting:
        break;
    }
  }

  /// [attempt] shows its first frame: the video plays.
  @protected
  void played(int attempt) {
    if (_stale(attempt) || link != VideoLink.connecting) return;
    _watchdog?.cancel();
    _watchdog = null;
    _patience?.cancel();
    _log(_fallback.played(_now()));
    _set(VideoLink.playing, '');
    _watchFrames(attempt);
  }

  /// A picture that froze while the connection stays up (the robot's encoder or camera stopped)
  /// fails the attempt, so the JPEG frames take over.
  void _watchFrames(int attempt) {
    var frames = -1;
    var still = 0;
    var polling = false;
    _stats?.cancel();
    _stats = Timer.periodic(_statsEvery, (_) async {
      final peer = _peer;
      if (polling || peer == null || _stale(attempt)) return;
      polling = true;
      final decoded = await _framesDecoded(peer).timeout(_statsEvery, onTimeout: () => null);
      polling = false;
      if (decoded == null || _stale(attempt)) return;
      still = decoded > frames ? 0 : still + 1;
      frames = decoded;
      if (still >= _stalledPolls) failed(attempt, 'video stalled');
    });
  }

  /// Frames the video receiver has decoded so far, or null when the stats do not say.
  static Future<int?> _framesDecoded(RTCPeerConnection peer) async {
    try {
      for (final report in await peer.getStats()) {
        final values = report.values;
        if (report.type != 'inbound-rtp' || (values['kind'] ?? values['mediaType']) != 'video') {
          continue;
        }
        final count = values['framesDecoded'] ?? values['bytesReceived'];
        return count is num ? count.toInt() : num.tryParse('$count')?.toInt();
      }
    } catch (_) {
      // the connection is closing
    }
    return null;
  }

  /// [attempt] failed for [reason]: the JPEG frames show, and another attempt follows after a
  /// pause that grows with the failures since the last frame.
  @protected
  void failed(int attempt, String reason) {
    if (_stale(attempt)) return;
    _attempt++; // whatever the failed attempt still reports is ignored
    _patience?.cancel();
    _log(_fallback.failed(_now()));
    unawaited(_close());
    final delay = _retrySeconds[min(_fallback.failures, _retrySeconds.length) - 1];
    _retry?.cancel();
    _retry = Timer(Duration(seconds: delay), () {
      if (!_disposed && _endpoint != null) _start();
    });
    _set(VideoLink.failed, reason); // last: a listener may start another attempt meanwhile
  }

  /// Prints an attempt's timing line: one per attempt, at its first frame or its failure.
  static void _log(String? line) {
    if (line != null) debugPrint(line);
  }

  /// The MediaMTX path of a WHEP [endpoint] (`.../<path>/whep`).
  static String _pathOf(Uri endpoint) {
    final segments = [...endpoint.pathSegments];
    if (segments.isNotEmpty && segments.last == 'whep') segments.removeLast();
    return segments.join('/');
  }

  void _set(VideoLink next, String reason) {
    if (_disposed || (next == link && reason == error)) return;
    link = next;
    error = reason;
    notifyListeners();
  }

  /// Ends the current attempt: the robot session, the connection, then the renderer.
  Future<void> _close() async {
    for (final timer in [_watchdog, _disconnected, _stats]) {
      timer?.cancel();
    }
    _watchdog = _disconnected = _stats = null;
    final whep = _whep, peer = _peer, renderer = _renderer;
    _whep = null;
    _peer = null;
    _renderer = null;
    if (whep != null) unawaited(whep.close());
    if (peer != null) await _closePeer(peer);
    if (renderer != null) {
      // once the screen has stopped showing it
      unawaited(Future<void>.delayed(const Duration(milliseconds: 300), () => _dispose(renderer)));
    }
  }

  static Future<void> _closePeer(RTCPeerConnection peer) async {
    try {
      await peer.close();
    } catch (_) {
      // already closed
    }
    try {
      await peer.dispose();
    } catch (_) {
      // already gone
    }
  }

  static Future<void> _dispose(RTCVideoRenderer renderer) async {
    try {
      await renderer.dispose();
    } catch (_) {
      // already gone
    }
  }
}
