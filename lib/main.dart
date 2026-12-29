// Pre Tanca - Jual Beli Barang Bekas (Kelompok 6)
// Tempel SELURUH isi file ini ke lib/main.dart, lalu: flutter run -d chrome
// Tersambung ke Supabase: barang + foto. Login/pesanan/ulasan masih di memori.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'supabase_service.dart';
import 'camera_capture.dart';

const kPlum = Color(0xFF4A1B3A);
const kPink = Color(0xFFFFBBCC);
const kRose = Color(0xFFE8869A);
const kBlush = Color(0xFFFFEFF4);
const kLine = Color(0xFFE5C8D2);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Svc.init();
  await app.muatBarang();
  await app.muatPesanan();
  await app.muatUlasan();
  await app.muatAlamat();
  runApp(const PreTancaApp());
}

class PreTancaApp extends StatelessWidget {
  const PreTancaApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Pre Tanca',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: kRose),
      scaffoldBackgroundColor: const Color(0xFFEFEFEF),
    ),
    home: const Root(),
  );
}

// ================= MODEL =================
class User {
  int id;
  String nama, email, role, password; // role: 'admin' (penjual) atau 'pembeli'
  String? telepon;
  User(
    this.id,
    this.nama,
    this.email,
    this.role,
    this.password, {
    this.telepon,
  });
}

class Barang {
  int id, harga, stok;
  String nama, kategori, kondisi, deskripsi;
  bool foto;
  String? fotoUrl; // link foto di Supabase Storage (null = belum ada link)
  String? penjualId;
  Barang(
    this.id,
    this.nama,
    this.kategori,
    this.kondisi,
    this.harga,
    this.stok,
    this.deskripsi,
    this.foto,
  );
}

class Alamat {
  int id;
  String nama, telepon, wilayah, jalan, detail, label;
  bool utama;
  String? userId;
  Alamat(
    this.id,
    this.nama,
    this.telepon,
    this.wilayah,
    this.jalan,
    this.detail,
    this.label,
    this.utama, {
    this.userId,
  });

  String get ringkas =>
      '$nama ($telepon)\n$jalan${detail.isEmpty ? '' : ', $detail'}\n$wilayah';
}

class Pesanan {
  int id, userId, barangId, jumlah, total;
  String? pemesanId;
  String tanggal,
      status,
      metode,
      catatan; // status: Dipesan > Dikonfirmasi > Selesai (atau Dibatalkan)
  List<String> riwayat;
  Pesanan(
    this.id,
    this.userId,
    this.barangId,
    this.jumlah,
    this.total,
    this.tanggal,
    this.status,
    this.metode,
    this.catatan,
    this.riwayat,
  );
}

class Ulasan {
  int barangId, userId, rating;
  String? authUserId;
  String? fotoUrl;
  String komentar;
  Ulasan(
    this.barangId,
    this.userId,
    this.rating,
    this.komentar, {
    this.authUserId,
    this.fotoUrl,
  });
}

class R {
  final String name;
  final int? id;
  R(this.name, [this.id]);
}

// ================= STATE + DATA CONTOH =================
class AppState extends ChangeNotifier {
  User? user;
  List<R> stack = [R('login')];
  final kategori = ['Elektronik', 'Pakaian', 'Buku', 'Perabot'];
  final alamat = <Alamat>[];
  final users = <User>[
    User(1, 'Rani', 'rani@gmail.com', 'admin', '123456'),
    User(2, 'Chryl', 'pembeli@gmail.com', 'pembeli', '123456'),
  ];
  final barang = <Barang>[
    Barang(
      1,
      'Kamera Mirrorless Bekas',
      'Elektronik',
      'Baik',
      3200000,
      1,
      'Shutter count rendah, lengkap dus dan charger.',
      true,
    ),
    Barang(
      2,
      'Jaket Denim',
      'Pakaian',
      'Seperti baru',
      80000,
      2,
      'Ukuran L, tanpa noda.',
      true,
    ),
    Barang(
      3,
      'Novel Laskar Pelangi',
      'Buku',
      'Cukup',
      25000,
      1,
      'Sampul sedikit lecek, isi lengkap.',
      true,
    ),
    Barang(
      4,
      'Meja Belajar Kayu',
      'Perabot',
      'Baik',
      150000,
      0,
      'Ukuran 100x50 cm.',
      true,
    ),
  ];
  final pesanan = <Pesanan>[];
  final ulasan = <Ulasan>[];

  R get cur => stack.last;
  bool get admin => user?.role == 'admin';
  void go(String n, [int? id]) {
    stack.add(R(n, id));
    notifyListeners();
  }

  void pop() {
    if (stack.length > 1) stack.removeLast();
    notifyListeners();
  }

  void tab(String n) {
    stack = [R(n)];
    notifyListeners();
  }

  void refresh() => notifyListeners();

  Barang? barangById(int id) {
    for (final b in barang) {
      if (b.id == id) return b;
    }
    return null;
  }

  User? userById(int id) {
    for (final u in users) {
      if (u.id == id) return u;
    }
    return null;
  }

  String avg(int bid) {
    final r = ulasan.where((x) => x.barangId == bid).toList();
    if (r.isEmpty) return '-';
    final t = r.fold<int>(0, (a, x) => a + x.rating);
    return (t / r.length).toStringAsFixed(1);
  }

  // Memuat daftar barang dari tabel Supabase.
  // Kalau gagal, data contoh di atas tetap dipakai.
  Future<void> muatBarang() async {
    try {
      var query = Supabase.instance.client
          .from('barang')
          .select('*, kategori(nama_kategori)');
      if (user != null && user!.role == 'admin' && Svc.idSaya != null) {
        query = query.eq('penjual_id', Svc.idSaya!);
      }
      final rows = await query.order('id');
      final baru = <Barang>[];
      for (final r in rows) {
        final kt = r['kategori'];
        baru.add(
          Barang(
              (r['id'] as num).toInt(),
              r['nama'] as String,
              kt is Map ? kt['nama_kategori'] as String : 'Elektronik',
              r['kondisi'] as String,
              (r['harga'] as num).toInt(),
              (r['stok'] as num).toInt(),
              (r['deskripsi'] ?? '') as String,
              true,
            )
            ..fotoUrl = r['foto_url'] as String?
            ..penjualId = r['penjual_id'] as String?,
        );
      }
      barang
        ..clear()
        ..addAll(baru);
      notifyListeners();
      debugPrint('BARANG DIMUAT DARI SUPABASE: ${baru.length}');
    } catch (e) {
      debugPrint('GAGAL MUAT BARANG: $e');
    }
  }

  Future<void> muatPesanan() async {
    try {
      final rows = await Svc.pesanan();
      final baru = <Pesanan>[];
      for (final r in rows) {
        final barangData = r['barang'];
        final barangId = barangData is Map
            ? (r['barang_id'] as num?)?.toInt()
            : (r['barang_id'] as num?)?.toInt();
        if (barangId == null) continue;

        final jumlah = (r['jumlah'] as num?)?.toInt() ?? 1;
        final harga = barangData is Map
            ? (barangData['harga'] as num?)?.toInt() ?? 0
            : 0;
        final rawStatus = (r['status'] as String?) ?? 'Dipesan';
        final status = rawStatus == 'dikonfirmasi'
            ? 'Dikonfirmasi'
            : rawStatus == 'selesai'
            ? 'Selesai'
            : rawStatus == 'dibatalkan'
            ? 'Dibatalkan'
            : 'Dipesan';
        final total =
            (r['total'] as num?)?.toInt() ??
            (r['total_harga'] as num?)?.toInt() ??
            harga * jumlah;
        final userData = r['users'];
        final nama = userData is Map ? userData['nama'] as String? : null;
        if (nama != null) {
          final existing = users.where((u) => u.nama == nama).toList();
          if (existing.isEmpty) {
            users.add(
              User(
                users.length + 1,
                nama,
                userData['email'] as String? ?? '',
                'pembeli',
                '',
              ),
            );
          }
        }
        final pemesanList = users.where((u) => u.nama == nama).toList();
        final pemesan = pemesanList.isEmpty ? null : pemesanList.first;
        final o = Pesanan(
          (r['id'] as num).toInt(),
          pemesan?.id ?? app.user?.id ?? 1,
          barangId,
          jumlah,
          total,
          (r['created_at'] as String?)?.substring(0, 10) ?? tgl(),
          status,
          (r['metode'] as String?) ?? 'COD',
          (r['catatan'] as String?) ?? '',
          <String>['${tgl()}, ${jam()} - Pesanan dari Supabase'],
        );
        o.pemesanId = r['user_id'] as String?;
        baru.add(o);
      }
      pesanan
        ..clear()
        ..addAll(baru);
      notifyListeners();
    } catch (e) {
      debugPrint('GAGAL MUAT PESANAN: $e');
    }
  }

