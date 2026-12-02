import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AraziEgimApp());
}

class AraziEgimApp extends StatelessWidget {
  const AraziEgimApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Arazi Eğim 3B',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B1017),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF22C55E),
          secondary: Color(0xFFF59E0B),
        ),
      ),
      home: const SahaAnaEkran(),
    );
  }
}

class SahaNoktasi {
  final int index;
  final double enlem;
  final double boylam;
  final double irtifa;
  final double dogruluk;
  final bool nirengi;
  final double x;
  final double y;

  SahaNoktasi({
    required this.index,
    required this.enlem,
    required this.boylam,
    required this.irtifa,
    required this.dogruluk,
    required this.nirengi,
    required this.x,
    required this.y,
  });
}

class EgimUcgeni {
  final SahaNoktasi a;
  final SahaNoktasi b;
  final SahaNoktasi c;
  final double egimYuzde;
  final Color renk;

  EgimUcgeni({
    required this.a,
    required this.b,
    required this.c,
    required this.egimYuzde,
    required this.renk,
  });
}

class SahaAnaEkran extends StatefulWidget {
  const SahaAnaEkran({super.key});

  @override
  State<SahaAnaEkran> createState() => _SahaAnaEkranState();
}

class _SahaAnaEkranState extends State<SahaAnaEkran> {
  StreamSubscription<Position>? _posSub;
  StreamSubscription<BarometerEvent>? _baroSub;

  bool _kayitAktif = false;
  bool _ucbMod = false;
  final double _maxDogruluk = 8.0;
  final double _minAdimMetre = 1.5;
  double _zCarpan = 2.0;

  double _yaw = 0.65;
  double _pitch = 0.55;
  final double _zoom = 1.0;

  double? _sonBasincHpa;
  double? _referansBasincHpa;
  double? _referansGpsIrtifa;
  double? _filtrelenmisIrtifa;
  double? _refEnlem;
  double? _refBoylam;
  double? _anlikDogruluk;

  final List<SahaNoktasi> _noktalar = [];
  List<EgimUcgeni> _ucgenler = [];

  @override
  void initState() {
    super.initState();
    _barometreyiDinle();
  }

