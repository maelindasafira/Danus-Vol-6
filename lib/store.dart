import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'excel_mingguan.dart';
import 'main.dart';

typedef Doc = QueryDocumentSnapshot<Map<String, dynamic>>;

/// Id lapak yang sedang buka, null kalau tidak ada. Diisi oleh HomePage.
String? lapakAktif;

int _n(Object? v) => (v as num?)?.toInt() ?? 0;

TextField _isian(TextEditingController c, String label, {bool angka = true}) =>
    TextField(
      controller: c,
      keyboardType: angka ? TextInputType.number : TextInputType.text,
      inputFormatters: angka
          ? [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(9),
            ]
          : null,
      decoration: InputDecoration(labelText: label),
    );

void _pesan(BuildContext context, String teks) => ScaffoldMessenger.of(context)
    .showSnackBar(SnackBar(content: Text(teks)));

class LapakPage extends StatefulWidget {
  const LapakPage({super.key});
  @override
  State<LapakPage> createState() => _LapakPageState();
}

class _LapakPageState extends State<LapakPage> {
  final lapak =
      fs.collection('lapak').orderBy('waktu', descending: true).snapshots();
  final produk = fs.collection('produk').orderBy('nama_produk').snapshots();
  final jual = fs.collection('penjualan').snapshots();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Lapak')),
        body: StreamBuilder(
          stream: lapak,
          builder: (_, a) => StreamBuilder(
            stream: produk,
            builder: (_, b) => StreamBuilder(
              stream: jual,
              builder: (context, c) {
                final error = a.error ?? b.error ?? c.error;
                if (error != null) {
                  return Center(child: Text('Gagal memuat: $error'));
                }
                if (!a.hasData || !b.hasData || !c.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final semua = a.data!.docs;
                final buka =
                    semua.where((l) => l.data()['status'] == 'buka').toList();
                return ListView(padding: const EdgeInsets.all(16), children: [
                  if (buka.isEmpty)
                    FilledButton.icon(
                      icon: const Icon(Icons.storefront),
                      label: const Text('Buka lapak'),
                      onPressed: () => showDialog(
                          context: context,
                          builder: (_) => FormBuka(b.data!.docs)),
                    )
                  else
                    for (final l in buka) ..._sedangBuka(l, c.data!.docs),
                  const SizedBox(height: 24),
                  const Text('Riwayat lapak',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  for (final l in semua)
                    if (l.data()['status'] == 'tutup') _riwayat(l, c.data!.docs),
                ]);
              },
            ),
          ),
        ),
      );

  List<Widget> _sedangBuka(Doc l, List<Doc> penjualan) {
    final d = l.data();
    final barang = Map<String, dynamic>.from(d['barang'] as Map);
    final milik =
        penjualan.where((p) => p.data()['lapak_id'] == l.id).toList();
    int tercatat(String id) => milik
        .where((p) => p.data()['produk_id'] == id)
        .fold(0, (x, p) => x + _n(p.data()['jumlah']));
    return [
      Text('Sedang buka • PIC: ${d['pic']}',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
      const Text('Ketuk produk untuk mencatat penjualan.'),
      for (final e in barang.entries)
        Card(
          child: ListTile(
            title: Text('${e.value['nama']}'),
            subtitle: Text(
                '${rupiah(_n(e.value['harga']))} • terjual ${tercatat(e.key)} dari ${_n(e.value['bawa'])}'),
            trailing: const Icon(Icons.add_shopping_cart),
            onTap: () {
              final sisa = _n(e.value['bawa']) - tercatat(e.key);
              if (sisa <= 0) {
                _pesan(context, 'Stok bawaan sudah habis.');
                return;
              }
              showDialog(
                  context: context,
                  builder: (_) => FormCepat(
                      l.id, e.key, Map<String, dynamic>.from(e.value), sisa));
            },
          ),
        ),
      OutlinedButton(
        onPressed: () => showDialog(
            context: context, builder: (_) => FormTutup(l, milik)),
        child: const Text('Tutup lapak'),
      ),
    ];
  }

  Widget _riwayat(Doc l, List<Doc> penjualan) {
    final r = ringkasLapak(l.data());
    final selisih = r['selisih'] as int;
    final belum = r['belum_selesai'] as int;
    final milik =
        penjualan.where((p) => p.data()['lapak_id'] == l.id).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${tampil(r['tanggal'] as String)} • PIC ${r['pic']}',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(
              'Seharusnya ${rupiah(r['seharusnya'] as int)} • Diterima ${rupiah(r['diterima'] as int)}'),
          Text('Selisih ${rupiah(selisih)} • ${r['status']}',
              style: TextStyle(color: belum == 0 ? hijau : merah)),
          Wrap(spacing: 8, children: [
            if (belum != 0)
              TextButton(
                onPressed: () => showDialog(
                    context: context, builder: (_) => FormSusulan(l, belum)),
                child: Text(
                    belum < 0 ? 'Terima susulan' : 'Kembalikan kelebihan'),
              ),
            if (belum < 0)
              TextButton(
                onPressed: () => _catatRugi(l, -belum),
                child: const Text('Catat sebagai kerugian'),
              ),
            // Setelah dicatat rugi, hitungan dikunci agar laporan konsisten.
            if (_n(l.data()['kerugian']) == 0)
              TextButton(
                onPressed: () => showDialog(
                    context: context, builder: (_) => FormTutup(l, milik)),
                child: const Text('Koreksi hitungan'),
              ),
          ]),
        ]),
      ),
    );
  }

  Future<void> _catatRugi(Doc l, int jumlah) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Catat ${rupiah(jumlah)} sebagai kerugian?'),
        content: const Text('Masuk ke pengeluaran di laporan.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Catat')),
        ],
      ),
    );
    if (ok != true) return;
    simpanData('pengeluaran', {
      'nama_item': 'Selisih lapak ${tampil(l.data()['tanggal'] as String)}',
      'nominal': jumlah,
      'lapak_id': l.id,
    });
    l.reference.update({'kerugian': FieldValue.increment(jumlah)});
  }
}

