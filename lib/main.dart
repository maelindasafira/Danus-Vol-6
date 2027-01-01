import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'excel_mingguan.dart';
import 'export_helper.dart';
import 'firebase_options.dart';
import 'store.dart';

const hijau = Color(0xFF1F5C45);
const kuning = Color(0xFFF2B705);
const merah = Color(0xFFB3261E);

final fs = FirebaseFirestore.instance;
User get aku => FirebaseAuth.instance.currentUser!;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(MaterialApp(
    title: 'Danus',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorSchemeSeed: hijau,
      inputDecorationTheme:
          const InputDecorationTheme(border: OutlineInputBorder()),
    ),
    home: StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      builder: (_, s) => (s.data?.displayName ?? '').isEmpty
          ? const LoginPage()
          : const HomePage(),
    ),
  ));
}

String rupiah(int n) =>
    '${n < 0 ? '-' : ''}Rp${n.abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')}';

String kunci(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String tampil(String k) {
  const bulan = [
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
    'Des'
  ];
  final d = DateTime.parse(k);
  return '${d.day} ${bulan[d.month - 1]} ${d.year}';
}

class Trx {
  final bool masuk;
  final Map<String, dynamic> d;
  final DocumentReference ref;
  Trx(this.masuk, this.d, this.ref);

  String get judul =>
      masuk ? '${d['produk']} × ${d['jumlah']}' : d['nama_item'];
  int get nilai => (d[masuk ? 'total' : 'nominal'] as num).toInt();
  int get qty => masuk ? ((d['jumlah'] as num?)?.toInt() ?? 1) : 1;
  int get hppSatuan => masuk ? ((d['hpp'] as num?)?.toInt() ?? 0) : 0;
  int get totalHpp => masuk ? hppSatuan * qty : 0;
  int get profit => masuk ? (nilai - totalHpp) : -nilai;
  String get tanggal => d['tanggal'];
  DateTime get waktu => (d['waktu'] as Timestamp).toDate();
  // Data lama belum punya waktu_input, jadi pakai jam HP.
  bool get jamServer => d['waktu_input'] != null;
  DateTime get waktuInput =>
      ((d['waktu_input'] ?? d['waktu']) as Timestamp).toDate();
}

int jumlahkan(Iterable<Trx> list, bool masuk) =>
    list.where((t) => t.masuk == masuk).fold(0, (a, t) => a + t.nilai);

int jumlahkanHpp(Iterable<Trx> list) =>
    list.where((t) => t.masuk).fold(0, (a, t) => a + t.totalHpp);

void simpanData(String koleksi, Map<String, dynamic> isi) {
  final now = DateTime.now();
  fs.collection(koleksi).add({
    ...isi,
    'nama': aku.displayName,
    'uid': aku.uid,
    'tanggal': kunci(now),
    'waktu': Timestamp.fromDate(now),
    'waktu_input': FieldValue.serverTimestamp(),
  });
}

Future<bool> yakin(BuildContext context, String judul) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Hapus $judul?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Hapus')),
        ],
      ),
    ) ??
    false;

