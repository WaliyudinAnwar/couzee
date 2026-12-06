import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../services/app_state.dart';
import '../services/call_service.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/buttons.dart';

/// Layar panggilan aktif. Tiga keadaan:
/// 1. belum ada yang berbagi: dua video wajah besar;
/// 2. sepupu berbagi: game di kiri, kolom wajah di kanan (layar penonton);
///    wajah bisa disembunyikan, lalu game penuh dan tombol hilang sendiri;
/// 3. aku berbagi: ajakan membuka game, wajah tetap terlihat.
class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.call,
    required this.me,
    required this.cousin,
    required this.onShare,
  });

  final CallService call;
  final Profile me;
  final Profile cousin;
  final VoidCallback onShare;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  bool _facesHidden = false;
  bool _chromeVisible = true;
  Timer? _hideTimer;

  CallService get call => widget.call;

  @override
  void initState() {
    super.initState();
    call.addListener(_changed);
  }

  @override
  void dispose() {
    call.removeListener(_changed);
    _hideTimer?.cancel();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _toggleFaces() {
    setState(() => _facesHidden = !_facesHidden);
    if (_facesHidden) {
      _showChromeBriefly();
    } else {
      _hideTimer?.cancel();
      _chromeVisible = true;
    }
  }

  /// Tombol dan tab wajah muncul, lalu hilang sendiri setelah beberapa detik.
  void _showChromeBriefly() {
    _hideTimer?.cancel();
    setState(() => _chromeVisible = true);
    _hideTimer = Timer(const Duration(seconds: autoHideSeconds), () {
      if (mounted && _facesHidden) setState(() => _chromeVisible = false);
    });
  }

  Widget _controls({double size = 64, bool labels = true}) {
    final sharing = call.iAmSharing;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RoundAction(
          icon: sharing ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded,
          label: sharing ? 'Berhenti' : 'Bagikan',
          background: CzColors.primary,
          foreground: Colors.white,
          onPressed: sharing ? call.stopSharing : widget.onShare,
          size: size,
          showLabel: labels,
        ),
        SizedBox(width: size * .25),
        RoundAction(
          icon: _facesHidden ? Icons.visibility_rounded : Icons.visibility_off_rounded,
          label: _facesHidden ? 'Wajah' : 'Sembunyi',
          background: Colors.white,
          foreground: CzColors.ink,
          onPressed: _toggleFaces,
          size: size,
          showLabel: labels,
        ),
        SizedBox(width: size * .25),
        RoundAction(
          icon: Icons.close_rounded,
          label: 'Tutup',
          background: CzColors.red,
          foreground: Colors.white,
          onPressed: () => call.hangUp(),
          size: size,
          showLabel: labels,
        ),
      ],
    );
  }

  Widget _faceTile({required bool mine, double radius = 16}) {
    final p = mine ? widget.me : widget.cousin;
    final renderer = mine ? call.localFace : call.remoteFace;
    final hasVideo = mine ? renderer.srcObject != null : call.remoteFaceOn;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        color: mine ? const Color(0xFFFFE7CF) : const Color(0xFFD8F3EA),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: FractionallySizedBox(
                widthFactor: .45,
                child: AspectRatio(
                  aspectRatio: 1,
                  child: ProfilePicture(avatarId: p.avatarId, photoBase64: p.photo, size: 200),
                ),
              ),
            ),
            if (hasVideo)
              RTCVideoView(
                renderer,
                mirror: mine,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              ),
            Positioned(
              left: 8,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: CzColors.ink.withValues(alpha: .85),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(mine ? 'Kamu' : p.name,
                    style: czBody.copyWith(color: Colors.white, fontSize: 13)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _gameView() => Container(
    color: CzColors.night,
    child: RTCVideoView(
      call.remoteScreen,
      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
    ),
  );

  Widget _livePill(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: CzColors.ink.withValues(alpha: .85),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: const BoxDecoration(color: CzColors.live, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Text(text, style: czBody.copyWith(color: Colors.white, fontSize: 15)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (call.inPip) {
      // Jendela kecil di atas game (Android): hanya dua wajah, tanpa tombol.
      body = Row(
        children: [
          Expanded(child: _faceTile(mine: false, radius: 0)),
          Expanded(child: _faceTile(mine: true, radius: 0)),
        ],
      );
    } else if (call.cousinSharing) {
      body = _facesHidden ? _watchingFullscreen() : _watchingSplit();
    } else {
      body = _facesOnly();
    }
    return Scaffold(backgroundColor: CzColors.ink, body: body);
  }

  /// Layar penonton: game di kiri, kolom wajah + tombol di kanan.
  Widget _watchingSplit() {
    return Row(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _gameView(),
              Positioned(
                left: 44,
                top: 16,
                child: _livePill('${widget.cousin.name} sedang main'),
              ),
            ],
          ),
        ),
        SafeArea(
          left: false,
          child: SizedBox(
            width: 208,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
              child: Column(
                children: [
                  SizedBox(height: 120, child: _faceTile(mine: false)),
                  const SizedBox(height: 8),
                  SizedBox(height: 120, child: _faceTile(mine: true)),
                  const Spacer(),
                  FittedBox(child: _controls(size: 56)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Wajah disembunyikan: game penuh; tab Wajah + tombol hilang sendiri.
  Widget _watchingFullscreen() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _showChromeBriefly,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _gameView(),
          AnimatedOpacity(
            opacity: _chromeVisible ? 1 : 0,
            duration: const Duration(milliseconds: 300),
            child: IgnorePointer(
              ignoring: !_chromeVisible,
              child: Stack(
                children: [
                  Positioned(
                    left: 44,
                    top: 16,
                    child: _livePill('${widget.cousin.name} sedang main'),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: Material(
                        color: CzColors.primary,
                        borderRadius: const BorderRadius.horizontal(left: Radius.circular(24)),
                        child: InkWell(
                          onTap: _toggleFaces,
                          child: SizedBox(
                            width: 64,
                            height: 148,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                ProfilePicture(avatarId: widget.cousin.avatarId, photoBase64: widget.cousin.photo, size: 30),
                                const SizedBox(height: 8),
                                ProfilePicture(avatarId: widget.me.avatarId, photoBase64: widget.me.photo, size: 30),
                                const SizedBox(height: 8),
                                Text('Wajah', style: czBody.copyWith(color: Colors.white, fontSize: 13)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 16,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                        decoration: BoxDecoration(
                          color: CzColors.ink.withValues(alpha: .9),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: _controls(size: 60),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Pegangan tipis di tepi kanan saat tombol tersembunyi.
          if (!_chromeVisible)
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              child: Center(
                child: Semantics(
                  button: true,
                  label: 'Tampilkan wajah dan tombol',
                  child: GestureDetector(
                    onTap: _showChromeBriefly,
                    onHorizontalDragEnd: (_) => _showChromeBriefly(),
                    child: Container(
                      width: 44,
                      height: 88,
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.only(left: 10),
                      decoration: BoxDecoration(
                        color: CzColors.primary.withValues(alpha: .55),
                        borderRadius: const BorderRadius.horizontal(left: Radius.circular(20)),
                      ),
                      child: Container(
                        width: 6,
                        height: 40,
                        decoration: BoxDecoration(
                          color: CzColors.lilacLight,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Belum ada yang berbagi, atau aku sedang berbagi.
  Widget _facesOnly() {
    final status = call.iAmSharing
        ? 'Layarmu sedang terlihat. Buka game-mu sekarang!'
        : 'Belum ada yang berbagi game';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
        child: Column(
          children: [
            Row(
              children: [
                Text('Couzee', style: czTitle.copyWith(fontSize: 24, color: CzColors.lilacLight)),
                const Spacer(),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: CzColors.lilacLight.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(status,
                        overflow: TextOverflow.ellipsis,
                        style: czBody.copyWith(color: CzColors.lilacLight, fontSize: 16)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: _facesHidden
                  ? Center(
                      child: Text('Wajah disembunyikan',
                          style: czBody.copyWith(color: CzColors.lilacMid, fontSize: 18)),
                    )
                  : Flex(
                      direction: MediaQuery.orientationOf(context) == Orientation.landscape
                          ? Axis.horizontal
                          : Axis.vertical,
                      children: [
                        Expanded(child: _faceTile(mine: false, radius: 28)),
                        const SizedBox(width: 20, height: 20),
                        Expanded(child: _faceTile(mine: true, radius: 28)),
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            _controls(size: 72),
          ],
        ),
      ),
    );
  }
}