  Future<void> muatUlasan() async {
    try {
      final rows = await Svc.ulasan();
      final baru = <Ulasan>[];
      for (final r in rows) {
        final barangId = (r['barang_id'] as num?)?.toInt();
        if (barangId == null) continue;
        final userData = r['users'];
        final nama = userData is Map ? userData['nama'] as String? : null;
        if (nama != null) {
          final existing = users.where((u) => u.nama == nama).toList();
          if (existing.isEmpty) {
            users.add(
              User(
                users.length + 1,
                nama,
                userData['email'] as String? ?? '',
                'pembeli',
                '',
              ),
            );
          }
        }
        final pemesanList = users.where((u) => u.nama == nama).toList();
        final pemesan = pemesanList.isEmpty ? null : pemesanList.first;
        baru.add(
          Ulasan(
            barangId,
            pemesan?.id ?? app.user?.id ?? 1,
            (r['rating'] as num).toInt(),
            (r['komentar'] as String?) ?? '',
            authUserId: r['user_id'] as String?,
            fotoUrl: r['foto_url'] as String?,
          ),
        );
      }
      ulasan
        ..clear()
        ..addAll(baru);
      notifyListeners();
    } catch (e) {
      debugPrint('GAGAL MUAT ULASAN: $e');
    }
  }

  Future<void> muatAlamat() async {
    if (Svc.idSaya == null) {
      alamat.clear();
      notifyListeners();
      return;
    }
    try {
      final rows = await Svc.alamat();
      final baru = <Alamat>[];
      for (final r in rows) {
        baru.add(
          Alamat(
            (r['id'] as num).toInt(),
            (r['nama_penerima'] ?? r['nama']) as String,
            (r['no_hp'] ?? '') as String,
            [
                  r['provinsi'],
                  r['kabupaten_kota'],
                  r['kecamatan'],
                  r['kelurahan_desa'],
                  r['kode_pos'],
                ]
                .where((v) => v != null && v.toString().trim().isNotEmpty)
                .join(', '),
            (r['alamat_lengkap'] ?? '') as String,
            (r['catatan'] ?? '') as String,
            (r['label'] ?? 'Rumah') as String,
            r['is_default'] == true,
            userId: r['user_id'] as String?,
          ),
        );
      }
      alamat
        ..clear()
        ..addAll(baru);
      notifyListeners();
    } catch (e) {
      debugPrint('GAGAL MUAT ALAMAT: $e');
      alamat.clear();
      notifyListeners();
    }
  }
}

final app = AppState();

// ================= HELPER =================
final _re = RegExp(r'(\d)(?=(\d{3})+$)');
String rp(int n) {
  final s = n.toString().replaceAllMapped(_re, (m) => m[1]! + '.');
  return 'Rp ' + s;
}

const _bln = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];
String tgl() {
  final d = DateTime.now();
  return '${d.day} ${_bln[d.month - 1]} ${d.year}';
}

String jam() {
  final d = DateTime.now();
  final h = d.hour.toString().padLeft(2, '0');
  final m = d.minute.toString().padLeft(2, '0');
  return '$h.$m';
}

void toast(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

InputDecoration deco(String hint, {IconData? icon, Widget? suffix}) =>
    InputDecoration(
      hintText: hint,
      prefixIcon: icon == null ? null : Icon(icon, color: kRose),
      suffixIcon: suffix,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFDDDDDD)),
      ),
    );

Widget label(String t) => Padding(
  padding: const EdgeInsets.only(top: 12, bottom: 4),
  child: Text(t, style: const TextStyle(fontSize: 12, color: Colors.black54)),
);

Widget btn(
  String t,
  VoidCallback? f, {
  bool dark = false,
  bool outline = false,
}) {
  final child = Text(t, style: const TextStyle(fontWeight: FontWeight.bold));
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return SizedBox(
    width: double.infinity,
    height: 48,
    child: outline
        ? OutlinedButton(
            onPressed: f,
            style: OutlinedButton.styleFrom(
              shape: shape,
              foregroundColor: kPlum,
              side: const BorderSide(color: kRose),
            ),
            child: child,
          )
        : ElevatedButton(
            onPressed: f,
            style: ElevatedButton.styleFrom(
              shape: shape,
              backgroundColor: dark ? kPlum : kPink,
              foregroundColor: dark ? Colors.white : kPlum,
            ),
            child: child,
          ),
  );
}

Widget sbtn(String t, VoidCallback f, {bool dark = true}) => ElevatedButton(
  onPressed: f,
  style: ElevatedButton.styleFrom(
    backgroundColor: dark ? kPlum : Colors.white,
    foregroundColor: dark ? Colors.white : kPlum,
    shape: const StadiumBorder(),
  ),
  child: Text(t, style: const TextStyle(fontSize: 12)),
);

Widget box(Widget child, {VoidCallback? onTap, Color? color}) => Padding(
  padding: const EdgeInsets.only(bottom: 10),
  child: Material(
    color: color ?? Colors.white,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kLine),
        ),
        child: child,
      ),
    ),
  ),
);

// Foto kecil barang. Kalau ada link (url) dari Supabase Storage, foto asli ditampilkan.
Widget foto(bool ada, {double s = 64, String? url}) => Container(
  width: s,
  height: s,
  clipBehavior: Clip.antiAlias,
  decoration: BoxDecoration(
    color: ada ? kBlush : Colors.white,
    borderRadius: BorderRadius.circular(12),
    border: Border.all(color: kRose),
  ),
  child: url != null
      ? Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (c, e, st) =>
              Icon(Icons.broken_image_outlined, color: kRose, size: s / 2.2),
        )
      : Icon(
          ada ? Icons.image : Icons.image_not_supported_outlined,
          color: kRose,
          size: s / 2.2,
        ),
);

Widget badge(String t) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  decoration: BoxDecoration(
    color: kPink,
    borderRadius: BorderRadius.circular(20),
  ),
  child: Text(
    t,
    style: const TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: kPlum,
    ),
  ),
);

Widget stars(int n) => Row(
  mainAxisSize: MainAxisSize.min,
  children: List.generate(
    5,
    (i) => Icon(i < n ? Icons.star : Icons.star_border, size: 16, color: kRose),
  ),
);

Widget drop(String v, List<String> items, ValueChanged<String> f) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 12),
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: const Color(0xFFDDDDDD)),
  ),
  child: DropdownButton<String>(
    value: v,
    isExpanded: true,
    underline: const SizedBox(),
    items: items
        .map((e) => DropdownMenuItem(value: e, child: Text(e)))
        .toList(),
    onChanged: (x) {
      if (x != null) f(x);
    },
  ),
);

const bold = TextStyle(fontWeight: FontWeight.bold);
const small = TextStyle(fontSize: 12, color: Colors.black54);

// ================= KERANGKA (header + navigasi bawah) =================
class Tb {
  final String id, label;
  final IconData icon;
  const Tb(this.id, this.label, this.icon);
}

class Root extends StatelessWidget {
  const Root({super.key});