class Baris extends StatelessWidget {
  final Trx t;
  const Baris(this.t, {super.key});

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: Icon(t.masuk ? Icons.south_west : Icons.north_east,
              color: t.masuk ? hijau : merah),
          title: Text(t.judul),
          subtitle: Text(t.masuk
              ? 'Diinput ${t.d['nama']} • Profit ${rupiah(t.profit)}'
              : 'Diinput ${t.d['nama']}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('${t.masuk ? '+' : '-'}${rupiah(t.nilai)}',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: t.masuk ? hijau : merah)),
            // Transaksi lapak yang sudah ditutup hanya lewat Koreksi hitungan.
            if (t.d['lapak_id'] == null ||
                (t.masuk && t.d['lapak_id'] == lapakAktif))
            PopupMenuButton<String>(
              onSelected: (aksi) async {
                if (aksi == 'ubah') {
                  showDialog(context: context, builder: (_) => FormUbah(t));
                } else if (await yakin(context, t.judul)) {
                  final produkId = t.d['produk_id'] as String?;
                  if (t.masuk && produkId != null && produkId.isNotEmpty) {
                    fs.collection('produk').doc(produkId).update({
                      'stok': FieldValue.increment(t.qty),
                    }).catchError((_) {});
                  }
                  t.ref.delete();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'ubah', child: Text('Ubah')),
                PopupMenuItem(value: 'hapus', child: Text('Hapus')),
              ],
            ),
          ]),
        ),
      );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final nama = TextEditingController();

  Future<void> masuk() async {
    final n = nama.text.trim();
    if (n.isEmpty) return;
    try {
      final auth = FirebaseAuth.instance;
      final user = auth.currentUser ?? (await auth.signInAnonymously()).user!;
      await user.updateDisplayName(n);
      await user.reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal masuk: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(children: [
              const Icon(Icons.storefront, size: 72, color: hijau),
              const Text('Catatan Danus',
                  style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
              const SizedBox(height: 28),
              TextField(
                  controller: nama,
                  decoration: const InputDecoration(labelText: 'Nama kamu'),
                  onSubmitted: (_) => masuk()),
              const SizedBox(height: 14),
              SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                      onPressed: masuk, child: const Text('Masuk'))),
            ]),
          ),
        ),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  bool terbaru = true;
  DateTimeRange? rentang;

  final jual = fs.collection('penjualan').snapshots();
  final keluar = fs.collection('pengeluaran').snapshots();
  final produk = fs.collection('produk').orderBy('nama_produk').snapshots();

  List<Trx> _filterRentang(List<Trx> semua) {
    final r = rentang;
    if (r == null) return semua;
    return semua
        .where((t) =>
            t.tanggal.compareTo(kunci(r.start)) >= 0 &&
            t.tanggal.compareTo(kunci(r.end)) <= 0)
        .toList();
  }

  String _labelPeriode() {
    final r = rentang;
    if (r == null) return 'Semua Periode';
    return '${tampil(kunci(r.start))} - ${tampil(kunci(r.end))}';
  }

  @override
  void initState() {
    super.initState();
    fs
        .collection('lapak')
        .where('status', isEqualTo: 'buka')
        .snapshots()
        .listen((s) {
      if (mounted) {
        setState(
            () => lapakAktif = s.docs.isEmpty ? null : s.docs.first.id);
      }
    }, onError: (_) {});
  }

  Future<void> _jalankanEkspor(List<Trx> semua, {required bool isPdf}) async {
    final data = _filterRentang(semua);
    final totalPenjualan = jumlahkan(data, true);
    final totalHpp = jumlahkanHpp(data);
    final labaKotor = totalPenjualan - totalHpp;
    final bebanOperasional = jumlahkan(data, false);
    final profitBersih = labaKotor - bebanOperasional;

    final transaksiList = data
        .map((t) => {
              'tanggal': t.tanggal,
              'tipe': t.masuk ? 'Pemasukan' : 'Pengeluaran',
              'judul': t.d['metode'] == null
                  ? t.judul
                  : '${t.judul} (${t.d['metode']})',
              'qty': t.qty,
              'nominal': t.nilai,
              'hpp_satuan': t.hppSatuan,
              'total_hpp': t.totalHpp,
              'profit': t.profit,
              'penginput': t.d['nama'] ?? '-',
              'waktu_input': t.waktuInput,
              'jam_server': t.jamServer,
            })
        .toList();

    final dokumen =
        await fs.collection('lapak').where('status', isEqualTo: 'tutup').get();
    final r = rentang;
    final lapakList = [
      for (final l in dokumen.docs)
        if (r == null ||
            ((l.data()['tanggal'] as String).compareTo(kunci(r.start)) >= 0 &&
                (l.data()['tanggal'] as String).compareTo(kunci(r.end)) <= 0))
          ringkasLapak(l.data()),
    ];

    if (isPdf) {
      await ExportHelper.exportPdf(
        transaksiList: transaksiList,
        periodeLabel: _labelPeriode(),
        totalPenjualan: totalPenjualan,
        totalHpp: totalHpp,
        labaKotor: labaKotor,
        bebanOperasional: bebanOperasional,
        profitBersih: profitBersih,
        lapakList: lapakList,
      );
    } else {
      await ExportHelper.exportExcel(
        transaksiList: transaksiList,
        periodeLabel: _labelPeriode(),
        lapakList: lapakList,
      );
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: jual,
        builder: (_, a) => StreamBuilder(
          stream: keluar,
          builder: (_, b) => StreamBuilder(
            stream: produk,
            builder: (context, p) {
              final error = a.error ?? b.error ?? p.error;
              if (error != null) {
                return Scaffold(
                    body: Center(child: Text('Gagal memuat: $error')));
              }
              if (!a.hasData || !b.hasData || !p.hasData) {
                return const Scaffold(
                    body: Center(child: CircularProgressIndicator()));
              }
              final semua = [
                for (final d in a.data!.docs) Trx(true, d.data(), d.reference),
                for (final d in b.data!.docs) Trx(false, d.data(), d.reference),
              ]..sort((x, y) => y.waktu.compareTo(x.waktu));
              final katalog = p.data!.docs;

              return Scaffold(
                appBar: AppBar(
                  title: Text([
                    'Halo, ${aku.displayName}',
                    'Riwayat & Laporan',
                    'Produk & Stok'
                  ][tab]),
                  actions: tab == 1
                      ? [
                          IconButton(
                            tooltip: 'Ekspor Excel (per minggu)',
                            icon: const Icon(Icons.table_view),
                            onPressed: () =>
                                _jalankanEkspor(semua, isPdf: false),
                          ),
                          IconButton(
                            tooltip: 'Cetak / Unduh PDF',
                            icon: const Icon(Icons.picture_as_pdf),
                            onPressed: () =>
                                _jalankanEkspor(semua, isPdf: true),
                          ),
                        ]
                      : null,
                ),
                body: [
                  () => beranda(semua, katalog),
                  () => riwayat(semua),
                  () => daftarProduk(katalog),
                ][tab](),
                floatingActionButton: tab != 2
                    ? null
                    : FloatingActionButton.extended(
                        onPressed: () => showDialog(
                            context: context,
                            builder: (_) => const FormDua(produk: true)),
                        icon: const Icon(Icons.add),
                        label: const Text('Tambah produk')),
                bottomNavigationBar: NavigationBar(
                  selectedIndex: tab,
                  onDestinationSelected: (i) => setState(() => tab = i),
                  destinations: const [
                    NavigationDestination(
                        icon: Icon(Icons.home), label: 'Beranda'),
                    NavigationDestination(
                        icon: Icon(Icons.history), label: 'Riwayat'),
                    NavigationDestination(
                        icon: Icon(Icons.inventory_2), label: 'Produk'),
                  ],
                ),
              );
            },
          ),
        ),
      );

  Widget angka(String label, int n) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
          Text(rupiah(n),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700)),
        ]),
      );

  Widget beranda(List<Trx> semua,
      List<QueryDocumentSnapshot<Map<String, dynamic>>> katalog) {
    final hari =
        semua.where((t) => t.tanggal == kunci(DateTime.now())).toList();
    final masukHari = jumlahkan(hari, true);
    final hppHari = jumlahkanHpp(hari);
    final keluarHari = jumlahkan(hari, false);
    final profitBersihHari = (masukHari - hppHari) - keluarHari;

    final totalMasuk = jumlahkan(semua, true);
    final totalHpp = jumlahkanHpp(semua);
    final totalKeluar = jumlahkan(semua, false);
    final totalProfitBersih = (totalMasuk - totalHpp) - totalKeluar;

    return ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: hijau, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Profit bersih hari ini',
              style: TextStyle(color: Colors.white70)),
          Text(rupiah(profitBersihHari),
              style: const TextStyle(
                  color: kuning, fontSize: 36, fontWeight: FontWeight.w800)),
          const Divider(color: Colors.white24, height: 24),
          Row(children: [
            angka('Omzet hari ini', masukHari),
            angka('HPP hari ini', hppHari),
            angka('Beban hari ini', keluarHari),
          ]),
          const Divider(color: Colors.white24, height: 24),
          Row(children: [
            angka('Total omzet', totalMasuk),
            angka('Total profit bersih', totalProfitBersih),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: () {
              if (lapakAktif != null) {
                Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const LapakPage()));
              } else if (katalog.isEmpty) {
                setState(() => tab = 2);
              } else {
                showDialog(context: context, builder: (_) => FormJual(katalog));
              }
            },
            icon: const Icon(Icons.add_shopping_cart),
            label: const Text('Jual'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => showDialog(
                context: context, builder: (_) => const FormDua(produk: false)),
            icon: const Icon(Icons.money_off),
            label: const Text('Pengeluaran'),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      FilledButton.tonalIcon(
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const LapakPage())),
        icon: const Icon(Icons.storefront),
        label: Text(lapakAktif == null ? 'Buka lapak' : 'Lapak sedang buka'),
      ),
      const SizedBox(height: 16),
      if (hari.isEmpty)
        const Center(child: Text('Belum ada transaksi hari ini.')),
      for (final t in hari) Baris(t),
    ]);
  }

  Widget riwayat(List<Trx> semua) {
    final r = rentang;
    final data = _filterRentang(semua);
    final perHari = <String, List<Trx>>{};
    for (final t in data) {
      perHari.putIfAbsent(t.tanggal, () => []).add(t);
    }
    final hari = perHari.keys.toList()
      ..sort((x, y) => terbaru ? y.compareTo(x) : x.compareTo(y));

    final totalMasuk = jumlahkan(data, true);
    final totalHpp = jumlahkanHpp(data);
    final labaKotor = totalMasuk - totalHpp;
    final bebanOps = jumlahkan(data, false);
    final profitBersih = labaKotor - bebanOps;

    return ListView(padding: const EdgeInsets.all(16), children: [
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: true, label: Text('Terbaru')),
          ButtonSegment(value: false, label: Text('Terlama')),
        ],
        selected: {terbaru},
        onSelectionChanged: (s) => setState(() => terbaru = s.first),
      ),
      Row(children: [
        TextButton.icon(
          icon: const Icon(Icons.date_range),
          label: Text(r == null
              ? 'Pilih tanggal'
              : '${tampil(kunci(r.start))} – ${tampil(kunci(r.end))}'),
          onPressed: () async {
            final pilih = await showDateRangePicker(
                context: context,
                firstDate: DateTime(2024),
                lastDate: DateTime.now(),
                initialDateRange: r);
            if (pilih != null) setState(() => rentang = pilih);
          },
        ),
        if (r != null)
          IconButton(
              onPressed: () => setState(() => rentang = null),
              icon: const Icon(Icons.close)),
      ]),
      Card(
        color: hijau.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ringkasan Laba Rugi (${_labelPeriode()})',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('Penjualan Bersih: ${rupiah(totalMasuk)}'),
              Text('Total HPP (Modal Terjual): ${rupiah(totalHpp)}'),
              Text('Laba Kotor: ${rupiah(labaKotor)}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('Beban / Pengeluaran: ${rupiah(bebanOps)}'),
              const Divider(),
              Text('Profit Bersih: ${rupiah(profitBersih)}',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: profitBersih >= 0 ? hijau : merah)),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      if (hari.isEmpty) const Center(child: Text('Tidak ada transaksi.')),
      for (final h in hari)
        Card(
          child: ExpansionTile(
            key: PageStorageKey(h),
            title: Text(tampil(h)),
            subtitle: Text(
                'Masuk ${rupiah(jumlahkan(perHari[h]!, true))} • Profit bersih ${rupiah((jumlahkan(perHari[h]!, true) - jumlahkanHpp(perHari[h]!)) - jumlahkan(perHari[h]!, false))}'),
            children: [
              for (final t in terbaru ? perHari[h]! : perHari[h]!.reversed)
                Baris(t)
            ],
          ),
        ),
    ]);
  }

  Widget daftarProduk(
          List<QueryDocumentSnapshot<Map<String, dynamic>>> katalog) =>
      ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
        if (katalog.isEmpty)
          const Center(
              child: Text('Tambah produk dulu sebelum mencatat penjualan.')),
        for (final p in katalog)
          Builder(builder: (context) {
            final d = p.data();
            final harga = (d['harga'] as num).toInt();
            final hpp = (d['hpp'] as num?)?.toInt() ?? 0;
            final stok = (d['stok'] as num?)?.toInt() ?? 0;
            final margin = harga - hpp;
            return Card(
              child: ListTile(
                title: Row(
                  children: [
                    Expanded(
                        child: Text(d['nama_produk'],
                            style:
                                const TextStyle(fontWeight: FontWeight.w700))),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: stok <= 5
                            ? merah.withValues(alpha: 0.15)
                            : hijau.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text('Stok: $stok',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: stok <= 5 ? merah : hijau)),
                    ),
                  ],
                ),
                subtitle: Text(
                    'Jual: ${rupiah(harga)} • HPP: ${rupiah(hpp)} • Profit/pcs: ${rupiah(margin)}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Update Stok & HPP',
                      icon: const Icon(Icons.edit_note, color: hijau),
                      onPressed: () => showDialog(
                          context: context, builder: (_) => FormStokHpp(p)),
                    ),
                    IconButton(
                      tooltip: 'Hapus Produk',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        if (await yakin(context, d['nama_produk'])) {
                          p.reference.delete();
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          }),
      ]);
}

