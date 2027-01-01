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

const gelapBg = Color(0xFF0A0F1A);
const gelapCard = Color(0xFF111927);
const gelapBorder = Color(0xFF1F2D42);

final fs = FirebaseFirestore.instance;
User get aku => FirebaseAuth.instance.currentUser!;

final temaMode = ValueNotifier<ThemeMode>(ThemeMode.light);

typedef ProdukDoc = QueryDocumentSnapshot;

Map<String, dynamic> produkData(QueryDocumentSnapshot doc) {
  final raw = doc.data();
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  return const <String, dynamic>{};
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(ValueListenableBuilder<ThemeMode>(
    valueListenable: temaMode,
    builder: (_, mode, __) => MaterialApp(
      title: 'Danus',
      debugShowCheckedModeBanner: false,
      themeMode: mode,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: hijau,
        inputDecorationTheme:
            const InputDecorationTheme(border: OutlineInputBorder()),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: hijau,
          brightness: Brightness.dark,
          surface: gelapCard,
        ),
        scaffoldBackgroundColor: gelapBg,
        cardTheme: CardThemeData(
          color: gelapCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: gelapBorder),
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: gelapBg,
          surfaceTintColor: Colors.transparent,
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: gelapCard,
          indicatorColor: Color(0xFF1D3557),
        ),
        dialogTheme: const DialogThemeData(
          backgroundColor: gelapCard,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Color(0xFF0D1422),
        ),
      ),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.userChanges(),
        builder: (_, s) => (s.data?.displayName ?? '').isEmpty
            ? const LoginPage()
            : const HomePage(),
      ),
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

  List get items {
    final raw = d['items'];
    if (raw is List) {
      return raw
          .where((e) => e is Map)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
    return const [];
  }

  String get judul {
    if (!masuk) return d['nama_item'];
    if (items.length > 1) {
      return items.map((e) => '${e['produk']} × ${e['jumlah']}').join(', ');
    }
    return '${d['produk']} × ${d['jumlah']}';
  }

  int get nilai => (d[masuk ? 'total' : 'nominal'] as num).toInt();
  int get qty => masuk ? ((d['jumlah'] as num?)?.toInt() ?? 1) : 1;
  int get hppSatuan => masuk ? ((d['hpp'] as num?)?.toInt() ?? 0) : 0;
  int get totalHpp {
    if (!masuk) return 0;
    final stored = d['total_hpp'];
    if (stored is num) return stored.toInt();
    return hppSatuan * qty;
  }

  bool get isRestock => !masuk && (d['is_restock'] == true);

  // PO & DP fields
  bool get isPo => masuk && (d['is_po'] == true);
  bool get isPaid => !isPo || (d['is_paid'] == true);
  int get dpAmount => isPo ? ((d['dp_amount'] as num?)?.toInt() ?? 0) : 0;
  String get buyerName => (d['buyer_name'] as String?) ?? '';
  String get buyerContact => (d['buyer_contact'] as String?) ?? '';
  String? get orderId => d['order_id'] as String?;

  // Cash/revenue recognized so far (avoids double-counting on settlement)
  int get nominalMasukDiakui {
    if (!masuk) return nilai;
    if (!isPo || isPaid) return nilai;
    return dpAmount.clamp(0, nilai);
  }

  int get sisaBayar =>
      (isPo && !isPaid) ? (nilai - dpAmount).clamp(0, nilai) : 0;
  int get profit =>
      masuk ? (nominalMasukDiakui - totalHpp) : (isRestock ? 0 : -nilai);
  String get tanggal => d['tanggal'];
  DateTime get waktu => (d['waktu'] as Timestamp).toDate();
  bool get jamServer => d['waktu_input'] != null;
  DateTime get waktuInput =>
      ((d['waktu_input'] ?? d['waktu']) as Timestamp).toDate();

  String get statusLabel {
    if (!isPo) return 'Lunas';
    if (isPaid) return 'PO Lunas';
    return dpAmount > 0 ? 'PO DP (${rupiah(dpAmount)})' : 'PO Belum DP';
  }
}

int jumlahkan(Iterable<Trx> list, bool masuk) => list
    .where((t) => t.masuk == masuk && (masuk || !t.isRestock))
    .fold(0, (a, t) => a + (masuk ? t.nominalMasukDiakui : t.nilai));

int jumlahkanRestock(Iterable<Trx> list) =>
    list.where((t) => t.isRestock).fold(0, (a, t) => a + t.nilai);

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