  void _barometreyiDinle() {
    try {
      _baroSub = barometerEventStream().listen((event) {
        _sonBasincHpa = event.pressure;
        if (_kayitAktif && _referansBasincHpa != null && _referansGpsIrtifa != null) {
          final baroIrtifa = _referansGpsIrtifa! + (_referansBasincHpa! - event.pressure) * 8.43;
          _filtrelenmisIrtifa = _filtrelenmisIrtifa == null
              ? baroIrtifa
              : (_filtrelenmisIrtifa! * 0.7 + baroIrtifa * 0.3);
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  Future<bool> _izinleriHazirla() async {
    bool servisAcik = await Geolocator.isLocationServiceEnabled();
    if (!servisAcik) {
      if (mounted) {
        _uyariGoster('GPS Kapalı', 'Lütfen telefonunuzdan Konum (GPS) servisini açın.');
      }
      return false;
    }

    var locStatus = await Permission.location.request();
    if (!locStatus.isGranted) {
      if (mounted) {
        _uyariGoster(
          'Konum İzni Gerekli',
          'Arazi eğim kaydı için Konum iznini "Her zaman" veya "Uygulamayı kullanırken" olarak verin.',
        );
      }
      return false;
    }

    if (await Permission.locationAlways.isDenied) {
      await Permission.locationAlways.request();
    }
    return true;
  }

  void _uyariGoster(String baslik, String mesaj) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF141D29),
        title: Text(baslik),
        content: Text(mesaj),
        actions: [
          TextButton(
            onPressed: () => openAppSettings(),
            child: const Text('Ayarları Aç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
  }

  Future<void> _kaydiBaslat() async {
    final izinTamam = await _izinleriHazirla();
    if (!izinTamam) return;

    setState(() {
      _noktalar.clear();
      _ucgenler.clear();
      _ucbMod = false;
      _kayitAktif = true;
      _refEnlem = null;
      _refBoylam = null;
      _referansGpsIrtifa = null;
      _referansBasincHpa = _sonBasincHpa;
      _filtrelenmisIrtifa = null;
    });

    const settings = LocationSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 1,
    );

    _posSub = Geolocator.getPositionStream(locationSettings: settings).listen((pos) {
      if (!_kayitAktif) return;
      setState(() => _anlikDogruluk = pos.accuracy);

      if (pos.accuracy > _maxDogruluk) return;

      _refEnlem ??= pos.latitude;
      _refBoylam ??= pos.longitude;
      _referansGpsIrtifa ??= pos.altitude;

      if (_filtrelenmisIrtifa == null) {
        _filtrelenmisIrtifa = pos.altitude;
      } else if (_sonBasincHpa == null || _referansBasincHpa == null) {
        _filtrelenmisIrtifa = _filtrelenmisIrtifa! * 0.75 + pos.altitude * 0.25;
      }

      if (_noktalar.isNotEmpty) {
        final son = _noktalar.last;
        final mesafe = Geolocator.distanceBetween(son.enlem, son.boylam, pos.latitude, pos.longitude);
        if (mesafe < _minAdimMetre) return;
      }

      _noktaEkle(pos.latitude, pos.longitude, _filtrelenmisIrtifa!, pos.accuracy, false);
    });
  }

  Future<void> _nirengiEkle() async {
    try {
      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.bestForNavigation);
      _refEnlem ??= pos.latitude;
      _refBoylam ??= pos.longitude;
      final kot = _filtrelenmisIrtifa ?? pos.altitude;
      setState(() {
        _noktaEkle(pos.latitude, pos.longitude, kot, pos.accuracy, true);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Nirengi alınamadı: $e')));
      }
    }
  }

  void _noktaEkle(double lat, double lon, double alt, double acc, bool nirengi) {
    const double rEarth = 6378137.0;
    final double dLat = (lat - _refEnlem!) * pi / 180.0;
    final double dLon = (lon - _refBoylam!) * pi / 180.0;
    final double y = dLat * rEarth;
    final double x = dLon * rEarth * cos(_refEnlem! * pi / 180.0);

    _noktalar.add(SahaNoktasi(
      index: _noktalar.length + 1,
      enlem: lat,
      boylam: lon,
      irtifa: alt,
      dogruluk: acc,
      nirengi: nirengi,
      x: x,
      y: y,
    ));
  }

  void _kaydiBitirVeModelle() {
    _posSub?.cancel();
    setState(() {
      _kayitAktif = false;
      _ucgenler = _egimUcgenleriniOlustur(_noktalar);
      if (_ucgenler.isNotEmpty) {
        _ucbMod = true;
      }
    });
  }

  List<EgimUcgeni> _egimUcgenleriniOlustur(List<SahaNoktasi> pts) {
    if (pts.length < 3) return [];
    final cx = pts.map((p) => p.x).reduce((a, b) => a + b) / pts.length;
    final cy = pts.map((p) => p.y).reduce((a, b) => a + b) / pts.length;
    final cz = pts.map((p) => p.irtifa).reduce((a, b) => a + b) / pts.length;

    final merkez = SahaNoktasi(
      index: 0,
      enlem: _refEnlem ?? 0,
      boylam: _refBoylam ?? 0,
      irtifa: cz,
      dogruluk: 1.0,
      nirengi: false,
      x: cx,
      y: cy,
    );

    final sirali = List<SahaNoktasi>.from(pts)
      ..sort((a, b) => atan2(a.y - cy, a.x - cx).compareTo(atan2(b.y - cy, b.x - cx)));

    final List<EgimUcgeni> liste = [];
    for (int i = 0; i < sirali.length; i++) {
      final p1 = sirali[i];
      final p2 = sirali[(i + 1) % sirali.length];
      final egim = _ucgenEgimYuzde(merkez, p1, p2);
      liste.add(EgimUcgeni(
        a: merkez,
        b: p1,
        c: p2,
        egimYuzde: egim,
        renk: _egimRengi(egim),
      ));
    }
    return liste;
  }

  double _ucgenEgimYuzde(SahaNoktasi p1, SahaNoktasi p2, SahaNoktasi p3) {
    final ux = p2.x - p1.x, uy = p2.y - p1.y, uz = p2.irtifa - p1.irtifa;
    final vx = p3.x - p1.x, vy = p3.y - p1.y, vz = p3.irtifa - p1.irtifa;

    final nx = uy * vz - uz * vy;
    final ny = uz * vx - ux * vz;
    final nz = ux * vy - uy * vx;
    final len = sqrt(nx * nx + ny * ny + nz * nz);
    if (len == 0) return 0;

    final cosTheta = (nz.abs() / len).clamp(0.0, 1.0);
    final theta = acos(cosTheta);
    return tan(theta) * 100.0;
  }

  Color _egimRengi(double egim) {
    if (egim <= 6) return const Color(0xFF22C55E);
    if (egim <= 15) return const Color(0xFFEAB308);
    if (egim <= 30) return const Color(0xFFF97316);
    return const Color(0xFFEF4444);
  }

  Future<void> _objDisaAktar() async {
    if (_noktalar.length < 3) return;
    final sb = StringBuffer();
    sb.writeln('# Arazi Egim 3B OBJ Dosyasi');
    for (final p in _noktalar) {
      sb.writeln('v ${p.x.toStringAsFixed(3)} ${(p.irtifa * _zCarpan).toStringAsFixed(3)} ${p.y.toStringAsFixed(3)}');
    }
    for (int i = 2; i < _noktalar.length; i++) {
      sb.writeln('f 1 $i ${i + 1}');
    }
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/arazi_egim_modeli.obj');
    await file.writeAsString(sb.toString());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('OBJ kaydedildi: ${file.path}')),
      );
    }
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _baroSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF111822),
        title: const Text('Arazi Eğim 3B', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        actions: [
          if (_ucgenler.isNotEmpty)
            IconButton(
              icon: Icon(_ucbMod ? Icons.route : Icons.view_in_ar),
              tooltip: _ucbMod ? 'Rota Görünümü' : '3B Eğim Haritası',
              onPressed: () => setState(() => _ucbMod = !_ucbMod),
            ),
          if (_noktalar.length >= 3)
            IconButton(
              icon: const Icon(Icons.save_alt),
              tooltip: 'OBJ Dışa Aktar',
              onPressed: _objDisaAktar,
            ),
        ],
      ),
      body: Column(
        children: [
          _ustDurumBari(),
          Expanded(
            child: GestureDetector(
              onPanUpdate: (details) {
                setState(() {
                  _yaw += details.delta.dx * 0.012;
                  _pitch = (_pitch + details.delta.dy * 0.012).clamp(-1.3, 1.3);
                });
              },
              child: Container(
                width: double.infinity,
                color: const Color(0xFF090D13),
                child: CustomPaint(
                  painter: _AraziCizici(
                    noktalar: _noktalar,
                    ucgenler: _ucgenler,
                    ucbMod: _ucbMod,
                    zCarpan: _zCarpan,
                    yaw: _yaw,
                    pitch: _pitch,
                    zoom: _zoom,
                  ),
                ),
              ),
            ),
          ),
          if (_ucbMod) _ucbKontrolPaneli(),
          _altKontrolButonlari(),
        ],
      ),
    );
  }