class FormBuka extends StatefulWidget {
  final List<Doc> katalog;
  const FormBuka(this.katalog, {super.key});
  @override
  State<FormBuka> createState() => _FormBukaState();
}

class _FormBukaState extends State<FormBuka> {
  final pic = TextEditingController(text: aku.displayName);
  late final bawa = {for (final p in widget.katalog) p.id: TextEditingController()};

  void simpan() {
    final barang = <String, dynamic>{};
    for (final p in widget.katalog) {
      final q = int.tryParse(bawa[p.id]!.text) ?? 0;
      if (q <= 0) continue;
      if (q > _n(p.data()['stok'])) {
        _pesan(context, 'Stok ${p.data()['nama_produk']} tidak cukup.');
        return;
      }
      barang[p.id] = {
        'nama': p.data()['nama_produk'],
        'harga': _n(p.data()['harga']),
        'hpp': _n(p.data()['hpp']),
        'bawa': q,
      };
    }
    if (barang.isEmpty || pic.text.trim().isEmpty) {
      _pesan(context, 'Isi PIC dan minimal satu produk.');
      return;
    }
    simpanData('lapak', {
      'pic': pic.text.trim(),
      'status': 'buka',
      'barang': barang,
    });
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Buka lapak'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 6),
            _isian(pic, 'PIC', angka: false),
            for (final p in widget.katalog) ...[
              const SizedBox(height: 12),
              _isian(bawa[p.id]!,
                  '${p.data()['nama_produk']} dibawa (stok ${_n(p.data()['stok'])})'),
            ],
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal')),
          FilledButton(onPressed: simpan, child: const Text('Buka')),
        ],
      );
}

class FormCepat extends StatefulWidget {
  final String lapakId, produkId;
  final Map<String, dynamic> barang;
  final int maks;
  const FormCepat(this.lapakId, this.produkId, this.barang, this.maks,
      {super.key});
  @override
  State<FormCepat> createState() => _FormCepatState();
}

