import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../services/app_state.dart';
import '../services/call_service.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/buttons.dart';
import 'share_screens.dart';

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

  /// Layar satu tujuan selama berbagi game dari perangkat ini (Android).
  Widget? _shareScreen() {
    if (call.inPip || Platform.isIOS) return null;
    switch (call.shareStep) {
      case ShareStep.asking:
        return SharePermissionScreen(androidSdk: call.androidSdk);
      case ShareStep.starting when !call.iAmSharing:
        return SharePermissionScreen(androidSdk: call.androidSdk, starting: true);
      case ShareStep.denied when !call.cousinSharing:
        return ShareRetryScreen(onRetry: widget.onShare, onBack: call.cancelShareRetry);
      default:
        break;
    }
    if (!call.iAmSharing) return null;
    if (!call.wentToGame) {
      return OpenGameScreen(
        cousinName: widget.cousin.name,
        robloxInstalled: call.robloxInstalled,
        onOpen: call.openGame,
      );
    }
    return StopSharingScreen(
      cousinName: widget.cousin.name,
      cousinAvatar: widget.cousin.avatarId,
      cousinPhoto: widget.cousin.photo,
      onStop: call.stopSharing,
      onBackToGame: call.openGame,
    );
  }

  List<Widget> _actions(double size, bool labels) {
    final sharing = call.iAmSharing;
    return [
      RoundAction(
        icon: sharing ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded,
        label: sharing ? 'Berhenti' : 'Bagikan',
        background: CzColors.primary,
        foreground: Colors.white,
        onPressed: sharing ? call.stopSharing : widget.onShare,
        size: size,
        showLabel: labels,
      ),
      RoundAction(
        icon: _facesHidden ? Icons.visibility_rounded : Icons.visibility_off_rounded,
        label: _facesHidden ? 'Wajah' : 'Sembunyi',
        background: Colors.white,
        foreground: CzColors.ink,
        onPressed: _toggleFaces,
        size: size,
        showLabel: labels,
      ),
      RoundAction(
        icon: Icons.close_rounded,
        label: 'Tutup',
        background: CzColors.red,
        foreground: Colors.white,
        onPressed: () => call.hangUp(),
        size: size,
        showLabel: labels,
      ),
    ];
  }

  Widget _controls({double size = 64, bool labels = true}) {
    final a = _actions(size, labels);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [a[0], SizedBox(width: size * .25), a[1], SizedBox(width: size * .25), a[2]],
    );
  }

  /// Layar panggilan: "Bagikan game" jadi tombol utama yang bertulisan. Di
  /// layar sempit (ponsel tegak) dipakai tiga tombol bulat.
  Widget _callControls() => LayoutBuilder(
    builder: (context, c) {
      if (call.iAmSharing || c.maxWidth < 560) return _controls(size: 72);
      final a = _actions(76, false);
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 300,
            child: BigButton(
              label: 'Bagikan game',
              icon: Icons.screen_share_rounded,
              color: CzColors.primary,
              shadow: CzColors.primaryDark,
              onPressed: widget.onShare,
              height: 76,
              fontSize: 26,
            ),
          ),
          const SizedBox(width: 20),
          a[1],
          const SizedBox(width: 20),
          a[2],
        ],
      );
    },
  );

  /// Tombol untuk kolom sempit: dua di atas, tombol tutup di bawah.
  Widget _compactControls({double size = 52}) {
    final a = _actions(size, false);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: [a[0], const SizedBox(width: 8), a[1]]),
        const SizedBox(height: 8),
        a[2],
      ],
    );
  }

  /// Gelembung wajah bulat dengan cincin warna: oranye = aku, mint = sepupu.
  Widget _faceBubble({required bool mine, required double size, double? ring}) {
    final p = mine ? widget.me : widget.cousin;
    final renderer = mine ? call.localFace : call.remoteFace;
    final hasVideo = mine ? renderer.srcObject != null : call.remoteFaceOn;
    final ringWidth = ring ?? (size * .05).clamp(3.0, 8.0);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: mine ? const Color(0xFFFFE7CF) : const Color(0xFFD8F3EA),
        border: Border.all(
          color: mine ? const Color(0xFFF6A04D) : const Color(0xFF5CC9A7),
          width: ringWidth,
        ),
      ),
      child: ClipOval(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: ProfilePicture(
                avatarId: p.avatarId,
                photoBase64: p.photo,
                size: size * .6,
              ),
            ),
            if (hasVideo)
              RTCVideoView(
                renderer,
                mirror: mine,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              ),
          ],
        ),
      ),
    );
  }

  Widget _bubbleName(String text, {double fontSize = 12}) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: czBody.copyWith(color: CzColors.lilacLight, fontSize: fontSize),
  );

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

  /// Tanda saat Wi-Fi putus sebentar dan panggilan sedang disambung lagi.
  Widget _reconnectPill({bool small = false}) => Container(
    padding: EdgeInsets.symmetric(horizontal: small ? 8 : 20, vertical: small ? 6 : 12),
    decoration: BoxDecoration(
      color: CzColors.primary,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: small ? 14 : 22,
          child: const CircularProgressIndicator(strokeWidth: 3, color: Colors.white),
        ),
        if (!small) ...[
          const SizedBox(width: 12),
          Text('Menyambung lagi, tunggu ya...',
              style: czBody.copyWith(color: Colors.white, fontSize: 18)),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final Widget body;
    final share = _shareScreen();
    if (share != null) {
      body = share;
    } else if (call.inPip) {
      // Jendela kecil di atas game (Android): dua gelembung wajah, tanpa
      // tombol. Sepupu lebih besar, aku lebih kecil.
      body = LayoutBuilder(builder: (context, c) {
        final big = math.max(24.0, math.min(c.maxHeight * .86, c.maxWidth * .55));
        return Container(
          color: CzColors.ink,
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _faceBubble(mine: false, size: big),
              SizedBox(width: big * .08),
              _faceBubble(mine: true, size: big * .7),
            ],
          ),
        );
      });
    } else if (call.cousinSharing) {
      body = _facesHidden ? _watchingFullscreen() : _watchingSplit();
    } else {
      body = _facesOnly();
    }
    return Scaffold(
      backgroundColor: CzColors.ink,
      body: Stack(
        fit: StackFit.expand,
        children: [
          body,
          if (call.reconnecting)
            // Tidak menutupi tombol: sentuhan diteruskan ke bawahnya.
            IgnorePointer(
              child: SafeArea(
                child: Align(
                  alignment: call.inPip ? Alignment.topCenter : const Alignment(0, -.6),
                  child: _reconnectPill(small: call.inPip),
                ),
              ),
            ),
        ],
      ),
    );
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
            width: 136,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
              child: Column(
                children: [
                  _faceBubble(mine: false, size: 84, ring: 4),
                  const SizedBox(height: 6),
                  _bubbleName(widget.cousin.name),
                  const SizedBox(height: 10),
                  _faceBubble(mine: true, size: 64, ring: 3),
                  const SizedBox(height: 6),
                  _bubbleName('Kamu'),
                  const Spacer(),
                  FittedBox(child: _compactControls(size: 52)),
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
                  : LayoutBuilder(builder: (context, c) {
                      final landscape = c.maxWidth > c.maxHeight;
                      // Dua lingkaran besar, sebesar ruang yang ada.
                      const label = 40.0;
                      final size = math.max(
                        40.0,
                        landscape
                            ? math.min(c.maxHeight - label, (c.maxWidth - 72) / 2)
                            : math.min((c.maxHeight - 2 * label - 24) / 2, c.maxWidth),
                      );
                      Widget person(bool mine) => Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _faceBubble(mine: mine, size: size),
                          const SizedBox(height: 10),
                          _bubbleName(mine ? 'Kamu' : widget.cousin.name, fontSize: 18),
                        ],
                      );
                      return Flex(
                        direction: landscape ? Axis.horizontal : Axis.vertical,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          person(false),
                          SizedBox(width: landscape ? 72 : 0, height: landscape ? 0 : 24),
                          person(true),
                        ],
                      );
                    }),
            ),
            const SizedBox(height: 16),
            _callControls(),
          ],
        ),
      ),
    );
  }
}
