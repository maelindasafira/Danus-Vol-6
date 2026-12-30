import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'firebase_options.dart';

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

/// Satu baris transaksi: penjualan (masuk) atau pengeluaran.
class Trx {
  final bool masuk;
  final Map<String, dynamic> d;
  final DocumentReference ref;
  Trx(this.masuk, this.d, this.ref);

  String get judul =>
      masuk ? '${d['produk']} × ${d['jumlah']}' : d['nama_item'];
  int get nilai => (d[masuk ? 'total' : 'nominal'] as num).toInt();
  String get tanggal => d['tanggal'];
  DateTime get waktu => (d['waktu'] as Timestamp).toDate();
}

int jumlahkan(Iterable<Trx> list, bool masuk) =>
    list.where((t) => t.masuk == masuk).fold(0, (a, t) => a + t.nilai);

void simpanData(String koleksi, Map<String, dynamic> isi) {
  final now = DateTime.now();
  // Tidak di-await agar tetap jalan saat offline.
  fs.collection(koleksi).add({
    ...isi,
    'nama': aku.displayName,
    'uid': aku.uid,
    'tanggal': kunci(now),
    'waktu': Timestamp.fromDate(now),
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
          subtitle: Text('Diinput ${t.d['nama']}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('${t.masuk ? '+' : '-'}${rupiah(t.nilai)}',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: t.masuk ? hijau : merah)),
            PopupMenuButton<String>(
              onSelected: (aksi) async {
                if (aksi == 'ubah') {
                  showDialog(context: context, builder: (_) => FormUbah(t));
                } else if (await yakin(context, t.judul)) {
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
                  'Riwayat',
                  'Produk'
                ][tab])),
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
          Text(label, style: const TextStyle(color: Colors.white70)),
          Text(rupiah(n),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700)),
        ]),
      );

  Widget beranda(List<Trx> semua,
      List<QueryDocumentSnapshot<Map<String, dynamic>>> katalog) {
    final hari =
        semua.where((t) => t.tanggal == kunci(DateTime.now())).toList();
    final masuk = jumlahkan(hari, true), keluarHari = jumlahkan(hari, false);

    return ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: hijau, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Sisa hari ini', style: TextStyle(color: Colors.white70)),
          Text(rupiah(masuk - keluarHari),
              style: const TextStyle(
                  color: kuning, fontSize: 38, fontWeight: FontWeight.w800)),
          const Divider(color: Colors.white24, height: 28),
          Row(children: [
            angka('Pemasukan', masuk),
            angka('Pengeluaran', keluarHari)
          ]),
          const Divider(color: Colors.white24, height: 28),
          Row(children: [
            angka('Total semua pemasukan', jumlahkan(semua, true)),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: () {
              if (katalog.isEmpty) {
                setState(() => tab = 2); // belum ada produk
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
      const SizedBox(height: 16),
      if (hari.isEmpty)
        const Center(child: Text('Belum ada transaksi hari ini.')),
      for (final t in hari) Baris(t),
    ]);
  }

  Widget riwayat(List<Trx> semua) {
    final r = rentang;
    final data = semua.where((t) =>
        r == null ||
        (t.tanggal.compareTo(kunci(r.start)) >= 0 &&
            t.tanggal.compareTo(kunci(r.end)) <= 0));
    final perHari = <String, List<Trx>>{};
    for (final t in data) {
      perHari.putIfAbsent(t.tanggal, () => []).add(t);
    }
    final hari = perHari.keys.toList()
      ..sort((x, y) => terbaru ? y.compareTo(x) : x.compareTo(y));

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
      Text(
          'Masuk ${rupiah(jumlahkan(data, true))}, keluar ${rupiah(jumlahkan(data, false))}',
          style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      if (hari.isEmpty) const Center(child: Text('Tidak ada transaksi.')),
      for (final h in hari)
        Card(
          child: ExpansionTile(
            key: PageStorageKey(h),
            title: Text(tampil(h)),
            subtitle: Text(
                'Sisa ${rupiah(jumlahkan(perHari[h]!, true) - jumlahkan(perHari[h]!, false))}'),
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
          Card(
            child: ListTile(
              title: Text(p['nama_produk']),
              subtitle: Text(rupiah((p['harga'] as num).toInt())),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  if (await yakin(context, p['nama_produk']))
                    p.reference.delete();
                },
              ),
            ),
          ),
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
    final harga = (pilih?['harga'] as num?)?.toInt() ?? 0;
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
                      '${p['nama_produk']} (${rupiah((p['harga'] as num).toInt())})'))
          ],
          onChanged: (p) => setState(() => pilih = p),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              onPressed: jumlah > 1 ? () => setState(() => jumlah--) : null,
              icon: const Icon(Icons.remove_circle_outline)),
          Text('$jumlah', style: const TextStyle(fontSize: 24)),
          IconButton(
              onPressed: () => setState(() => jumlah++),
              icon: const Icon(Icons.add_circle_outline)),
        ]),
        Text('Total ${rupiah(harga * jumlah)}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal')),
        FilledButton(
          onPressed: pilih == null
              ? null
              : () {
                  simpanData('penjualan', {
                    'produk': pilih!['nama_produk'],
                    'harga': harga,
                    'jumlah': jumlah,
                    'total': harga * jumlah,
                  });
                  Navigator.pop(context);
                },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

/// Form nama + angka, untuk produk baru dan pengeluaran.
class FormDua extends StatefulWidget {
  final bool produk;
  const FormDua({super.key, required this.produk});
  @override
  State<FormDua> createState() => _FormDuaState();
}

class _FormDuaState extends State<FormDua> {
  final nama = TextEditingController();
  final nilai = TextEditingController();

  void simpan() {
    final n = nama.text.trim();
    final v = int.tryParse(nilai.text) ?? 0;
    if (n.isEmpty || v <= 0) return;
    if (widget.produk) {
      fs.collection('produk').add({'nama_produk': n, 'harga': v});
    } else {
      simpanData('pengeluaran', {'nama_item': n, 'nominal': v});
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.produk ? 'Tambah produk' : 'Catat pengeluaran'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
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
                  labelText: widget.produk ? 'Harga' : 'Nominal',
                  prefixText: 'Rp ')),
        ]),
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
  late final jumlah =
      TextEditingController(text: '${widget.t.d['jumlah'] ?? 1}');
  late DateTime tgl = widget.t.waktu;

  void simpan() {
    final n = nama.text.trim();
    final v = int.tryParse(nilai.text) ?? 0;
    final j = int.tryParse(jumlah.text) ?? 0;
    if (n.isEmpty || v <= 0 || (widget.t.masuk && j <= 0)) return;

    // Tidak di-await agar tetap jalan saat offline.
    widget.t.ref.update({
      if (widget.t.masuk) ...{
        'produk': n,
        'harga': v,
        'jumlah': j,
        'total': v * j,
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
            if (widget.t.masuk) isian(jumlah, 'Jumlah'),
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
                  // Jam asli dipertahankan agar urutan tidak kacau.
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