  String title(R r) {
    switch (r.name) {
      case 'login':
        return 'Masuk';
      case 'register':
        return 'Daftar Akun';
      case 'home':
        return 'Beranda';
      case 'detail':
        return 'Detail Barang';
      case 'order':
        return 'Konfirmasi Pesanan';
      case 'address':
        return 'Alamat Baru';
      case 'profile':
        return 'Profil';
      case 'orders':
        return app.admin ? 'Semua Pesanan' : 'Daftar Pesanan';
      case 'odetail':
        return 'Detail Pesanan';
      case 'dash':
        return 'Dashboard Penjual';
      case 'items':
        return 'Kelola Barang';
      case 'form':
        return r.id == null ? 'Tambah Barang' : 'Edit Barang';
    }
    return '';
  }

  Widget page(R r) {
    switch (r.name) {
      case 'login':
        return const LoginPage();
      case 'register':
        return const RegisterPage();
      case 'home':
        return const HomePage();
      case 'detail':
        return DetailPage(r.id!);
      case 'order':
        return OrderPage(r.id!);
      case 'address':
        return const AddressPage();
      case 'profile':
        return const ProfilePage();
      case 'orders':
        return const OrdersPage();
      case 'odetail':
        return OrderDetailPage(r.id!);
      case 'dash':
        return const DashPage();
      case 'items':
        return const ItemsPage();
      case 'form':
        return FormPage(r.id);
    }
    return const SizedBox();
  }

  void askLogout(BuildContext c) => showDialog(
    context: c,
    builder: (d) => AlertDialog(
      title: const Text('Yakin ingin keluar?'),
      content: const Text('Kamu harus login lagi untuk melihat pesananmu.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(d),
          child: const Text('Batal'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: kPlum),
          onPressed: () async {
            Navigator.pop(d);
            await Svc.keluar();
            app.user = null;
            await app.muatBarang();
            await app.muatPesanan();
            await app.muatUlasan();
            await app.muatAlamat();
            app.tab('login');
          },
          child: const Text('Ya, Keluar'),
        ),
      ],
    ),
  );

  Widget navBar(BuildContext c, String route) {
    final tabs = app.admin
        ? const [
            Tb('dash', 'Dashboard', Icons.dashboard_outlined),
            Tb('items', 'Barang', Icons.inventory_2_outlined),
            Tb('orders', 'Pesanan', Icons.receipt_long_outlined),
            Tb('profile', 'Profil', Icons.person_outline),
            Tb('out', 'Keluar', Icons.logout),
          ]
        : const [
            Tb('home', 'Barang', Icons.storefront_outlined),
            Tb('orders', 'Pesanan', Icons.receipt_long_outlined),
            Tb('profile', 'Profil', Icons.person_outline),
            Tb('out', 'Keluar', Icons.logout),
          ];
    var active = route;
    if (route == 'detail' || route == 'order') active = 'home';
    if (route == 'address') active = 'home';
    if (route == 'profile') active = 'profile';
    if (route == 'odetail') active = 'orders';
    if (route == 'form') active = 'items';
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: kLine)),
      ),
      child: Row(
        children: tabs.map((t) {
          final on = t.id == active;
          return Expanded(
            child: InkWell(
              onTap: () => t.id == 'out' ? askLogout(c) : app.tab(t.id),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                color: on ? kBlush : Colors.white,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(t.icon, color: on ? kRose : Colors.black54),
                    Text(
                      t.label,
                      style: TextStyle(
                        fontSize: 11,
                        color: on ? kRose : Colors.black54,
                        fontWeight: on ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (c, _) {
      final r = app.cur;
      final auth =
          app.user != null && r.name != 'login' && r.name != 'register';
      final isRoot = [
        'login',
        'home',
        'dash',
        'items',
        'orders',
        'address',
        'profile',
      ].contains(r.name);
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Material(
                color: Colors.white,
                child: Column(
                  children: [
                    Container(
                      height: 56,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: const BoxDecoration(
                        border: Border(bottom: BorderSide(color: kLine)),
                      ),
                      child: Row(
                        children: [
                          if (!isRoot)
                            IconButton(
                              icon: const Icon(Icons.arrow_back),
                              onPressed: app.pop,
                            )
                          else
                            const SizedBox(width: 12),
                          Text(
                            title(r),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: kPlum,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: KeyedSubtree(
                        key: ValueKey('${r.name}-${r.id}-${app.stack.length}'),
                        child: page(r),
                      ),
                    ),
                    if (auth) navBar(c, r.name),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

// ================= LOGIN =================
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginState();
}

class _LoginState extends State<LoginPage> {
  final e = TextEditingController(), p = TextEditingController();
  bool penjual = false, hide = true;
  String err = '';
  bool loading = false;

  Future<void> masuk() async {
    final em = e.text.trim().toLowerCase(), pw = p.text;
    String m = '';
    if (em.isEmpty || pw.isEmpty) {
      m = 'Email dan password wajib diisi';
    } else if (!RegExp(r'^[a-z0-9._]+@gmail\.com$').hasMatch(em)) {
      m = 'Email harus berformat nama@gmail.com';
    } else if (!RegExp(r'^\d+$').hasMatch(pw)) {
      m = 'Password hanya boleh angka';
    } else if (pw.length != 6) {
      m = 'Password harus tepat 6 angka';
    }
    if (m.isNotEmpty) {
      setState(() => err = m);
      return;
    }
    final role = penjual ? 'admin' : 'pembeli';
    setState(() {
      loading = true;
      err = '';
    });

    final loginErr = await Svc.masuk(em, pw, role);
    if (!mounted) return;
    if (loginErr != null) {
      setState(() {
        loading = false;
        err = loginErr;
      });
      return;
    }

    final profile = await Svc.sesiAktif();
    if (!mounted) return;
    final nama = profile?['nama'] as String? ?? em.split('@').first;
    app.user = User(
      1,
      nama,
      em,
      role,
      pw,
      telepon: profile?['telepon'] as String?,
    );
    await app.muatBarang();
    await app.muatPesanan();
    await app.muatUlasan();
    await app.muatAlamat();
    setState(() => loading = false);
    app.tab(penjual ? 'dash' : 'home');
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: kBlush,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            const Icon(Icons.shopping_bag_outlined, size: 56, color: kPlum),
            const SizedBox(height: 6),
            RichText(
              text: const TextSpan(
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                children: [
                  TextSpan(
                    text: 'Pre ',
                    style: TextStyle(color: kPlum),
                  ),
                  TextSpan(
                    text: 'Tanca',
                    style: TextStyle(color: kRose),
                  ),
                ],
              ),
            ),
            const Text(
              'Jual Beli Barang Bekas',
              style: TextStyle(color: kPlum, fontSize: 12),
            ),
          ],
        ),
      ),
      label('Masuk sebagai'),
      Row(
        children: [
          ChoiceChip(
            label: const Text('Penjual'),
            selected: penjual,
            selectedColor: kPink,
            onSelected: (_) => setState(() => penjual = true),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Pembeli'),
            selected: !penjual,
            selectedColor: kPink,
            onSelected: (_) => setState(() => penjual = false),
          ),
        ],
      ),
      label('Email'),
      TextField(
        controller: e,
        keyboardType: TextInputType.emailAddress,
        decoration: deco('nama@gmail.com', icon: Icons.mail_outline),
      ),
      label('Password'),
      TextField(
        controller: p,
        obscureText: hide,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(6),
        ],
        decoration: deco(
          '6 angka',
          icon: Icons.lock_outline,
          suffix: IconButton(
            icon: Icon(hide ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => hide = !hide),
          ),
        ),
      ),
      if (err.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            err,
            style: const TextStyle(color: Colors.red, fontSize: 12),
          ),
        ),
      const SizedBox(height: 16),
      btn(loading ? 'Memproses...' : 'Masuk', loading ? () {} : masuk),
      Center(
        child: TextButton(
          onPressed: () => app.go('register'),
          child: const Text('Belum punya akun? Daftar akun baru'),
        ),
      ),
    ],
  );
}

// ================= REGISTER (hanya pembeli) =================
class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});
  @override
  State<RegisterPage> createState() => _RegState();
}

class _RegState extends State<RegisterPage> {
  final n = TextEditingController(),
      e = TextEditingController(),
      p = TextEditingController();
  String err = '';
  bool penjual = false;
  bool loading = false;

  Future<void> daftar() async {
    final nama = n.text.trim(), em = e.text.trim().toLowerCase(), pw = p.text;
    String m = '';
    if (nama.isEmpty) {
      m = 'Nama wajib diisi';
    } else if (!RegExp(r'^[a-z0-9._]+@gmail\.com$').hasMatch(em)) {
      m = 'Email harus berformat nama@gmail.com';
    } else if (!RegExp(r'^\d+$').hasMatch(pw)) {
      m = 'Password hanya boleh angka';
    } else if (pw.length != 6) {
      m = 'Password harus tepat 6 angka';
    }
    if (m.isNotEmpty) {
      setState(() => err = m);
      return;
    }
    setState(() {
      loading = true;
      err = '';
    });
    final role = penjual ? 'admin' : 'pembeli';
    final daftarErr = await Svc.daftar(nama, em, pw, role: role);
    if (!mounted) return;
    if (daftarErr != null) {
      setState(() {
        loading = false;
        err = daftarErr;
      });
      return;
    }
    setState(() => loading = false);
    toast(
      context,
      'Akun ${penjual ? "penjual" : "pembeli"} dibuat. Silakan masuk.',
    );
    app.pop();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      label('Nama'),
      TextField(
        controller: n,
        decoration: deco('Nama lengkap', icon: Icons.person_outline),
      ),
      label('Daftar sebagai'),
      Row(
        children: [
          ChoiceChip(
            label: const Text('Penjual'),
            selected: penjual,
            selectedColor: kPink,
            onSelected: (_) => setState(() => penjual = true),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Pembeli'),
            selected: !penjual,
            selectedColor: kPink,
            onSelected: (_) => setState(() => penjual = false),
          ),
        ],
      ),
      label('Email'),
      TextField(
        controller: e,
        decoration: deco('nama@gmail.com', icon: Icons.mail_outline),
      ),
      label('Password'),
      TextField(
        controller: p,
        obscureText: true,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(6),
        ],
        decoration: deco('6 angka', icon: Icons.lock_outline),
      ),
      if (err.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            err,
            style: const TextStyle(color: Colors.red, fontSize: 12),
          ),
        ),
      const SizedBox(height: 24),
      btn(loading ? 'Memproses...' : 'Daftar', loading ? () {} : daftar),
    ],
  );
}

// ================= BERANDA PEMBELI =================
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomeState();
}