class FormJual extends StatefulWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> katalog;
  const FormJual(this.katalog, {super.key});
  @override
  State<FormJual> createState() => _FormJualState();
}

class _FormJualState extends State<FormJual> {
  QueryDocumentSnapshot<Map<String, dynamic>>? pilih;
  int jumlah = 1;

  @override
  Widget build(BuildContext context) {
    final data = pilih?.data();
    final harga = (data?['harga'] as num?)?.toInt() ?? 0;
    final hpp = (data?['hpp'] as num?)?.toInt() ?? 0;
    final stok = (data?['stok'] as num?)?.toInt() ?? 0;
    final stokCukup = pilih == null || stok >= jumlah;

    return AlertDialog(
      title: const Text('Catat penjualan'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<QueryDocumentSnapshot<Map<String, dynamic>>>(
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Produk'),
          items: [
            for (final p in widget.katalog)
              DropdownMenuItem(
                  value: p,
                  child: Text(
                      '${p['nama_produk']} (${rupiah((p['harga'] as num).toInt())} | Stok: ${(p.data()['stok'] as num?)?.toInt() ?? 0})'))
          ],
          onChanged: (p) => setState(() {
            pilih = p;
            jumlah = 1;
          }),
        ),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              onPressed: jumlah > 1 ? () => setState(() => jumlah--) : null,
              icon: const Icon(Icons.remove_circle_outline)),
          Text('$jumlah', style: const TextStyle(fontSize: 24)),
          IconButton(
              onPressed: (pilih == null || jumlah < stok)
                  ? () => setState(() => jumlah++)
                  : null,
              icon: const Icon(Icons.add_circle_outline)),
        ]),
        if (pilih != null && !stokCukup)
          const Text('Stok habis / tidak mencukupi!',
              style: TextStyle(color: merah, fontWeight: FontWeight.w600)),
        Text('Total ${rupiah(harga * jumlah)}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        if (pilih != null)
          Text('Estimasi profit: ${rupiah((harga - hpp) * jumlah)}',
              style: const TextStyle(color: hijau, fontSize: 13)),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal')),
        FilledButton(
          onPressed: (pilih == null || !stokCukup || stok <= 0)
              ? null
              : () {
                  simpanData('penjualan', {
                    'produk_id': pilih!.id,
                    'produk': pilih!['nama_produk'],
                    'harga': harga,
                    'hpp': hpp,
                    'jumlah': jumlah,
                    'total': harga * jumlah,
                    'profit': (harga - hpp) * jumlah,
                  });
                  pilih!.reference.update({
                    'stok': FieldValue.increment(-jumlah),
                  });
                  Navigator.pop(context);
                },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

class FormStokHpp extends StatefulWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> produkDoc;
  const FormStokHpp(this.produkDoc, {super.key});
  @override
  State<FormStokHpp> createState() => _FormStokHppState();
}

class _FormStokHppState extends State<FormStokHpp> {
  late final d = widget.produkDoc.data();
  late final hargaCtrl =
      TextEditingController(text: '${(d['harga'] as num).toInt()}');
  late final hppCtrl =
      TextEditingController(text: '${(d['hpp'] as num?)?.toInt() ?? 0}');
  final tambahStokCtrl = TextEditingController(text: '0');
  bool catatPengeluaran = false;

  void simpan() {
    final hargaBaru = int.tryParse(hargaCtrl.text) ?? 0;
    final hppBaru = int.tryParse(hppCtrl.text) ?? 0;
    final tambahStok = int.tryParse(tambahStokCtrl.text) ?? 0;
    if (hargaBaru <= 0) return;

    widget.produkDoc.reference.update({
      'harga': hargaBaru,
      'hpp': hppBaru,
      if (tambahStok != 0) 'stok': FieldValue.increment(tambahStok),
    });

    if (catatPengeluaran && tambahStok > 0 && hppBaru > 0) {
      simpanData('pengeluaran', {
        'nama_item': 'Restock ${d['nama_produk']} ($tambahStok pcs)',
        'nominal': tambahStok * hppBaru,
      });
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final stokSaatIni = (d['stok'] as num?)?.toInt() ?? 0;
    return AlertDialog(
      title: Text('Stok & HPP: ${d['nama_produk']}'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Stok saat ini: $stokSaatIni pcs',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          TextField(
            controller: tambahStokCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            decoration: const InputDecoration(
                labelText: 'Tambah stok masuk (pcs)', hintText: '0'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: hppCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(9),
            ],
            decoration: const InputDecoration(
                labelText: 'HPP / Modal per pcs', prefixText: 'Rp '),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: hargaCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(9),
            ],
            decoration: const InputDecoration(
                labelText: 'Harga jual per pcs', prefixText: 'Rp '),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: catatPengeluaran,
            onChanged: (v) => setState(() => catatPengeluaran = v ?? false),
            title: const Text('Catat restock ini ke Pengeluaran',
                style: TextStyle(fontSize: 13)),
          ),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal')),
        FilledButton(onPressed: simpan, child: const Text('Simpan')),
      ],
    );
  }
}

class FormDua extends StatefulWidget {
  final bool produk;
  const FormDua({super.key, required this.produk});
  @override
  State<FormDua> createState() => _FormDuaState();
}

class _FormDuaState extends State<FormDua> {
  final nama = TextEditingController();
  final nilai = TextEditingController();
  final hpp = TextEditingController();
  final stok = TextEditingController(text: '0');