void _kumpulkanStokRestore(Trx t, Map<String, int> stokRestore) {
  if (!t.masuk || t.isPo) return;
  if (t.items.isNotEmpty) {
    for (final item in t.items) {
      final pid = item['produk_id'] as String?;
      final q = (item['jumlah'] as num?)?.toInt() ?? 0;
      if (pid != null && pid.isNotEmpty && q > 0) {
        stokRestore[pid] = (stokRestore[pid] ?? 0) + q;
      }
    }
  } else {
    final produkId = t.d['produk_id'] as String?;
    if (produkId != null && produkId.isNotEmpty) {
      stokRestore[produkId] = (stokRestore[produkId] ?? 0) + t.qty;
    }
  }
}

Future<void> _terapkanStokRestore(Map<String, int> stokRestore) async {
  for (final entry in stokRestore.entries) {
    await fs.collection('produk').doc(entry.key).update({
      'stok': FieldValue.increment(entry.value),
    }).catchError((_) {});
  }
}

Future<void> hapusTransaksiTunggal(Trx t) async {
  final stokRestore = <String, int>{};
  _kumpulkanStokRestore(t, stokRestore);
  await t.ref.delete();
  await _terapkanStokRestore(stokRestore);
}

class Baris extends StatelessWidget {
  final Trx t;
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onToggleSelect;
  final VoidCallback? onLongPress;

  const Baris(
    this.t, {
    super.key,
    this.selectionMode = false,
    this.selected = false,
    this.onToggleSelect,
    this.onLongPress,
  });