class _HomeState extends State<HomePage> {
  String q = '', k = 'Semua';
  @override
  Widget build(BuildContext context) {
    final list = app.barang
        .where(
          (b) =>
              (k == 'Semua' || b.kategori == k) &&
              b.nama.toLowerCase().contains(q.toLowerCase()),
        )
        .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          onChanged: (v) => setState(() => q = v),
          decoration: deco('Cari barang...', icon: Icons.search),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: ['Semua', ...app.kategori]
                .map(
                  (c) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(c),
                      selected: k == c,
                      selectedColor: kPink,
                      onSelected: (_) => setState(() => k = c),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        const SizedBox(height: 10),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Barang tidak ditemukan')),
          ),
        ...list.map(
          (b) => box(
            Row(
              children: [
                foto(b.foto, url: b.fotoUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(b.nama, style: bold),
                      Text('${b.kategori} · ${b.kondisi}', style: small),
                      Text(rp(b.harga), style: bold),
                    ],
                  ),
                ),
                if (b.stok == 0) badge('Habis'),
              ],
            ),
            onTap: () => app.go('detail', b.id),
          ),
        ),
      ],
    );
  }
}

// ================= DETAIL BARANG =================
class DetailPage extends StatelessWidget {
  final int id;
  const DetailPage(this.id, {super.key});
  @override
  Widget build(BuildContext context) {
    final b = app.barangById(id)!;
    final rv = app.ulasan.where((x) => x.barangId == id).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          height: 170,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: kBlush,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kRose),
          ),
          child: b.fotoUrl != null
              ? Image.network(
                  b.fotoUrl!,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: 170,
                  errorBuilder: (c, e, st) => const Center(
                    child: Icon(
                      Icons.broken_image_outlined,
                      size: 64,
                      color: kRose,
                    ),
                  ),
                )
              : const Center(child: Icon(Icons.image, size: 64, color: kRose)),
        ),
        const SizedBox(height: 12),
        Text(
          b.nama,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        Text('${rp(b.harga)}  ·  stok ${b.stok}', style: bold),
        Text('${b.kategori} · Kondisi: ${b.kondisi}', style: small),
        const SizedBox(height: 6),
        Text(b.deskripsi),
        const SizedBox(height: 12),
        Text('Ulasan (rata-rata ${app.avg(id)})', style: bold),
        const SizedBox(height: 6),
        if (rv.isEmpty) const Text('Belum ada ulasan', style: small),
        ...rv.map(
          (x) => box(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${app.userById(x.userId)?.nama ?? '-'}  ',
                      style: small,
                    ),
                    stars(x.rating),
                  ],
                ),
                Text(x.komentar),
                if (x.fotoUrl != null) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      x.fotoUrl!,
                      height: 140,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        btn(
          b.stok > 0 ? 'Pesan Barang' : 'Stok habis',
          b.stok > 0 ? () => app.go('order', b.id) : null,
          dark: true,
        ),
      ],
    );
  }
}

// ================= KONFIRMASI / BUAT PESANAN =================
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfileState();
}

class _ProfileState extends State<ProfilePage> {
  late final TextEditingController nama;
  late final TextEditingController telepon;
  String err = '';
  bool menyimpan = false;

  @override
  void initState() {
    super.initState();
    nama = TextEditingController(text: app.user?.nama ?? '');
    telepon = TextEditingController(text: app.user?.telepon ?? '');
  }

  @override
  void dispose() {
    nama.dispose();
    telepon.dispose();
    super.dispose();
  }