  void simpan() {
    final n = nama.text.trim();
    final v = int.tryParse(nilai.text) ?? 0;
    if (n.isEmpty || v <= 0) return;
    if (widget.produk) {
      final h = int.tryParse(hpp.text) ?? 0;
      final s = int.tryParse(stok.text) ?? 0;
      fs.collection('produk').add({
        'nama_produk': n,
        'harga': v,
        'hpp': h,
        'stok': s,
      });
    } else {
      simpanData('pengeluaran', {'nama_item': n, 'nominal': v});
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.produk ? 'Tambah produk' : 'Catat pengeluaran'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: nama,
                decoration: InputDecoration(
                    labelText: widget.produk ? 'Nama produk' : 'Untuk apa')),
            const SizedBox(height: 12),
            TextField(
                controller: nilai,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(9),
                ],
                decoration: InputDecoration(
                    labelText: widget.produk ? 'Harga jual' : 'Nominal',
                    prefixText: 'Rp ')),
            if (widget.produk) ...[
              const SizedBox(height: 12),
              TextField(
                  controller: hpp,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(9),
                  ],
                  decoration: const InputDecoration(
                      labelText: 'HPP / Modal satuan', prefixText: 'Rp ')),
              const SizedBox(height: 12),
              TextField(
                  controller: stok,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: const InputDecoration(labelText: 'Stok awal')),
            ],
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal')),
          FilledButton(onPressed: simpan, child: const Text('Simpan')),
        ],
      );
}