  Widget _ustDurumBari() {
    final accText = _anlikDogruluk == null ? '-- m' : '±${_anlikDogruluk!.toStringAsFixed(1)} m';
    final kotText = _filtrelenmisIrtifa == null ? '-- m' : '${_filtrelenmisIrtifa!.toStringAsFixed(1)} m';
    final baroText = _sonBasincHpa == null ? 'Yok' : '${_sonBasincHpa!.toStringAsFixed(1)} hPa';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: const Color(0xFF141D29),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('Nokta: ${_noktalar.length}', style: const TextStyle(fontWeight: FontWeight.w600)),
          Text('GPS: $accText'),
          Text('Kot: $kotText'),
          Text('Baro: $baroText'),
        ],
      ),
    );
  }

  Widget _ucbKontrolPaneli() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: const Color(0xFF141D29),
      child: Column(
        children: [
          Row(
            children: [
              const Text('Düşey Abartı (Z): '),
              Expanded(
                child: Slider(
                  min: 1.0,
                  max: 8.0,
                  value: _zCarpan,
                  onChanged: (v) => setState(() => _zCarpan = v),
                ),
              ),
              Text('${_zCarpan.toStringAsFixed(1)}x'),
            ],
          ),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _LejantKutu(renk: Color(0xFF22C55E), etiket: '≤%6 Düz'),
              _LejantKutu(renk: Color(0xFFEAB308), etiket: '%6–15 Hafif'),
              _LejantKutu(renk: Color(0xFFF97316), etiket: '%15–30 Dik'),
              _LejantKutu(renk: Color(0xFFEF4444), etiket: '>%30 Sarp'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _altKontrolButonlari() {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.all(12),
        color: const Color(0xFF111822),
        child: Row(
          children: [
            if (!_kayitAktif)
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF22C55E),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _kaydiBaslat,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Kaydı Başlat', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              )
            else ...[
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF59E0B),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _nirengiEkle,
                  icon: const Icon(Icons.flag),
                  label: const Text('Nirengi'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _kaydiBitirVeModelle,
                  icon: const Icon(Icons.stop),
                  label: const Text('Bitir & 3B Çıkar'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LejantKutu extends StatelessWidget {
  final Color renk;
  final String etiket;
  const _LejantKutu({required this.renk, required this.etiket});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 12, height: 12, color: renk),
        const SizedBox(width: 4),
        Text(etiket, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}

class _AraziCizici extends CustomPainter {
  final List<SahaNoktasi> noktalar;
  final List<EgimUcgeni> ucgenler;
  final bool ucbMod;
  final double zCarpan;
  final double yaw;
  final double pitch;
  final double zoom;

  _AraziCizici({
    required this.noktalar,
    required this.ucgenler,
    required this.ucbMod,
    required this.zCarpan,
    required this.yaw,
    required this.pitch,
    required this.zoom,
  });

  Offset _izdusum(SahaNoktasi p, Size size, double olcek, double baseZ) {
    final z = (p.irtifa - baseZ) * zCarpan;
    if (!ucbMod) {
      return Offset(size.width / 2 + p.x * olcek, size.height / 2 - p.y * olcek);
    }
    final x1 = p.x * cos(yaw) - p.y * sin(yaw);
    final y1 = p.x * sin(yaw) + p.y * cos(yaw);
    final y2 = y1 * cos(pitch) - z * sin(pitch);
    return Offset(size.width / 2 + x1 * olcek * zoom, size.height / 2 - y2 * olcek * zoom);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (noktalar.isEmpty) {
      final tp = TextPainter(
        text: const TextSpan(
          text: 'Araziye çıkın ve "Kaydı Başlat"a basın.\nSınırlar ve iç kısımda zikzak yürüyün.',
          style: TextStyle(color: Colors.white54, fontSize: 14),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width - 32);
      tp.paint(canvas, Offset((size.width - tp.width) / 2, (size.height - tp.height) / 2));
      return;
    }

    double maxSpan = 10.0;
    for (final p in noktalar) {
      maxSpan = max(maxSpan, max(p.x.abs(), p.y.abs()));
    }
    final olcek = (min(size.width, size.height) * 0.36) / maxSpan;
    final baseZ = noktalar.map((p) => p.irtifa).reduce(min);

    if (ucbMod && ucgenler.isNotEmpty) {
      for (final u in ucgenler) {
        final path = Path()
          ..moveTo(_izdusum(u.a, size, olcek, baseZ).dx, _izdusum(u.a, size, olcek, baseZ).dy)
          ..lineTo(_izdusum(u.b, size, olcek, baseZ).dx, _izdusum(u.b, size, olcek, baseZ).dy)
          ..lineTo(_izdusum(u.c, size, olcek, baseZ).dx, _izdusum(u.c, size, olcek, baseZ).dy)
          ..close();
        canvas.drawPath(path, Paint()..color = u.renk.withOpacity(0.65)..style = PaintingStyle.fill);
        canvas.drawPath(path, Paint()..color = Colors.white24..style = PaintingStyle.stroke..strokeWidth = 0.8);
      }
    } else {
      final rotaPath = Path();
      for (int i = 0; i < noktalar.length; i++) {
        final pt = _izdusum(noktalar[i], size, olcek, baseZ);
        if (i == 0) {
          rotaPath.moveTo(pt.dx, pt.dy);
        } else {
          rotaPath.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(
        rotaPath,
        Paint()
          ..color = const Color(0xFF38BDF8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }

    for (final p in noktalar) {
      final pt = _izdusum(p, size, olcek, baseZ);
      canvas.drawCircle(
        pt,
        p.nirengi ? 6 : 3.5,
        Paint()..color = p.nirengi ? const Color(0xFFF59E0B) : Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AraziCizici oldDelegate) => true;
}