  Future<void> simpan() async {
    if (nama.text.trim().isEmpty || telepon.text.trim().isEmpty) {
      setState(() => err = 'Nama dan nomor HP wajib diisi');
      return;
    }
    setState(() {
      menyimpan = true;
      err = '';
    });
    final error = await Svc.perbaruiProfil(
      nama.text.trim(),
      telepon.text.trim(),
    );
    if (!mounted) return;
    if (error != null) {
      setState(() {
        menyimpan = false;
        err = error;
      });
      return;
    }
    app.user?.nama = nama.text.trim();
    app.user?.telepon = telepon.text.trim();
    setState(() => menyimpan = false);
    app.refresh();
    toast(context, 'Profil berhasil diperbarui');
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Center(
        child: CircleAvatar(
          radius: 42,
          backgroundColor: kPink,
          child: Text(
            (app.user?.nama ?? 'U').substring(0, 1).toUpperCase(),
            style: const TextStyle(
              color: kPlum,
              fontSize: 34,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
      const SizedBox(height: 18),
      label('Nama'),
      TextField(controller: nama, decoration: deco('Nama lengkap')),
      label('Email'),
      TextField(
        enabled: false,
        controller: TextEditingController(text: app.user?.email ?? ''),
        decoration: deco('Email'),
      ),
      label('Nomor HP'),
      TextField(
        controller: telepon,
        keyboardType: TextInputType.phone,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: deco('Nomor telepon'),
      ),
      if (err.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(err, style: const TextStyle(color: Colors.red)),
        ),
      const SizedBox(height: 14),
      btn(
        menyimpan ? 'Menyimpan...' : 'Simpan Profil',
        menyimpan ? () {} : simpan,
        dark: true,
      ),
      const SizedBox(height: 22),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text('Daftar Alamat', style: bold),
          TextButton(
            onPressed: () => app.go('address'),
            child: const Text('Tambah'),
          ),
        ],
      ),
      if (app.alamat.isEmpty) box(const Text('Belum ada alamat tersimpan')),
      ...app.alamat.map(
        (a) => box(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.location_on_outlined, color: kRose),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${a.label}${a.utama ? ' - Utama' : ''}', style: bold),
                    Text(a.ringkas, style: small),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class AddressPage extends StatefulWidget {
  const AddressPage({super.key});
  @override
  State<AddressPage> createState() => _AddressState();
}

class _AddressState extends State<AddressPage> {
  final wilayah = TextEditingController();
  final jalan = TextEditingController();
  final detail = TextEditingController();
  final nama = TextEditingController();
  final telepon = TextEditingController();
  String labelAlamat = 'Rumah';
  bool utama = false;
  bool menyimpan = false;
  String err = '';

  @override
  void initState() {
    super.initState();
    nama.text = app.user?.nama ?? '';
    telepon.text = app.user?.telepon ?? '';
  }

  Future<void> simpan() async {
    if (wilayah.text.trim().isEmpty ||
        jalan.text.trim().isEmpty ||
        nama.text.trim().isEmpty ||
        telepon.text.trim().isEmpty) {
      setState(
        () => err = 'Alamat, nama penerima, dan nomor telepon wajib diisi',
      );
      return;
    }
    setState(() {
      err = '';
      menyimpan = true;
    });
    final error = await Svc.simpanAlamat({
      'nama_penerima': nama.text.trim(),
      'no_hp': telepon.text.trim(),
      'alamat_lengkap':
          '${jalan.text.trim()}${detail.text.trim().isEmpty ? '' : ', ${detail.text.trim()}'}',
      'provinsi': wilayah.text.trim(),
      'kabupaten_kota': '',
      'kecamatan': '',
      'kelurahan_desa': '',
      'kode_pos': '',
      'catatan': detail.text.trim(),
      'label': labelAlamat,
      'is_default': utama,
    });
    if (!mounted) return;
    if (error != null) {
      setState(() {
        menyimpan = false;
        err = error;
      });
      return;
    }
    await app.muatAlamat();
    if (!mounted) return;
    toast(context, 'Alamat berhasil disimpan');
    app.pop();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      TextField(decoration: deco('Cari alamatmu di sini', icon: Icons.search)),
      const SizedBox(height: 18),
      const Text('Alamat', style: bold),
      const SizedBox(height: 8),
      TextField(
        controller: wilayah,
        decoration: deco('Provinsi, Kota, Kecamatan, Kode Pos'),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: jalan,
        decoration: deco('Nama Jalan, Gedung, No. Rumah'),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: detail,
        maxLines: 2,
        decoration: deco('Detail Lainnya (Cth: Blok / Unit No.)'),
      ),
      const SizedBox(height: 18),
      const Text('Informasi Penerima', style: bold),
      const SizedBox(height: 8),
      TextField(controller: nama, decoration: deco('Nama Lengkap')),
      const SizedBox(height: 10),
      TextField(
        controller: telepon,
        keyboardType: TextInputType.phone,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: deco('Nomor Telepon'),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          const Expanded(child: Text('Atur sebagai Alamat Utama', style: bold)),
          Switch(
            value: utama,
            activeColor: kRose,
            onChanged: (v) => setState(() => utama = v),
          ),
        ],
      ),
      label('Tandai Sebagai'),
      Row(
        children: ['Kantor', 'Rumah'].map((v) {
          final selected = labelAlamat == v;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(v),
              selected: selected,
              selectedColor: kPink,
              onSelected: (_) => setState(() => labelAlamat = v),
            ),
          );
        }).toList(),
      ),
      if (err.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(err, style: const TextStyle(color: Colors.red)),
        ),
      const SizedBox(height: 16),
      btn(
        menyimpan ? 'Menyimpan...' : 'Simpan',
        menyimpan ? () {} : simpan,
        dark: true,
      ),
    ],
  );
}

class OrderPage extends StatefulWidget {
  final int id;
  const OrderPage(this.id, {super.key});
  @override
  State<OrderPage> createState() => _OrderState();
}

class _OrderState extends State<OrderPage> {
  int j = 1;
  int? alamatDipilihId;
  String metode = 'COD', err = '';
  bool proteksi = false;
  String pengiriman = 'Hemat';
  final cat = TextEditingController();
  static const banks = [
    ['BRI', 'Bank BRI', 'No. Rek 1234-5678-9012'],
    ['MDR', 'Bank Mandiri', 'No. Rek 1230-0045-6789'],
    ['BCA', 'Bank BCA', 'No. Rek 8765-4321-00'],
  ];
  Barang get b => app.barangById(widget.id)!;

  @override
  void initState() {
    super.initState();
    final utama = app.alamat.where((a) => a.utama).toList();
    alamatDipilihId = utama.isNotEmpty ? utama.first.id : null;
  }