class _FormCepatState extends State<FormCepat> {
  int jumlah = 1;

  void simpan(String metode) {
    final harga = _n(widget.barang['harga']);
    final hpp = _n(widget.barang['hpp']);
    simpanData('penjualan', {
      'produk_id': widget.produkId,
      'produk': widget.barang['nama'],
      'harga': harga,
      'hpp': hpp,
      'jumlah': jumlah,
      'total': harga * jumlah,
      'profit': (harga - hpp) * jumlah,
      'metode': metode,
      'lapak_id': widget.lapakId,
    });
    fs
        .collection('produk')
        .doc(widget.produkId)
        .update({'stok': FieldValue.increment(-jumlah)}).catchError((_) {});
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('${widget.barang['nama']}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(
                onPressed:
                    jumlah > 1 ? () => setState(() => jumlah--) : null,
                icon: const Icon(Icons.remove_circle_outline)),
            Text('$jumlah', style: const TextStyle(fontSize: 28)),
            IconButton(
                onPressed: jumlah < widget.maks
                    ? () => setState(() => jumlah++)
                    : null,
                icon: const Icon(Icons.add_circle_outline)),
          ]),
          Text(rupiah(_n(widget.barang['harga']) * jumlah)),
        ]),
        actions: [
          FilledButton(
              onPressed: () => simpan('tunai'), child: const Text('Tunai')),
          FilledButton(
              onPressed: () => simpan('qris'), child: const Text('QRIS')),
        ],
      );
}

/// Dipakai untuk tutup lapak dan untuk koreksi hitungan setelah ditutup.
class FormTutup extends StatefulWidget {
  final Doc lapak;
  final List<Doc> penjualan;
  const FormTutup(this.lapak, this.penjualan, {super.key});
  @override
  State<FormTutup> createState() => _FormTutupState();
}

class _FormTutupState extends State<FormTutup> {
  late final d = widget.lapak.data();
  late final barang = Map<String, dynamic>.from(d['barang'] as Map);
  late final koreksi = d['status'] == 'tutup';
  late final sisa = {
    for (final e in barang.entries)
      e.key: TextEditingController(text: '${e.value['sisa'] ?? ''}')
  };
  late final tunai = TextEditingController(text: '${d['tunai'] ?? ''}');
  late final qris = TextEditingController(text: '${d['qris'] ?? ''}');
  final alasan = TextEditingController();

  // Id tetap supaya koreksi menimpa catatan lama, bukan menambah baru.
  String _idOtomatis(String produkId) => '${widget.lapak.id}_$produkId';

