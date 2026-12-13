import 'dart:convert';
import 'dart:math';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/backend.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/buttons.dart';

/// Pengaturan awal oleh orang tua: peran perangkat + kode pasangan + nama.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.app, required this.onDone});

  final AppState app;
  final VoidCallback onDone;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  Role? _role;
  final _code = TextEditingController();
  final _name = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _role = widget.app.role;
    _code.text = widget.app.pairCode ?? '';
    _name.text = widget.app.isSetUp ? widget.app.me.name : '';
  }

  Future<void> _save() async {
    if (_role == null || _code.text.trim().length < 6 || _name.text.trim().isEmpty) {
      setState(() => _error = 'Pilih perangkat, isi nama, dan kode pasangan (minimal 6 huruf).');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    await widget.app.setUp(role: _role!, pairCode: _code.text);
    await widget.app.setMyProfile(name: _name.text);
    final err = await Backend(widget.app).join();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
    if (err == null) widget.onDone();
  }

  String _newCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return List.generate(8, (_) => chars[r.nextInt(chars.length)]).join();
  }

  @override
  Widget build(BuildContext context) {
    final label = czBody.copyWith(fontSize: 14, color: CzColors.muted);
    InputDecoration deco(String hint) => InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: CzColors.lilacLight, width: 2),
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Pengaturan orang tua', style: czTitle.copyWith(fontSize: 26)),
            const SizedBox(height: 4),
            Text('Diisi sekali di setiap perangkat.', style: label),
            const SizedBox(height: 20),
            Text('Perangkat ini (pilih berbeda di tiap perangkat, bebas yang mana)', style: label),
            const SizedBox(height: 8),
            SegmentedButton<Role>(
              segments: const [
                ButtonSegment(value: Role.anak, label: Text('Pemain 1')),
                ButtonSegment(value: Role.sepupu, label: Text('Pemain 2')),
              ],
              selected: {?_role},
              emptySelectionAllowed: true,
              onSelectionChanged: (s) => setState(() => _role = s.firstOrNull),
            ),
            const SizedBox(height: 16),
            Text('Nama anak di perangkat ini', style: label),
            const SizedBox(height: 6),
            TextField(controller: _name, decoration: deco('Nama panggilan')),
            const SizedBox(height: 16),
            Text('Kode pasangan (sama di kedua perangkat)', style: label),
            const SizedBox(height: 6),
            TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              decoration: deco('Contoh: K7Q2M9XA'),
            ),
            TextButton(
              onPressed: () => setState(() => _code.text = _newCode()),
              child: const Text('Buat kode baru'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(_error!, style: czBody.copyWith(color: CzColors.red, fontSize: 14)),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _save,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              child: Text(_busy ? 'Menghubungkan...' : 'Simpan'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Layar "Pilih wajahmu": avatar bawaan atau foto sendiri.
class AvatarScreen extends StatefulWidget {
  const AvatarScreen({super.key, required this.app, required this.onDone});

  final AppState app;
  final VoidCallback onDone;

  @override
  State<AvatarScreen> createState() => _AvatarScreenState();
}

class _AvatarScreenState extends State<AvatarScreen> {
  late String _avatar = widget.app.me.avatarId;
  late String? _photo = widget.app.me.photo;

  Future<void> _pickPhoto() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.front,
    );
    if (file == null) return;
    // Dikecilkan ke sekitar 256 px supaya muat di Firestore gratis dan ringan.
    final bytes = await FlutterImageCompress.compressWithFile(
      file.path,
      minWidth: 256,
      minHeight: 256,
      quality: 70,
    );
    if (bytes != null) setState(() => _photo = base64Encode(bytes));
  }

  Future<void> _done() async {
    await widget.app.setMyProfile(avatarId: _avatar, photo: _photo, clearPhoto: _photo == null);
    try {
      await Backend(widget.app).publishProfile();
    } catch (_) {}
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Pilih wajahmu', textAlign: TextAlign.center, style: czTitle.copyWith(fontSize: 32)),
              const SizedBox(height: 6),
              Text(
                'Pilih gambar, atau pakai fotomu sendiri',
                textAlign: TextAlign.center,
                style: czBody.copyWith(fontSize: 17, color: CzColors.muted),
              ),
              const SizedBox(height: 20),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (final a in AvatarKind.values)
                    Semantics(
                      button: true,
                      selected: _photo == null && _avatar == a.name,
                      label: avatarLabel(a),
                      child: GestureDetector(
                        onTap: () => setState(() {
                          _avatar = a.name;
                          _photo = null;
                        }),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: _photo == null && _avatar == a.name
                                  ? CzColors.primary
                                  : CzColors.lilacLight,
                              width: _photo == null && _avatar == a.name ? 5 : 3,
                            ),
                          ),
                          padding: const EdgeInsets.all(12),
                          child: ProfilePicture(avatarId: a.name),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: _pickPhoto,
                icon: const Icon(Icons.photo_camera_rounded, size: 30),
                label: Text('Pakai fotoku', style: czTitle.copyWith(fontSize: 24, color: CzColors.primaryDark)),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(72),
                  side: const BorderSide(color: CzColors.primary, width: 3),
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                ),
              ),
              const Spacer(),
              if (_photo != null)
                Center(child: ProfilePicture(avatarId: _avatar, photoBase64: _photo, size: 120)),
              const Spacer(),
              BigButton.primary(label: 'Selesai', onPressed: _done),
            ],
          ),
        ),
      ),
    );
  }
}

/// Gerbang orang tua: soal hitungan sederhana agar anak tidak masuk tanpa sengaja.
Future<bool> parentGate(BuildContext context) async {
  final r = Random();
  final a = 6 + r.nextInt(7), b = 6 + r.nextInt(7);
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Khusus orang tua'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Berapa $a x $b?'),
          TextField(controller: ctrl, keyboardType: TextInputType.number, autofocus: true),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
        FilledButton(
          onPressed: () => Navigator.pop(c, ctrl.text.trim() == '${a * b}'),
          child: const Text('Masuk'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