  void pilihAlamat() {
    if (app.alamat.isEmpty) {
      app.go('address');
      return;
    }
    showModalBottomSheet(
      context: context,
      builder: (d) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          shrinkWrap: true,
          children: [
            const Text(
              'Pilih Alamat',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            ...app.alamat.map(
              (a) => box(
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Radio<int>(
                      value: a.id,
                      groupValue: alamatDipilihId,
                      onChanged: (_) {},
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${a.label}${a.utama ? ' - Utama' : ''}',
                            style: bold,
                          ),
                          Text(a.ringkas, style: small),
                        ],
                      ),
                    ),
                  ],
                ),
                onTap: () {
                  setState(() => alamatDipilihId = a.id);
                  Navigator.pop(d);
                },
              ),
            ),
            btn('Tambah Alamat Baru', () {
              Navigator.pop(d);
              app.go('address');
            }, outline: true),
          ],
        ),
      ),
    );
  }

  void pilih(String m) {
    if (m == 'COD') {
      setState(() => metode = 'COD');
    } else if (m == 'Transfer Bank') {
      showModalBottomSheet(
        context: context,
        builder: (d) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pilih Bank Transfer',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              ...banks.map(
                (k) => ListTile(
                  leading: CircleAvatar(
                    backgroundColor: kPink,
                    child: Text(
                      k[0],
                      style: const TextStyle(fontSize: 10, color: kPlum),
                    ),
                  ),
                  title: Text(k[1]),
                  subtitle: Text(k[2]),
                  onTap: () {
                    setState(() => metode = 'Transfer Bank (${k[0]})');
                    Navigator.pop(d);
                  },
                ),
              ),
              btn('Batal', () => Navigator.pop(d), outline: true),
            ],
          ),
        ),
      );
    } else {
      showModalBottomSheet(
        context: context,
        builder: (d) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Bayar dengan QRIS',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const Icon(Icons.qr_code_2, size: 180),
              const Text(
                'Scan dengan aplikasi e-wallet atau mobile banking apa pun',
                textAlign: TextAlign.center,
                style: small,
              ),
              const SizedBox(height: 8),
              Text('Total Bayar ${rp(b.harga * j)}', style: bold),
              const SizedBox(height: 8),
              btn('Saya Sudah Bayar', () {
                setState(() => metode = 'QRIS (sudah dibayar)');
                Navigator.pop(d);
              }, dark: true),
              const SizedBox(height: 8),
              btn('Batal', () => Navigator.pop(d), outline: true),
            ],
          ),
        ),
      );
    }
  }

  Future<void> buat() async {
    if (j < 1 || j > b.stok) {
      setState(() => err = 'Jumlah harus 1 sampai ${b.stok} (sesuai stok)');
      return;
    }
    final alamatDipilih = app.alamat
        .where((a) => a.id == alamatDipilihId)
        .toList();
    if (alamatDipilih.isEmpty) {
      setState(() => err = 'Lengkapi alamat penerima terlebih dahulu');
      app.go('address');
      return;
    }
    final a = alamatDipilih.first;
    final catatanAlamat =
        'Alamat: ${a.ringkas} | ${cat.text.trim()}'
        '${proteksi ? ' | Proteksi kerusakan Rp500' : ''}'
        ' | Pengiriman: $pengiriman';
    final error = await Svc.buatPesanan(b.id, j, catatanAlamat);
    if (!mounted) return;
    if (error != null) {
      setState(() => err = error);
      return;
    }
    await app.muatPesanan();
    await app.muatBarang();
    toast(context, 'Pesanan dibuat. Menunggu konfirmasi penjual.');
    app.tab('orders');
  }

  Widget opt(String t, String sub) {
    final on = metode.startsWith(t);
    return box(
      Row(
        children: [
          Icon(
            on ? Icons.radio_button_checked : Icons.radio_button_unchecked,
            color: kRose,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(t, style: on ? bold : null)),
          Text(sub, style: small),
        ],
      ),
      onTap: () => pilih(t),
      color: on ? kPink : Colors.white,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = app.users.firstWhere((x) => x.role == 'admin');
    final alamatDipilih = app.alamat
        .where((a) => a.id == alamatDipilihId)
        .toList();
    final alamatUtama = alamatDipilih.isNotEmpty
        ? alamatDipilih
        : app.alamat.where((a) => a.utama).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        box(
          alamatUtama.isEmpty
              ? const Row(
                  children: [
                    Icon(Icons.location_on, color: kRose),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text('Belum ada alamat penerima', style: bold),
                    ),
                    Icon(Icons.chevron_right),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.location_on, color: kRose),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(alamatUtama.first.label, style: bold),
                          Text(alamatUtama.first.ringkas, style: small),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
          onTap: pilihAlamat,
        ),
        box(
          Row(
            children: [
              foto(b.foto, url: b.fotoUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.nama, style: bold),
                    Text('${b.kategori} · ${b.kondisi}', style: small),
                    Text(rp(b.harga)),
                  ],
                ),
              ),
            ],
          ),
          color: kBlush,
        ),
        Text('Penjual: ${s.nama} (${s.email})', style: small),
        Text('Tanggal: ${tgl()}', style: small),
        label('Jumlah (stok ${b.stok})'),
        Row(
          children: [
            IconButton(
              onPressed: () => setState(() {
                if (j > 1) j--;
              }),
              icon: const Icon(Icons.remove_circle_outline),
            ),
            Text(
              '$j',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            IconButton(
              onPressed: () => setState(() => j++),
              icon: const Icon(Icons.add_circle_outline),
            ),
          ],
        ),
        label('Metode Pembayaran'),
        opt('COD', 'Bayar di tempat'),
        opt('Transfer Bank', 'Pilih bank'),
        opt('QRIS', 'Scan QR'),
        Text('Dipilih: $metode', style: small),
        label('Proteksi Kerusakan'),
        box(
          Row(
            children: [
              Checkbox(
                value: proteksi,
                onChanged: (v) => setState(() => proteksi = v ?? false),
              ),
              const Expanded(child: Text('Proteksi kerusakan')),
              const Text('Rp500'),
            ],
          ),
        ),
        label('Catatan untuk penjual (opsional)'),
        TextField(
          controller: cat,
          maxLines: 2,
          decoration: deco('Contoh: COD di kampus'),
        ),
        label('Opsi Pengiriman'),
        box(
          Row(
            children: [
              Radio<String>(
                value: 'Hemat',
                groupValue: pengiriman,
                activeColor: kRose,
                onChanged: (v) => setState(() => pengiriman = v ?? 'Hemat'),
              ),
              const Expanded(child: Text('Hemat')),
              const Text('Rp5.000'),
            ],
          ),
          onTap: () => setState(() => pengiriman = 'Hemat'),
        ),
        box(
          Row(
            children: [
              Radio<String>(
                value: 'Reguler',
                groupValue: pengiriman,
                activeColor: kRose,
                onChanged: (v) => setState(() => pengiriman = v ?? 'Reguler'),
              ),
              const Expanded(child: Text('Reguler')),
              const Text('Rp8.000'),
            ],
          ),
          onTap: () => setState(() => pengiriman = 'Reguler'),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Total'),
            Text(
              rp(
                b.harga * j +
                    (pengiriman == 'Hemat' ? 5000 : 8000) +
                    (proteksi ? 500 : 0),
              ),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        if (err.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              err,
              style: const TextStyle(color: Colors.red, fontSize: 12),
            ),
          ),
        const SizedBox(height: 12),
        btn('Buat Pesanan', buat, dark: true),
      ],
    );
  }
}

// ================= DAFTAR PESANAN (pembeli) / SEMUA PESANAN (penjual) =================
void batalkan(Pesanan o) {
  o.status = 'Dibatalkan';
  final b = app.barangById(o.barangId);
  if (b != null) b.stok += o.jumlah;
  o.riwayat.add('${tgl()}, ${jam()} - Pesanan dibatalkan');
  app.refresh();
}

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});
  @override
  State<OrdersPage> createState() => _OrdersState();
}

class _OrdersState extends State<OrdersPage> {
  String f = 'Semua';
  @override
  Widget build(BuildContext context) {
    var list = app.admin
        ? app.pesanan.toList()
        : app.pesanan
              .where((o) => o.pemesanId == null || o.pemesanId == Svc.idSaya)
              .toList();
    if (f == 'Berjalan') {
      list = list
          .where((o) => o.status == 'Dipesan' || o.status == 'Dikonfirmasi')
          .toList();
    }
    if (f == 'Selesai') {
      list = list.where((o) => o.status == 'Selesai').toList();
    }
    list = list.reversed.toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: ['Semua', 'Berjalan', 'Selesai']
              .map(
                (c) => Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(c),
                    selected: f == c,
                    selectedColor: kPink,
                    onSelected: (_) => setState(() => f = c),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 10),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Belum ada pesanan')),
          ),
        ...list.map((o) {
          final b = app.barangById(o.barangId);
          if (b == null) return const SizedBox();
          final nm = app.userById(o.userId)?.nama ?? '';
          final reviewed = app.ulasan.any(
            (x) =>
                x.barangId == o.barangId &&
                (x.authUserId == o.pemesanId || x.userId == o.userId),
          );
          return box(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    foto(b.foto, s: 56, url: b.fotoUrl),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(b.nama, style: bold),
                          Text('${rp(o.total)} · ${o.jumlah} pcs'),
                          Text(
                            app.admin ? '${o.tanggal} · $nm' : o.tanggal,
                            style: small,
                          ),
                        ],
                      ),
                    ),
                    badge(o.status),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    sbtn(
                      app.admin ? 'Lihat Detail' : 'Lacak Pesanan',
                      () => app.go('odetail', o.id),
                    ),
                    if (!app.admin && o.status == 'Dipesan')
                      sbtn('Batalkan', () => batalkan(o), dark: false),
                    if (!app.admin && o.status == 'Selesai' && !reviewed)
                      sbtn(
                        'Beri Ulasan',
                        () => app.go('odetail', o.id),
                        dark: false,
                      ),
                    if (!app.admin && reviewed)
                      const Chip(label: Text('Sudah diulas')),
                  ],
                ),
              ],
            ),
            onTap: () => app.go('odetail', o.id),
          );
        }),
      ],
    );
  }
}

// ================= DETAIL PESANAN + LACAK + ULASAN =================
class OrderDetailPage extends StatefulWidget {
  final int id;
  const OrderDetailPage(this.id, {super.key});
  @override
  State<OrderDetailPage> createState() => _ODState();
}

class _ODState extends State<OrderDetailPage> {
  int rating = 5;
  final kom = TextEditingController();
  String err = '';
  XFile? fotoUlasan;
  Uint8List? fotoUlasanBytes;
  static const steps = ['Dipesan', 'Dikonfirmasi', 'Selesai'];