  Future<void> _tandaiLunas(BuildContext context) async {
    final konfirmasi = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Tandai PO Lunas?'),
            content: Text(
              '${t.judul}\nPembeli: ${t.buyerName.isEmpty ? '-' : t.buyerName}'
              '${t.buyerContact.isEmpty ? '' : ' (${t.buyerContact})'}\n'
              'Sisa pelunasan: ${rupiah(t.sisaBayar)}',
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Batal')),
              FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Lunas')),
            ],
          ),
        ) ??
        false;
    if (!konfirmasi) return;

    final now = DateTime.now();
    await t.ref.update({
      'is_paid': true,
      'paid_at': Timestamp.fromDate(now),
      'tanggal_pelunasan': kunci(now),
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PO ${t.judul} ditandai lunas.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final poBelumLunas = t.isPo && !t.isPaid;
    final subtitleParts = <String>[
      'Diinput ${t.d['nama']}',
      if (t.masuk) 'Profit ${rupiah(t.profit)}',
      if (t.isRestock) 'Catatan restock',
      if (t.isPo)
        'PO: ${t.buyerName.isEmpty ? '-' : t.buyerName}'
            '${t.buyerContact.isEmpty ? '' : ' • ${t.buyerContact}'}',
      if (poBelumLunas) 'Sisa: ${rupiah(t.sisaBayar)}',
    ];

    return Card(
      color: selected ? hijau.withValues(alpha: isDark ? 0.25 : 0.10) : null,
      child: ListTile(
        onTap: selectionMode ? onToggleSelect : null,
        onLongPress: onLongPress,
        leading: selectionMode
            ? Checkbox(
                value: selected,
                onChanged: (_) => onToggleSelect?.call(),
              )
            : Icon(
                t.masuk
                    ? (poBelumLunas ? Icons.hourglass_top : Icons.south_west)
                    : Icons.north_east,
                color: t.masuk ? (poBelumLunas ? kuning : hijau) : merah,
              ),
        title: Row(
          children: [
            Expanded(child: Text(t.judul)),
            if (t.isPo)
              Container(
                margin: const EdgeInsets.only(left: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: (t.isPaid ? hijau : kuning).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  t.statusLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: t.isPaid
                        ? (isDark ? const Color(0xFF6EE7B7) : hijau)
                        : (isDark ? kuning : const Color(0xFF8A6500)),
                  ),
                ),
              ),
          ],
        ),
        subtitle: Text(subtitleParts.join(' • ')),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${t.masuk ? '+' : '-'}${rupiah(t.nilai)}',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: t.masuk
                        ? (isDark ? const Color(0xFF6EE7B7) : hijau)
                        : merah),
              ),
              if (poBelumLunas && !selectionMode)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => _tandaiLunas(context),
                  child: const Text('Tandai Lunas',
                      style: TextStyle(fontSize: 11)),
                ),
            ],
          ),
          // Transaksi lapak yang sudah ditutup hanya lewat Koreksi hitungan.
          if (!selectionMode &&
              (t.d['lapak_id'] == null ||
                  (t.masuk && t.d['lapak_id'] == lapakAktif)))
            PopupMenuButton<String>(
              onSelected: (aksi) async {
                if (aksi == 'lunas') {
                  await _tandaiLunas(context);
                } else if (aksi == 'ubah') {
                  showDialog(context: context, builder: (_) => FormUbah(t));
                } else if (await yakin(context, t.judul)) {
                  try {
                    await hapusTransaksiTunggal(t);
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Gagal menghapus: $e')),
                      );
                    }
                  }
                }
              },
              itemBuilder: (_) => [
                if (poBelumLunas)
                  const PopupMenuItem(
                      value: 'lunas', child: Text('Tandai Lunas')),
                const PopupMenuItem(value: 'ubah', child: Text('Ubah')),
                const PopupMenuItem(value: 'hapus', child: Text('Hapus')),
              ],
            ),
        ]),
      ),
    );
  }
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
  bool hanyaPoBelumLunas = false;
  DateTimeRange? rentang;

  bool selectionMode = false;
  final Set<String> selectedPaths = {};

  final jual = fs.collection('penjualan').snapshots();
  final keluar = fs.collection('pengeluaran').snapshots();
  final produk = fs.collection('produk').orderBy('nama_produk').snapshots();

  List<Trx> _filterRentang(List<Trx> semua) {
    final r = rentang;
    return semua.where((t) {
      final cocokTanggal = r == null ||
          (t.tanggal.compareTo(kunci(r.start)) >= 0 &&
              t.tanggal.compareTo(kunci(r.end)) <= 0);
      final cocokPo = !hanyaPoBelumLunas || (t.isPo && !t.isPaid);
      return cocokTanggal && cocokPo;
    }).toList();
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

  void _toggleTema() {
    temaMode.value =
        temaMode.value == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
  }

  void _toggleSelectionMode({Trx? initial}) {
    setState(() {
      if (selectionMode && initial == null) {
        selectionMode = false;
        selectedPaths.clear();
      } else {
        selectionMode = true;
        if (initial != null) {
          selectedPaths.add(initial.ref.path);
        }
      }
    });
  }

  void _toggleSelectItem(Trx t) {
    setState(() {
      final path = t.ref.path;
      if (selectedPaths.contains(path)) {
        selectedPaths.remove(path);
      } else {
        selectedPaths.add(path);
      }
    });
  }

  void _selectAllVisible(List<Trx> visible) {
    setState(() {
      final allPaths = visible.map((t) => t.ref.path).toSet();
      if (selectedPaths.length == allPaths.length && allPaths.isNotEmpty) {
        selectedPaths.clear();
      } else {
        selectedPaths
          ..clear()
          ..addAll(allPaths);
      }
    });
  }

  Future<void> _hapusTerpilih(List<Trx> semua) async {
    final dipilih =
        semua.where((t) => selectedPaths.contains(t.ref.path)).toList();
    // Transaksi lapak yang sudah ditutup tidak boleh ikut terhapus.
    final target = dipilih
        .where((t) =>
            t.d['lapak_id'] == null ||
            (t.masuk && t.d['lapak_id'] == lapakAktif))
        .toList();
    if (target.isEmpty) {
      if (dipilih.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Transaksi lapak yang sudah ditutup tidak bisa dihapus.')));
      }
      return;
    }

    final konfirmasi = await yakin(context, '${target.length} transaksi');
    if (!konfirmasi) return;

    final stokRestore = <String, int>{};
    var dihapus = 0;

    for (final t in target) {
      _kumpulkanStokRestore(t, stokRestore);
      try {
        await t.ref.delete();
        dihapus++;
      } catch (_) {}
    }

    await _terapkanStokRestore(stokRestore);

    if (mounted) {
      setState(() {
        selectionMode = false;
        selectedPaths.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(dipilih.length == target.length
                ? '$dihapus transaksi dihapus.'
                : '$dihapus dihapus, ${dipilih.length - target.length} transaksi lapak dilewati.')),
      );
    }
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
              'tipe': t.masuk
                  ? 'Pemasukan'
                  : (t.isRestock ? 'Restock' : 'Pengeluaran'),
              'judul': [
                t.isPo
                    ? '${t.judul} [${t.statusLabel} - ${t.buyerName}]'
                    : t.judul,
                if (t.d['metode'] != null) '(${t.d['metode']})',
              ].join(' '),
              'qty': t.qty,
              'nominal': t.nominalMasukDiakui,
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
              final isDark = Theme.of(context).brightness == Brightness.dark;
              final hariIni = semua
                  .where((t) => t.tanggal == kunci(DateTime.now()))
                  .toList();
              final visibleTrx =
                  tab == 0 ? hariIni : (tab == 1 ? _filterRentang(semua) : []);

              return Scaffold(
                appBar: AppBar(
                  leading: selectionMode && tab != 2
                      ? IconButton(
                          tooltip: 'Batal pilih',
                          icon: const Icon(Icons.close),
                          onPressed: () => _toggleSelectionMode(),
                        )
                      : null,
                  title: Text(selectionMode && tab != 2
                      ? '${selectedPaths.length} dipilih'
                      : [
                          'Halo, ${aku.displayName}',
                          'Riwayat & Laporan',
                          'Produk & Stok'
                        ][tab]),
                  actions: selectionMode && tab != 2
                      ? [
                          IconButton(
                            tooltip: 'Pilih semua',
                            icon: const Icon(Icons.select_all),
                            onPressed: () =>
                                _selectAllVisible(visibleTrx.cast<Trx>()),
                          ),
                          IconButton(
                            tooltip: 'Hapus terpilih',
                            icon: const Icon(Icons.delete, color: merah),
                            onPressed: selectedPaths.isEmpty
                                ? null
                                : () => _hapusTerpilih(semua),
                          ),
                        ]
                      : [
                          if (tab != 2)
                            IconButton(
                              tooltip: 'Pilih transaksi',
                              icon: const Icon(Icons.checklist),
                              onPressed: () => _toggleSelectionMode(),
                            ),
                          IconButton(
                            tooltip: isDark ? 'Tema Terang' : 'Tema Gelap',
                            icon: Icon(
                                isDark ? Icons.light_mode : Icons.dark_mode),
                            onPressed: _toggleTema,
                          ),
                          if (tab == 1) ...[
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
                          ],
                        ],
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
                  onDestinationSelected: (i) => setState(() {
                    tab = i;
                    selectionMode = false;
                    selectedPaths.clear();
                  }),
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

  Widget beranda(List<Trx> semua, List<ProdukDoc> katalog) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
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

    final poAktif = semua.where((t) => t.isPo && !t.isPaid).toList();
    final totalSisaPo = poAktif.fold(0, (a, t) => a + t.sisaBayar);

    return ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isDark ? gelapCard : hijau,
          borderRadius: BorderRadius.circular(20),
          border: isDark ? Border.all(color: gelapBorder) : null,
        ),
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
      if (poAktif.isNotEmpty) ...[
        const SizedBox(height: 10),
        Card(
          color: kuning.withValues(alpha: 0.14),
          child: ListTile(
            leading:
                const Icon(Icons.pending_actions, color: Color(0xFF8A6500)),
            title: Text(
              '${poAktif.length} item PO belum lunas (Sisa: ${rupiah(totalSisaPo)})',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            trailing: TextButton(
              onPressed: () => setState(() {
                hanyaPoBelumLunas = true;
                tab = 1;
              }),
              child: const Text('Lihat'),
            ),
          ),
        ),
      ],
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
      for (final t in hari)
        Baris(
          t,
          selectionMode: selectionMode,
          selected: selectedPaths.contains(t.ref.path),
          onToggleSelect: () => _toggleSelectItem(t),
          onLongPress: () => _toggleSelectionMode(initial: t),
        ),
    ]);
  }

  Widget riwayat(List<Trx> semua) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
    final totalRestock = jumlahkanRestock(data);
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
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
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
          FilterChip(
            label: const Text('PO Belum Lunas'),
            selected: hanyaPoBelumLunas,
            onSelected: (v) => setState(() => hanyaPoBelumLunas = v),
          ),
        ],
      ),
      Card(
        color: isDark ? gelapCard : hijau.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ringkasan Laba Rugi (${_labelPeriode()})',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('Penjualan Bersih (Diakui): ${rupiah(totalMasuk)}'),
              Text('Total HPP (Modal Terjual): ${rupiah(totalHpp)}'),
              Text('Laba Kotor: ${rupiah(labaKotor)}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('Beban / Pengeluaran: ${rupiah(bebanOps)}'),
              if (totalRestock != 0)
                Text('Catatan Restock: ${rupiah(totalRestock)}',
                    style: const TextStyle(fontSize: 12)),
              const Divider(),
              Text('Profit Bersih: ${rupiah(profitBersih)}',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: profitBersih >= 0
                          ? (isDark ? const Color(0xFF6EE7B7) : hijau)
                          : merah)),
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
                Baris(
                  t,
                  selectionMode: selectionMode,
                  selected: selectedPaths.contains(t.ref.path),
                  onToggleSelect: () => _toggleSelectItem(t),
                  onLongPress: () => _toggleSelectionMode(initial: t),
                )
            ],
          ),
        ),
    ]);
  }

  Widget daftarProduk(List<ProdukDoc> katalog) =>
      ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
        if (katalog.isEmpty)
          const Center(
              child: Text('Tambah produk dulu sebelum mencatat penjualan.')),
        for (final p in katalog)
          Builder(builder: (context) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final d = produkData(p);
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
                              color: stok <= 5
                                  ? merah
                                  : (isDark
                                      ? const Color(0xFF6EE7B7)
                                      : hijau))),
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
                      icon: Icon(Icons.edit_note,
                          color: isDark ? const Color(0xFF6EE7B7) : hijau),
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

