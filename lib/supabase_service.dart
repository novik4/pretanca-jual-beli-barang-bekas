// lib/supabase_service.dart
// Semua urusan ke Supabase ada di file ini, jadi layar (UI) cukup memanggil Svc.xxx().
// Aturan: fungsi yang menulis data mengembalikan null kalau sukses,
// atau teks pesan error kalau gagal (langsung bisa ditampilkan ke pengguna).
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Isi dari Supabase: Project Settings > API (lihat tutorial).
// JANGAN pakai service_role / secret key di sini.
const supabaseUrl = 'https://aqrxhzxjbtyxmslrzsor.supabase.co';
const supabaseAnonKey = 'sb_publishable_DGoUUd6zKtWap-WW_mV-RA_SN1KElZR';

SupabaseClient get sb => Supabase.instance.client;

class Svc {
  // ---------- Mulai ----------
  static Future<void> init() async {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabaseAnonKey,
    );
  }

  static Future<String?> _coba(Future<void> Function() f) async {
    try {
      await f();
      return null;
    } on PostgrestException catch (e) {
      if (e.code == '23503')
        return 'Data masih dipakai data lain, tidak bisa dihapus';
      if (e.code == '42501') {
        return 'Akun belum dapat disimpan: aktifkan policy/trigger users di Supabase';
      }
      return e.message;
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      return 'Terjadi kesalahan: $e';
    }
  }

  // ---------- Login, register, sesi (F1 dan T4) ----------
  // roleDipilih: 'admin' (penjual) atau 'pembeli'
  static Future<String?> masuk(
    String email,
    String password,
    String roleDipilih,
  ) async {
    try {
      final res = await sb.auth.signInWithPassword(
        email: email,
        password: password,
      );
      final row = await sb
          .from('users')
          .select()
          .eq('id', res.user!.id)
          .single();
      if (row['role'] != roleDipilih) {
        await sb.auth.signOut();
        return roleDipilih == 'admin'
            ? 'Akun ini bukan akun penjual'
            : 'Akun ini bukan akun pembeli';
      }
      return null;
    } on AuthException catch (e) {
      return e.message.contains('Invalid login')
          ? 'Email atau password salah'
          : e.message;
    } catch (e) {
      return 'Gagal masuk: $e';
    }
  }

  // Register membuat akun pembeli atau penjual sesuai pilihan.
  static Future<String?> daftar(
    String nama,
    String email,
    String password, {
    String role = 'pembeli',
  }) async {
    final err = await _coba(() async {
      await sb.auth.signUp(
        email: email,
        password: password,
        data: {'nama': nama, 'role': role},
      );
    });
    if (err != null) return err;
    try {
      await sb.auth.signOut(); // supaya kembali ke layar login
    } catch (_) {}
    return null;
  }

  static Future<void> keluar() => sb.auth.signOut();

  // Dipanggil saat aplikasi dibuka: kalau masih login, kembalikan data profil (T4)
  static Future<Map<String, dynamic>?> sesiAktif() async {
    final u = sb.auth.currentUser;
    if (u == null) return null;
    try {
      return await sb.from('users').select().eq('id', u.id).single();
    } catch (_) {
      return null;
    }
  }

  static Future<String?> perbaruiProfil(String nama, String telepon) =>
      _coba(() async {
        await sb
            .from('users')
            .update({'nama': nama, 'telepon': telepon})
            .eq('id', idSaya!);
      });

  static String? get idSaya => sb.auth.currentUser?.id;

  // ---------- Kategori (referensi) ----------
  static Future<List<Map<String, dynamic>>> kategori() =>
      sb.from('kategori').select().order('id');

  // ---------- Barang (F2) ----------
  // Hasil: id, nama, deskripsi, kondisi, harga, stok, foto_url, kategori_id, kategori:{nama_kategori}
  static Future<List<Map<String, dynamic>>> barang() =>
      sb.from('barang').select('*, kategori(nama_kategori)').order('id');

  // data: {kategori_id, nama, deskripsi, kondisi, harga, stok, foto_url}
  static Future<String?> simpanBarang(Map<String, dynamic> data, {int? id}) =>
      _coba(() async {
        if (id == null) {
          await sb.from('barang').insert(data);
        } else {
          await sb.from('barang').update(data).eq('id', id);
        }
      });

  static Future<String?> hapusBarang(int id) => _coba(() async {
    await sb.from('barang').delete().eq('id', id);
  });

  // ---------- Kamera + Storage (F6) ----------
  // 1) buka kamera  2) upload ke bucket 'foto-barang'  3) hasilnya link foto
  static Future<XFile?> ambilFoto() => ImagePicker().pickImage(
    source: ImageSource.camera,
    imageQuality: 70,
    maxWidth: 1280,
  );

  static Future<String> uploadFoto(XFile foto) async {
    final bytes = await foto.readAsBytes(); // jalan di HP maupun web
    final path = 'barang/${DateTime.now().millisecondsSinceEpoch}.jpg';
    await sb.storage
        .from('foto-barang')
        .uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: true,
          ),
        );
    return sb.storage
        .from('foto-barang')
        .getPublicUrl(path); // simpan ke kolom foto_url
  }

  // ---------- Pemesanan (F3) ----------
  // Pembeli hanya mendapat pesanannya sendiri, penjual mendapat semua (diatur database)
  static Future<List<Map<String, dynamic>>> pesanan() => sb
      .from('pemesanan')
      .select(
        '*, barang(nama, harga, foto_url, kategori(nama_kategori)), users(nama, email)',
      )
      .order('id', ascending: false);

  static Future<String?> buatPesanan(
    int barangId,
    int jumlah,
    String catatan,
  ) => _coba(() async {
    await sb.rpc(
      'buat_pesanan',
      params: {
        'p_barang_id': barangId,
        'p_jumlah': jumlah,
        'p_catatan': catatan,
      },
    );
  });

  // Hanya penjual; maju satu tahap: dipesan > dikonfirmasi > selesai
  static Future<String?> majuStatus(int pesananId) => _coba(() async {
    await sb.rpc('maju_status', params: {'p_id': pesananId});
  });

  // ---------- Alamat penerima ----------
  static Future<List<Map<String, dynamic>>> alamat() => sb
      .from('alamat_user')
      .select()
      .eq('user_id', idSaya!)
      .order('is_default', ascending: false)
      .order('id');

  static Future<String?> simpanAlamat(Map<String, dynamic> data) =>
      _coba(() async {
        if (data['is_default'] == true) {
          await sb
              .from('alamat_user')
              .update({'is_default': false})
              .eq('user_id', idSaya!);
        }
        await sb.from('alamat_user').insert({...data, 'user_id': idSaya});
      });

  static Future<String> uploadFotoUlasan(XFile foto) async {
    final bytes = await foto.readAsBytes();
    final path =
        'ulasan/${idSaya}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await sb.storage
        .from('foto-ulasan')
        .uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: true,
          ),
        );
    return sb.storage.from('foto-ulasan').getPublicUrl(path);
  }

  // ---------- Ulasan ----------
  static Future<List<Map<String, dynamic>>> ulasan() =>
      sb.from('ulasan').select('*, users(nama)').order('id', ascending: false);

  static Future<String?> tambahUlasan(
    int barangId,
    int rating,
    String komentar, {
    String? fotoUrl,
  }) => _coba(() async {
    final data = <String, dynamic>{
      'barang_id': barangId,
      'user_id': idSaya,
      'rating': rating,
      'komentar': komentar,
    };
    if (fotoUrl != null) data['foto_url'] = fotoUrl;
    await sb.from('ulasan').insert(data);
  });

  static Future<String?> hapusUlasan(int id) => _coba(() async {
    await sb.from('ulasan').delete().eq('id', id);
  });
}