  Future<void> simpan() async {
    final uang = int.tryParse(tunai.text);
    final digital = int.tryParse(qris.text);
    if (uang == null || digital == null) {
      _pesan(context, 'Isi uang tunai dan QRIS (boleh 0).');
      return;
    }
    if (koreksi && alasan.text.trim().isEmpty) {
      _pesan(context, 'Isi alasan koreksi.');
      return;
    }
    final batch = fs.batch();
    final baru = <String, dynamic>{};
    final now = DateTime.now();
    for (final e in barang.entries) {
      final b = Map<String, dynamic>.from(e.value);
      final s = int.tryParse(sisa[e.key]!.text);
      if (s == null || s > _n(b['bawa'])) {
        _pesan(context, 'Sisa ${b['nama']} belum benar.');
        return;
      }
      final keluar = _n(b['bawa']) - s;
      final id = _idOtomatis(e.key);
      var tercatat = 0;
      var otomatisLama = 0;
      for (final p in widget.penjualan) {
        if (p.data()['produk_id'] != e.key) continue;
        if (p.id == id) {
          otomatisLama = _n(p.data()['jumlah']);
        } else {
          tercatat += _n(p.data()['jumlah']);
        }
      }
      final otomatis = keluar - tercatat;
      if (otomatis < 0) {
        _pesan(context,
            '${b['nama']}: tercatat terjual $tercatat, tapi yang keluar $keluar. Cek sisa atau catatannya.');
        return;
      }
      final ref = fs.collection('penjualan').doc(id);
      if (otomatis == 0) {
        if (otomatisLama > 0) batch.delete(ref);
      } else {
        final harga = _n(b['harga']);
        final hpp = _n(b['hpp']);
        batch.set(ref, {
          'produk_id': e.key,
          'produk': b['nama'],
          'harga': harga,
          'hpp': hpp,
          'jumlah': otomatis,
          'total': harga * otomatis,
          'profit': (harga - hpp) * otomatis,
          'metode': 'tidak tercatat',
          'lapak_id': widget.lapak.id,
          'nama': aku.displayName,
          'uid': aku.uid,
          'tanggal': d['tanggal'],
          'waktu': d['waktu'],
          'waktu_input': FieldValue.serverTimestamp(),
        });
      }
      if (otomatis != otomatisLama) {
        batch.update(fs.collection('produk').doc(e.key),
            {'stok': FieldValue.increment(otomatisLama - otomatis)});
      }
      b['sisa'] = s;
      baru[e.key] = b;
    }
    batch.update(widget.lapak.reference, {
      'barang': baru,
      'tunai': uang,
      'qris': digital,
      'status': 'tutup',
      if (koreksi)
        'koreksi': FieldValue.arrayUnion([
          {
            'oleh': aku.displayName,
            'alasan': alasan.text.trim(),
            'waktu': Timestamp.fromDate(now),
            'sebelum': {'barang': barang, 'tunai': d['tunai'], 'qris': d['qris']},
          }
        ]),
    });
    final messenger = ScaffoldMessenger.of(context);
    batch.commit().catchError((e) {
      messenger.showSnackBar(
          SnackBar(content: Text('Gagal menyimpan lapak: $e')));
    });
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(koreksi ? 'Koreksi hitungan' : 'Tutup lapak'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final e in barang.entries) ...[
              const SizedBox(height: 12),
              _isian(sisa[e.key]!,
                  'Sisa ${e.value['nama']} (bawa ${_n(e.value['bawa'])})'),
            ],
            const SizedBox(height: 12),
            _isian(tunai, 'Uang tunai dari jualan'),
            const SizedBox(height: 12),
            _isian(qris, 'QRIS masuk'),
            if (koreksi) ...[
              const SizedBox(height: 12),
              _isian(alasan, 'Alasan koreksi', angka: false),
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

class FormSusulan extends StatefulWidget {
  final Doc lapak;
  final int belum; // negatif = kurang, positif = lebih
  const FormSusulan(this.lapak, this.belum, {super.key});
  @override
  State<FormSusulan> createState() => _FormSusulanState();
}

class _FormSusulanState extends State<FormSusulan> {
  late final jumlah = TextEditingController(text: '${widget.belum.abs()}');
  final dari = TextEditingController();

  void simpan(String metode) {
    final j = int.tryParse(jumlah.text) ?? 0;
    if (j <= 0 || j > widget.belum.abs() || dari.text.trim().isEmpty) {
      _pesan(context, 'Cek jumlah dan nama.');
      return;
    }
    widget.lapak.reference.update({
      'susulan': FieldValue.arrayUnion([
        {
          'jumlah': widget.belum < 0 ? j : -j,
          'metode': metode,
          'nama': dari.text.trim(),
          'dicatat_oleh': aku.displayName,
          'waktu': Timestamp.now(),
        }
      ]),
    });
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(
            widget.belum < 0 ? 'Terima susulan' : 'Kembalikan kelebihan'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          _isian(jumlah, 'Jumlah'),
          const SizedBox(height: 12),
          _isian(dari, widget.belum < 0 ? 'Dari siapa' : 'Kepada siapa',
              angka: false),
        ]),
        actions: [
          FilledButton(
              onPressed: () => simpan('tunai'), child: const Text('Tunai')),
          FilledButton(
              onPressed: () => simpan('qris'), child: const Text('QRIS')),
        ],
      );
}