class _ItemKeranjang {
  final ProdukDoc doc;
  int qty;
  final TextEditingController qtyCtrl;

  _ItemKeranjang(this.doc, {this.qty = 1})
      : qtyCtrl = TextEditingController(text: '$qty');

  Map<String, dynamic> get _d => produkData(doc);
  int get harga => (_d['harga'] as num).toInt();
  int get hpp => (_d['hpp'] as num?)?.toInt() ?? 0;
  int get stok => (_d['stok'] as num?)?.toInt() ?? 0;
  int get subtotal => harga * qty;
  int get totalHpp => hpp * qty;
  int get profit => (harga - hpp) * qty;

  void setQty(int next) {
    qty = next;
    final text = '$next';
    if (qtyCtrl.text != text) {
      qtyCtrl.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  void dispose() => qtyCtrl.dispose();
}

class FormJual extends StatefulWidget {
  final List<ProdukDoc> katalog;
  const FormJual(this.katalog, {super.key});
  @override
  State<FormJual> createState() => _FormJualState();
}

class _FormJualState extends State<FormJual> {
  final List<_ItemKeranjang> cart = [];

  bool isPo = false;
  final buyerNameCtrl = TextEditingController();
  final buyerContactCtrl = TextEditingController();
  final dpCtrl = TextEditingController(text: '0');

  @override
  void dispose() {
    for (final c in cart) {
      c.dispose();
    }
    buyerNameCtrl.dispose();
    buyerContactCtrl.dispose();
    dpCtrl.dispose();
    super.dispose();
  }

  void _tambahProdukLangsung(ProdukDoc? p) {
    if (p == null) return;
    final d = produkData(p);
    final stok = (d['stok'] as num?)?.toInt() ?? 0;

    if (!isPo && stok <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Stok ${d['nama_produk']} habis. Aktifkan Pre-Order (PO) jika tetap ingin mencatat.'),
        ),
      );
      return;
    }

    final idx = cart.indexWhere((c) => c.doc.id == p.id);
    setState(() {
      if (idx >= 0) {
        if (isPo || cart[idx].qty < stok) {
          cart[idx].setQty(cart[idx].qty + 1);
        }
      } else {
        cart.add(_ItemKeranjang(p, qty: 1));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final total = cart.fold(0, (a, c) => a + c.subtotal);
    final totalQty = cart.fold(0, (a, c) => a + c.qty);
    final totalHpp = cart.fold(0, (a, c) => a + c.totalHpp);
    final totalProfit = cart.fold(0, (a, c) => a + c.profit);
    final stokValid = cart.isNotEmpty &&
        cart.every(
            (c) => c.qty > 0 && (isPo || (c.qty <= c.stok && c.stok > 0)));

    final rawDp = int.tryParse(dpCtrl.text) ?? 0;
    final dpAmount = isPo ? rawDp.clamp(0, total) : 0;
    final sisaBayar = isPo ? (total - dpAmount) : 0;

    final buyerValid = !isPo ||
        (buyerNameCtrl.text.trim().isNotEmpty &&
            buyerContactCtrl.text.trim().isNotEmpty);

    final canSave = stokValid && total > 0 && buyerValid;

    return AlertDialog(
      title: const Text('Catat penjualan'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<ProdukDoc>(
                isExpanded: true,
                // Always stays null after picking so you can immediately tap another item
                value: null,
                decoration: const InputDecoration(
                  labelText: 'Klik produk untuk menambah ke pesanan',
                ),
                items: [
                  for (final p in widget.katalog)
                    DropdownMenuItem(
                      value: p,
                      child: Text(
                        '${produkData(p)['nama_produk']} (${rupiah((produkData(p)['harga'] as num).toInt())} | Stok: ${(produkData(p)['stok'] as num?)?.toInt() ?? 0})',
                      ),
                    ),
                ],
                onChanged: _tambahProdukLangsung,
              ),
              const SizedBox(height: 12),
              if (cart.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Belum ada produk dipilih. Klik produk di dropdown untuk menambahkan ke daftar pesanan.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              for (var i = 0; i < cart.length; i++)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                            child: Text(
                              produkData(cart[i].doc)['nama_produk'],
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Hapus dari daftar',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              final removed = cart.removeAt(i);
                              removed.dispose();
                              setState(() {});
                            },
                          ),
                        ]),
                        const SizedBox(height: 6),
                        Row(children: [
                          Expanded(
                            child:
                                Text('Subtotal: ${rupiah(cart[i].subtotal)}'),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: cart[i].qty > 1
                                ? () => setState(
                                    () => cart[i].setQty(cart[i].qty - 1))
                                : null,
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          SizedBox(
                            width: 74,
                            child: TextField(
                              controller: cart[i].qtyCtrl,
                              textAlign: TextAlign.center,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(5),
                              ],
                              decoration: const InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 8),
                                labelText: 'Qty',
                              ),
                              onChanged: (v) {
                                final parsed = int.tryParse(v) ?? 0;
                                setState(() => cart[i].qty = parsed);
                              },
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: (isPo || cart[i].qty < cart[i].stok)
                                ? () => setState(
                                    () => cart[i].setQty(cart[i].qty + 1))
                                : null,
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ]),
                        if (cart[i].qty <= 0)
                          const Text('Jumlah minimal 1.',
                              style: TextStyle(color: merah, fontSize: 12))
                        else if (!isPo &&
                            (cart[i].qty > cart[i].stok || cart[i].stok <= 0))
                          Text('Stok tidak mencukupi (maks ${cart[i].stok}).',
                              style:
                                  const TextStyle(color: merah, fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pre-Order (PO)',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text(
                    'Tidak perlu stok & wajib isi nama/kontak pembeli'),
                value: isPo,
                onChanged: (v) => setState(() => isPo = v),
              ),
              if (isPo) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: buyerNameCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration:
                      const InputDecoration(labelText: 'Nama pembeli *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: buyerContactCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                      labelText: 'Kontak pembeli (WA/HP) *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: dpCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(9),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'DP / Uang muka (opsional)',
                    prefixText: 'Rp ',
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  dpAmount >= total && total > 0
                      ? 'Status: PO Lunas (DP penuh)'
                      : 'DP: ${rupiah(dpAmount)} • Sisa: ${rupiah(sisaBayar)}',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
              const Divider(height: 20),
              Text('Total ${rupiah(total)}',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              Text('Estimasi profit: ${rupiah(totalProfit)}',
                  style: TextStyle(
                      color: isDark ? const Color(0xFF6EE7B7) : hijau,
                      fontSize: 13)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal')),
        FilledButton(
          onPressed: !canSave
              ? null
              : () {
                  final orderId = fs.collection('penjualan').doc().id;
                  final buyerName = buyerNameCtrl.text.trim();
                  final buyerContact = buyerContactCtrl.text.trim();
                  final lunas = !isPo || dpAmount >= total;

                  final itemsPayload = [
                    for (final item in cart)
                      {
                        'produk_id': item.doc.id,
                        'produk': produkData(item.doc)['nama_produk'],
                        'harga': item.harga,
                        'hpp': item.hpp,
                        'jumlah': item.qty,
                        'total': item.subtotal,
                        'total_hpp': item.totalHpp,
                        'profit': item.profit,
                      }
                  ];

                  final labelProduk = cart.length == 1
                      ? produkData(cart.first.doc)['nama_produk']
                      : cart
                          .map((c) =>
                              '${produkData(c.doc)['nama_produk']} × ${c.qty}')
                          .join(', ');

                  final rataHarga =
                      totalQty > 0 ? (total / totalQty).round() : 0;
                  final rataHpp =
                      totalQty > 0 ? (totalHpp / totalQty).round() : 0;

                  simpanData('penjualan', {
                    'order_id': orderId,
                    'produk_id': cart.length == 1 ? cart.first.doc.id : null,
                    'produk': labelProduk,
                    'items': itemsPayload,
                    'harga': rataHarga,
                    'hpp': rataHpp,
                    'jumlah': totalQty,
                    'total': total,
                    'total_hpp': totalHpp,
                    'profit': totalProfit,
                    'is_po': isPo,
                    'is_paid': lunas,
                    'dp_amount': dpAmount,
                    'order_total': total,
                    'buyer_name': isPo ? buyerName : null,
                    'buyer_contact': isPo ? buyerContact : null,
                    if (lunas && isPo)
                      'paid_at': Timestamp.fromDate(DateTime.now()),
                  });

                  if (!isPo) {
                    for (final item in cart) {
                      item.doc.reference.update({
                        'stok': FieldValue.increment(-item.qty),
                      }).catchError((_) {});
                    }
                  }
                  Navigator.pop(context);
                },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

class FormStokHpp extends StatefulWidget {
  final ProdukDoc produkDoc;
  const FormStokHpp(this.produkDoc, {super.key});
  @override
  State<FormStokHpp> createState() => _FormStokHppState();
}

class _FormStokHppState extends State<FormStokHpp> {
  late final d = produkData(widget.produkDoc);
  late final hargaCtrl =
      TextEditingController(text: '${(d['harga'] as num).toInt()}');
  late final hppCtrl =
      TextEditingController(text: '${(d['hpp'] as num?)?.toInt() ?? 0}');
  final selisihStokCtrl = TextEditingController(text: '0');
  bool catatPengeluaran = false;

  void simpan() {
    final hargaBaru = int.tryParse(hargaCtrl.text) ?? 0;
    final hppBaru = int.tryParse(hppCtrl.text) ?? 0;
    final selisihStok = int.tryParse(selisihStokCtrl.text) ?? 0;
    if (hargaBaru <= 0) return;

    final stokSaatIni = (d['stok'] as num?)?.toInt() ?? 0;
    final stokBaru = (stokSaatIni + selisihStok).clamp(0, 999999999);
    final deltaAktual = stokBaru - stokSaatIni;

    widget.produkDoc.reference.update({
      'harga': hargaBaru,
      'hpp': hppBaru,
      if (deltaAktual != 0) 'stok': stokBaru,
    });

    if (catatPengeluaran && deltaAktual != 0 && hppBaru > 0) {
      final isPengurangan = deltaAktual < 0;
      final absQty = deltaAktual.abs();
      simpanData('pengeluaran', {
        'nama_item': isPengurangan
            ? 'Koreksi stok ${d['nama_produk']} (-$absQty pcs)'
            : 'Restock ${d['nama_produk']} ($absQty pcs)',
        'nominal': deltaAktual * hppBaru,
        'is_restock': true,
        'restock_produk_id': widget.produkDoc.id,
        'restock_qty': deltaAktual,
      });
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final stokSaatIni = (d['stok'] as num?)?.toInt() ?? 0;
    final parsedDelta = int.tryParse(selisihStokCtrl.text) ?? 0;
    final previewStok = (stokSaatIni + parsedDelta).clamp(0, 999999999);
    final deltaAktual = previewStok - stokSaatIni;
    final hppPreview = int.tryParse(hppCtrl.text) ?? 0;

    return AlertDialog(
      title: Text('Stok & HPP: ${d['nama_produk']}'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Stok saat ini: $stokSaatIni pcs → Baru: $previewStok pcs',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          TextField(
            controller: selisihStokCtrl,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^-?\d*')),
              LengthLimitingTextInputFormatter(7),
            ],
            decoration: const InputDecoration(
              labelText: 'Penyesuaian stok (bisa minus, cth: -2)',
              hintText: '0',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: hppCtrl,
            onChanged: (_) => setState(() {}),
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
            title: const Text('Catat penyesuaian stok ini ke Pengeluaran',
                style: TextStyle(fontSize: 13)),
            subtitle: deltaAktual != 0 && hppPreview > 0
                ? Text(
                    'Nilai koreksi restock: ${rupiah(deltaAktual * hppPreview)}',
                    style: const TextStyle(fontSize: 11),
                  )
                : null,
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

class _DraftProduk {
  final String nama;
  final int harga;
  final int hpp;
  final int stok;
  const _DraftProduk({
    required this.nama,
    required this.harga,
    required this.hpp,
    required this.stok,
  });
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
  final List<_DraftProduk> antreanProduk = [];
  bool catatPengeluaran = false;

  _DraftProduk? _bacaDraft() {
    final n = nama.text.trim();
    final v = int.tryParse(nilai.text) ?? 0;
    if (n.isEmpty || v <= 0) return null;
    final h = int.tryParse(hpp.text) ?? 0;
    final s = int.tryParse(stok.text) ?? 0;
    return _DraftProduk(nama: n, harga: v, hpp: h, stok: s);
  }

  void _tambahKeAntrean() {
    final draft = _bacaDraft();
    if (draft == null) return;
    setState(() {
      antreanProduk.add(draft);
      nama.clear();
      nilai.clear();
      hpp.clear();
      stok.text = '0';
    });
  }

  void simpan() {
    if (!widget.produk) {
      final n = nama.text.trim();
      final v = int.tryParse(nilai.text) ?? 0;
      if (n.isEmpty || v <= 0) return;
      simpanData('pengeluaran', {'nama_item': n, 'nominal': v});
      Navigator.pop(context);
      return;
    }

    final semuaProduk = List<_DraftProduk>.from(antreanProduk);
    final draftAktif = _bacaDraft();
    if (draftAktif != null) {
      semuaProduk.add(draftAktif);
    }
    if (semuaProduk.isEmpty) return;

    final batch = fs.batch();
    for (final item in semuaProduk) {
      final docRef = fs.collection('produk').doc();
      batch.set(docRef, {
        'nama_produk': item.nama,
        'harga': item.harga,
        'hpp': item.hpp,
        'stok': item.stok,
      });
      if (catatPengeluaran && item.stok > 0 && item.hpp > 0) {
        simpanData('pengeluaran', {
          'nama_item': 'Restock ${item.nama} (${item.stok} pcs)',
          'nominal': item.stok * item.hpp,
          'is_restock': true,
          'restock_produk_id': docRef.id,
          'restock_qty': item.stok,
        });
      }
    }
    batch.commit();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.produk ? 'Tambah produk' : 'Catat pengeluaran'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: nama,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                      labelText: widget.produk ? 'Nama produk' : 'Untuk apa')),
              const SizedBox(height: 12),
              TextField(
                  controller: nilai,
                  onChanged: (_) => setState(() {}),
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
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: catatPengeluaran,
                  onChanged: (v) =>
                      setState(() => catatPengeluaran = v ?? false),
                  title: const Text('Catat modal stok awal ini ke Pengeluaran',
                      style: TextStyle(fontSize: 13)),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _tambahKeAntrean,
                    icon: const Icon(Icons.playlist_add),
                    label: const Text('Tambah ke daftar produk'),
                  ),
                ),
                if (antreanProduk.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  for (var i = 0; i < antreanProduk.length; i++)
                    Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        dense: true,
                        title: Text(antreanProduk[i].nama,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                            'Jual ${rupiah(antreanProduk[i].harga)} • HPP ${rupiah(antreanProduk[i].hpp)} • Stok ${antreanProduk[i].stok}'),
                        trailing: IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () =>
                              setState(() => antreanProduk.removeAt(i)),
                        ),
                      ),
                    ),
                ],
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal')),
          FilledButton(
            onPressed: simpan,
            child: Text(widget.produk && antreanProduk.isNotEmpty
                ? 'Simpan (${antreanProduk.length + (_bacaDraft() != null ? 1 : 0)})'
                : 'Simpan'),
          ),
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
  late final buyerNameCtrl = TextEditingController(text: widget.t.buyerName);
  late final buyerContactCtrl =
      TextEditingController(text: widget.t.buyerContact);
  late bool isPo = widget.t.isPo;
  late bool isPaid = widget.t.isPaid;
  late DateTime tgl = widget.t.waktu;

  void simpan() {
    final n = nama.text.trim();
    final v = int.tryParse(nilai.text) ?? 0;
    final h = int.tryParse(hppCtrl.text) ?? 0;
    final j = int.tryParse(jumlah.text) ?? 0;
    if (n.isEmpty || v <= 0 || (widget.t.masuk && j <= 0)) return;

    final produkId = widget.t.d['produk_id'] as String?;
    if (widget.t.masuk && produkId != null && produkId.isNotEmpty) {
      if (widget.t.isPo && !isPo) {
        fs.collection('produk').doc(produkId).update({
          'stok': FieldValue.increment(-j),
        }).catchError((_) {});
      } else if (!widget.t.isPo && isPo) {
        fs.collection('produk').doc(produkId).update({
          'stok': FieldValue.increment(widget.t.qty),
        }).catchError((_) {});
      } else if (!widget.t.isPo && !isPo) {
        final selisihQty = widget.t.qty - j;
        if (selisihQty != 0) {
          fs.collection('produk').doc(produkId).update({
            'stok': FieldValue.increment(selisihQty),
          }).catchError((_) {});
        }
      }
    }

    final isMultiItem = widget.t.items.length > 1;
    widget.t.ref.update({
      if (widget.t.masuk) ...{
        'produk': n,
        if (!isMultiItem) ...{
          'harga': v,
          'hpp': h,
          'jumlah': j,
          'total': v * j,
          'total_hpp': h * j,
          'profit': (v - h) * j,
        },
        'is_po': isPo,
        'is_paid': !isPo || isPaid,
        'buyer_name': isPo ? buyerNameCtrl.text.trim() : null,
        'buyer_contact': isPo ? buyerContactCtrl.text.trim() : null,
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
            if (!(widget.t.masuk && widget.t.items.length > 1)) ...[
              isian(nilai, widget.t.masuk ? 'Harga satuan' : 'Nominal'),
              if (widget.t.masuk) ...[
                isian(hppCtrl, 'HPP satuan'),
                isian(jumlah, 'Jumlah'),
              ],
            ],
            if (widget.t.masuk) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pre-Order (PO)'),
                value: isPo,
                onChanged: (v) => setState(() => isPo = v),
              ),
              if (isPo) ...[
                isian(buyerNameCtrl, 'Nama pembeli', angka: false),
                isian(buyerContactCtrl, 'Kontak pembeli', angka: false),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sudah Lunas'),
                  value: isPaid,
                  onChanged: (v) => setState(() => isPaid = v ?? false),
                ),
              ],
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