class FormUbah extends StatefulWidget {
  final Trx t;
  const FormUbah(this.t, {super.key});
  @override
  State<FormUbah> createState() => _FormUbahState();
}

class _FormUbahState extends State<FormUbah> {
  late final nama = TextEditingController(
      text: widget.t.d[widget.t.masuk ? 'produk' : 'nama_item']);
  late final nilai = TextEditingController(
      text: '${widget.t.d[widget.t.masuk ? 'harga' : 'nominal']}');
  late final hppCtrl = TextEditingController(text: '${widget.t.hppSatuan}');
  late final jumlah =
      TextEditingController(text: '${widget.t.d['jumlah'] ?? 1}');
  late DateTime tgl = widget.t.waktu;

  void simpan() {
    final n = nama.text.trim();
    final v = int.tryParse(nilai.text) ?? 0;
    final h = int.tryParse(hppCtrl.text) ?? 0;
    final j = int.tryParse(jumlah.text) ?? 0;
    if (n.isEmpty || v <= 0 || (widget.t.masuk && j <= 0)) return;

    final produkId = widget.t.d['produk_id'] as String?;
    if (widget.t.masuk && produkId != null && produkId.isNotEmpty) {
      final selisihQty = widget.t.qty - j;
      if (selisihQty != 0) {
        fs.collection('produk').doc(produkId).update({
          'stok': FieldValue.increment(selisihQty),
        }).catchError((_) {});
      }
    }

    widget.t.ref.update({
      if (widget.t.masuk) ...{
        'produk': n,
        'harga': v,
        'hpp': h,
        'jumlah': j,
        'total': v * j,
        'profit': (v - h) * j,
      } else ...{
        'nama_item': n,
        'nominal': v,
      },
      'tanggal': kunci(tgl),
      'waktu': Timestamp.fromDate(tgl),
    });
    Navigator.pop(context);
  }

  Widget isian(TextEditingController c, String label, {bool angka = true}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          keyboardType: angka ? TextInputType.number : TextInputType.text,
          inputFormatters: angka
              ? [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(9),
                ]
              : null,
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Ubah transaksi'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 6),
            isian(nama, widget.t.masuk ? 'Produk' : 'Untuk apa', angka: false),
            isian(nilai, widget.t.masuk ? 'Harga satuan' : 'Nominal'),
            if (widget.t.masuk) ...[
              isian(hppCtrl, 'HPP satuan'),
              isian(jumlah, 'Jumlah'),
            ],
            TextButton.icon(
              icon: const Icon(Icons.calendar_today),
              label: Text(tampil(kunci(tgl))),
              onPressed: () async {
                final p = await showDatePicker(
                    context: context,
                    initialDate: tgl,
                    firstDate: DateTime(2024),
                    lastDate: DateTime.now());
                if (p != null) {
                  setState(() => tgl = DateTime(p.year, p.month, p.day,
                      tgl.hour, tgl.minute, tgl.second));
                }
              },
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal')),
          FilledButton(onPressed: simpan, child: const Text('Simpan')),
        ],
      );
}