  Future<void> maju(Pesanan o) async {
    final i = steps.indexOf(o.status);
    if (i < 0 || i >= 2) return;
    final error = await Svc.majuStatus(o.id);
    if (!mounted) return;
    if (error != null) {
      setState(() => err = error);
      return;
    }
    await app.muatPesanan();
    await app.muatBarang();
  }

  Future<void> ambilFotoUlasan() async {
    try {
      final foto = await ambilKamera();
      if (foto == null) {
        if (!mounted) return;
        setState(
          () => err = 'Kamera tidak dapat dibuka. Izinkan akses kamera pada browser atau perangkat.',
        );
        return;
      }
      final bytes = await foto.readAsBytes();
      if (!mounted) return;
      setState(() {
        fotoUlasan = foto;
        fotoUlasanBytes = bytes;
        err = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => err = 'Foto tidak dapat dipilih: $e');
    }
  }

  Future<void> kirim(Pesanan o) async {
    if (kom.text.trim().isEmpty) {
      setState(() => err = 'Komentar wajib diisi');
      return;
    }
    if (kom.text.trim().length < 50) {
      setState(() => err = 'Ulasan minimal 50 karakter');
      return;
    }
    if (fotoUlasan == null) {
      setState(() => err = 'Foto ulasan wajib diambil langsung dari kamera');
      return;
    }
    setState(() => err = '');
    String? fotoUrl;
    if (fotoUlasan != null) {
      try {
        fotoUrl = await Svc.uploadFotoUlasan(fotoUlasan!);
      } catch (e) {
        if (!mounted) return;
        setState(() => err = 'Gagal mengunggah foto ulasan: $e');
        return;
      }
    }
    final error = await Svc.tambahUlasan(
      o.barangId,
      rating,
      kom.text.trim(),
      fotoUrl: fotoUrl,
    );
    if (!mounted) return;
    if (error != null) {
      setState(() => err = error);
      return;
    }
    await app.muatUlasan();
    toast(context, 'Ulasan terkirim. Terima kasih!');
    app.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final o = app.pesanan.firstWhere((x) => x.id == widget.id);
    final b = app.barangById(o.barangId)!;
    final u = app.userById(o.userId);
    final cur = steps.indexOf(o.status);
    final reviewed = app.ulasan.any(
      (x) =>
          x.barangId == o.barangId &&
          (x.authUserId == o.pemesanId || x.userId == o.userId),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: List.generate(3, (i) {
            final on = i <= cur;
            return Expanded(
              child: Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: on ? kRose : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: kPlum),
                ),
                child: Column(
                  children: [
                    Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: on ? Colors.white : kPlum,
                      ),
                    ),
                    Text(
                      steps[i],
                      style: TextStyle(
                        fontSize: 11,
                        color: on ? Colors.white : kPlum,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
        if (o.status == 'Dibatalkan')
          box(
            const Text(
              'Pesanan dibatalkan',
              style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
            ),
            color: kBlush,
          ),
        const SizedBox(height: 10),
        box(
          Row(
            children: [
              foto(b.foto, url: b.fotoUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.nama, style: bold),
                    Text('${o.jumlah} x ${rp(b.harga)}'),
                    Text('Total ${rp(o.total)}', style: bold),
                  ],
                ),
              ),
            ],
          ),
        ),
        Text('Tanggal: ${o.tanggal}', style: small),
        Text('Pembeli: ${u?.nama ?? '-'} (${u?.email ?? '-'})', style: small),
        Text('Pembayaran: ${o.metode}', style: small),
        Text('Catatan: ${o.catatan.isEmpty ? '-' : o.catatan}', style: small),
        const SizedBox(height: 12),
        const Text('Riwayat Status', style: bold),
        const SizedBox(height: 6),
        ...o.riwayat.reversed.map(
          (r) => box(
            Row(
              children: [
                const Icon(Icons.circle, size: 8, color: kRose),
                const SizedBox(width: 8),
                Expanded(child: Text(r)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (app.admin && o.status == 'Dipesan')
          btn('Konfirmasi Pesanan', () => maju(o), dark: true),
        if (app.admin && o.status == 'Dikonfirmasi')
          btn('Proses Penyelesaian Pesanan', () => maju(o), dark: true),
        if (!app.admin && o.status == 'Dipesan')
          box(
            const Text('Menunggu konfirmasi penjual', style: bold),
            color: kPink,
          ),
        if (!app.admin && o.status == 'Dikonfirmasi')
          box(
            const Text(
              'Pesanan dikonfirmasi penjual, sedang diproses',
              style: bold,
            ),
            color: kPink,
          ),
        if (!app.admin && o.status == 'Selesai' && !reviewed) ...[
          const Text('Berikan Ulasan', style: bold),
          const SizedBox(height: 6),
          drop('★' * rating, [
            '★★★★★',
            '★★★★',
            '★★★',
            '★★',
            '★',
          ], (v) => setState(() => rating = v.length)),
          const SizedBox(height: 8),
          const Text('Tambah foto', style: bold),
          const SizedBox(height: 6),
          InkWell(
            onTap: ambilFotoUlasan,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 140,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: kBlush,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kLine, style: BorderStyle.solid),
              ),
              child: fotoUlasanBytes == null
                  ? const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.camera_alt_outlined, size: 38, color: kRose),
                        SizedBox(height: 8),
                        Text('Ambil foto langsung dari kamera'),
                      ],
                    )
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        fotoUlasanBytes!,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: 140,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          const Text('Tulis ulasan minimal 50 karakter', style: bold),
          const SizedBox(height: 6),
          TextField(
            controller: kom,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: deco('Ceritakan pengalamanmu'),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Text('${kom.text.length} karakter', style: small),
          ),
          if (err.isNotEmpty)
            Text(err, style: const TextStyle(color: Colors.red, fontSize: 12)),
          const SizedBox(height: 8),
          btn('Kirim Ulasan', () => kirim(o), dark: true),
        ],
        if (!app.admin && reviewed)
          box(const Text('Ulasan sudah terkirim', style: bold), color: kBlush),
      ],
    );
  }
}

// ================= DASHBOARD PENJUAL =================
class DashPage extends StatelessWidget {
  const DashPage({super.key});
  Widget stat(String l, int v) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: kBlush,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: kLine),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(l, style: small),
        Text(
          '$v',
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: kPlum,
          ),
        ),
      ],
    ),
  );
  int c(String s) => app.pesanan.where((o) => o.status == s).length;
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.9,
        children: [
          stat('Total barang', app.barang.length),
          stat(
            'Total pembeli',
            app.pesanan.map((o) => o.userId).toSet().length,
          ),
          stat('Dipesan', c('Dipesan')),
          stat('Dikonfirmasi', c('Dikonfirmasi')),
          stat('Selesai', c('Selesai')),
          stat('Total pesanan', app.pesanan.length),
        ],
      ),
      const SizedBox(height: 16),
      btn('Kelola Data Barang', () => app.tab('items'), dark: true),
      const SizedBox(height: 8),
      btn('Lihat Semua Pesanan', () => app.tab('orders'), outline: true),
    ],
  );
}

// ================= KELOLA BARANG (CRUD) =================
class ItemsPage extends StatefulWidget {
  const ItemsPage({super.key});
  @override
  State<ItemsPage> createState() => _ItemsState();
}

class _ItemsState extends State<ItemsPage> {
  String q = '';

  void hapus(Barang b) {
    if (app.pesanan.any((o) => o.barangId == b.id)) {
      toast(context, 'Barang sudah pernah dipesan, tidak bisa dihapus');
      return;
    }
    showDialog(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Hapus barang?'),
        content: Text('${b.nama} akan dihapus beserta ulasannya.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kPlum),
            onPressed: () async {
              Navigator.pop(d);
              try {
                // Hapus juga di Supabase (perlu login sebagai penjual)
                final errLogin = await Svc.masuk(
                  app.user!.email,
                  app.user!.password,
                  'admin',
                );
                if (errLogin != null) throw Exception(errLogin);
                await Supabase.instance.client
                    .from('barang')
                    .delete()
                    .eq('id', b.id);
              } catch (ex) {
                if (!mounted) return;
                toast(context, 'Gagal menghapus di database: $ex');
                return;
              }
              app.barang.remove(b);
              app.ulasan.removeWhere((x) => x.barangId == b.id);
              app.refresh();
            },
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = app.barang
        .where((b) => b.nama.toLowerCase().contains(q.toLowerCase()))
        .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: (v) => setState(() => q = v),
                decoration: deco('Cari barang...', icon: Icons.search),
              ),
            ),
            const SizedBox(width: 8),
            sbtn('+ Tambah', () => app.go('form')),
          ],
        ),
        const SizedBox(height: 10),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Barang tidak ditemukan')),
          ),
        ...list.map(
          (b) => box(
            Row(
              children: [
                foto(b.foto, url: b.fotoUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(b.nama, style: bold),
                      Text(
                        '${b.kategori} · ${b.kondisi} · stok ${b.stok}',
                        style: small,
                      ),
                      Text(rp(b.harga), style: bold),
                      Row(
                        children: [
                          sbtn('Edit', () => app.go('form', b.id), dark: false),
                          const SizedBox(width: 6),
                          sbtn('Hapus', () => hapus(b)),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ================= FORM TAMBAH / EDIT BARANG + KAMERA =================
class FormPage extends StatefulWidget {
  final int? id;
  const FormPage(this.id, {super.key});
  @override
  State<FormPage> createState() => _FormState();
}

class _FormState extends State<FormPage> {
  final nama = TextEditingController(),
      harga = TextEditingController(),
      stok = TextEditingController(text: '1'),
      desk = TextEditingController();
  String kat = app.kategori.first, kond = 'Baik', err = '';
  bool adaFoto = false;

  XFile? fotoBaru; // foto yang baru diambil kamera
  Uint8List? fotoBytes; // isi foto untuk pratinjau
  String? fotoUrl; // link foto lama (saat edit barang)
  bool menyimpan = false;

  @override
  void initState() {
    super.initState();
    if (widget.id != null) {
      final b = app.barangById(widget.id!)!;
      nama.text = b.nama;
      harga.text = '${b.harga}';
      stok.text = '${b.stok}';
      desk.text = b.deskripsi;
      kat = b.kategori;
      kond = b.kondisi;
      adaFoto = b.foto;
      fotoUrl = b.fotoUrl;
    }
  }

  // Tombol kamera: ambil foto, simpan untuk pratinjau
  Future<void> ambilFoto() async {
    try {
      final f = await ambilKamera();
      if (f == null) {
        if (!mounted) return;
        setState(
          () => err = 'Kamera tidak dapat dibuka. Izinkan akses kamera pada browser atau perangkat.',
        );
        return;
      }
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      setState(() {
        fotoBaru = f;
        fotoBytes = bytes;
        adaFoto = true;
        err = '';
      });
    } catch (ex) {
      if (!mounted) return;
      setState(() => err = 'Kamera tidak bisa dibuka: $ex');
    }
  }

  Future<void> simpan() async {
    final h = int.tryParse(harga.text.trim()),
        s = int.tryParse(stok.text.trim());
    String m = '';
    if (nama.text.trim().isEmpty) {
      m = 'Nama barang wajib diisi';
    } else if (h == null || h <= 0) {
      m = 'Harga harus angka lebih dari 0';
    } else if (s == null || s < 0) {
      m = 'Stok harus angka 0 atau lebih';
    } else if (!adaFoto) {
      m = 'Foto barang wajib diambil';
    }
    if (m.isNotEmpty) {
      setState(() => err = m);
      return;
    }

    setState(() {
      err = '';
      menyimpan = true;
    });

    try {
      // 1) Login ke Supabase sebagai penjual (login aplikasi ini masih di memori)
      final errLogin = await Svc.masuk(
        app.user!.email,
        app.user!.password,
        'admin',
      );
      if (errLogin != null) throw Exception(errLogin);

      // 2) Unggah foto baru (kalau ada) ke Storage
      String? url = fotoUrl;
      if (fotoBaru != null) {
        url = await Svc.uploadFoto(fotoBaru!);
      }

      // 3) Simpan data barang ke tabel Supabase
      final sb = Supabase.instance.client;
      final kt = await sb
          .from('kategori')
          .select('id')
          .eq('nama_kategori', kat)
          .single();
      final data = {
        'kategori_id': kt['id'],
        'nama': nama.text.trim(),
        'deskripsi': desk.text.trim(),
        'kondisi': kond,
        'harga': h,
        'stok': s,
        'foto_url': url,
        'penjual_id': Svc.idSaya,
      };

      int idBaru;
      if (widget.id == null) {
        final row = await sb.from('barang').insert(data).select().single();
        idBaru = (row['id'] as num).toInt();
      } else {
        await sb.from('barang').update(data).eq('id', widget.id!);
        idBaru = widget.id!;
      }

      // 4) Perbarui daftar di aplikasi
      if (widget.id == null) {
        app.barang.add(
          Barang(
            idBaru,
            nama.text.trim(),
            kat,
            kond,
            h!,
            s!,
            desk.text.trim(),
            true,
          )..fotoUrl = url,
        );
      } else {
        final b = app.barangById(widget.id!)!;
        b.nama = nama.text.trim();
        b.kategori = kat;
        b.kondisi = kond;
        b.harga = h!;
        b.stok = s!;
        b.deskripsi = desk.text.trim();
        b.foto = true;
        b.fotoUrl = url;
      }
    } catch (ex) {
      if (!mounted) return;
      setState(() {
        menyimpan = false;
        err = 'Gagal menyimpan: $ex';
      });
      return;
    }

    if (!mounted) return;
    toast(context, 'Data barang disimpan');
    app.pop();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      label('Nama Barang'),
      TextField(controller: nama, decoration: deco('Contoh: Jaket Denim')),
      label('Kategori'),
      drop(kat, app.kategori, (v) => setState(() => kat = v)),
      label('Harga (Rp)'),
      TextField(
        controller: harga,
        keyboardType: TextInputType.number,
        decoration: deco('0'),
      ),
      label('Kondisi'),
      drop(kond, [
        'Seperti baru',
        'Baik',
        'Cukup',
      ], (v) => setState(() => kond = v)),
      label('Stok'),
      TextField(
        controller: stok,
        keyboardType: TextInputType.number,
        decoration: deco('1'),
      ),
      label('Deskripsi'),
      TextField(
        controller: desk,
        maxLines: 2,
        decoration: deco('Kondisi dan kelengkapan barang'),
      ),
      const SizedBox(height: 12),
      Container(
        height: 130,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: adaFoto ? kBlush : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kRose),
        ),
        child: fotoBytes != null
            ? Image.memory(
                fotoBytes!,
                fit: BoxFit.cover,
                width: double.infinity,
              )
            : fotoUrl != null
            ? Image.network(
                fotoUrl!,
                fit: BoxFit.cover,
                width: double.infinity,
                errorBuilder: (c, e, st) => const Center(
                  child: Icon(Icons.broken_image_outlined, color: kRose),
                ),
              )
            : Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      adaFoto
                          ? Icons.check_circle
                          : Icons.photo_camera_outlined,
                      size: 40,
                      color: kRose,
                    ),
                    Text(
                      adaFoto
                          ? 'Foto tersimpan (dari kamera)'
                          : 'Belum ada foto',
                      style: small,
                    ),
                  ],
                ),
              ),
      ),
      const SizedBox(height: 8),
      btn('Ambil Foto dengan Kamera', ambilFoto, outline: true),
      if (err.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            err,
            style: const TextStyle(color: Colors.red, fontSize: 12),
          ),
        ),
      const SizedBox(height: 12),
      btn(
        menyimpan ? 'Menyimpan...' : 'Simpan Data Barang',
        menyimpan ? null : simpan,
        dark: true,
      ),
    ],
  );
}
