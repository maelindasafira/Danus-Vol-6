// Pembuat file Excel (.xlsx) mingguan. Dart murni, tanpa package tambahan.
import 'dart:convert';
import 'dart:typed_data';

const _bulan = [
  'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
  'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'
];

String tanggalPendek(DateTime d) => '${d.day} ${_bulan[d.month - 1]} ${d.year}';

String _dua(int n) => n.toString().padLeft(2, '0');

/// Jam saja kalau diinput di hari yang sama, tanggal + jam kalau susulan.
/// Tanda (HP) berarti belum ada jam server.
String labelJamInput(Map<String, dynamic> r) {
  final w = r['waktu_input'] as DateTime?;
  if (w == null) return '-';
  final hari = '${w.year}-${_dua(w.month)}-${_dua(w.day)}';
  final jam = '${_dua(w.hour)}:${_dua(w.minute)}';
  final teks = hari == r['tanggal'] ? jam : '${_dua(w.day)}/${_dua(w.month)} $jam';
  return r['jam_server'] == true ? teks : '$teks (HP)';
}

/// Ringkasan satu lapak yang sudah ditutup, dari dokumen Firestore-nya.
Map<String, dynamic> ringkasLapak(Map<String, dynamic> d) {
  int n(Object? v) => (v as num?)?.toInt() ?? 0;
  final seharusnya = (d['barang'] as Map).values.fold<int>(
      0, (a, b) => a + (n(b['bawa']) - n(b['sisa'])) * n(b['harga']));
  final susulan = (d['susulan'] as List?) ?? const [];
  final diterima = n(d['tunai']) +
      n(d['qris']) +
      susulan.fold<int>(0, (a, s) => a + n(s['jumlah']));
  final selisih = diterima - seharusnya;
  final rugi = n(d['kerugian']);
  final belum = selisih < 0 ? (selisih + rugi > 0 ? 0 : selisih + rugi) : selisih;
  var status = 'Cocok';
  if (belum != 0) {
    status = 'Belum selesai';
  } else if (rugi > 0) {
    status = 'Dicatat rugi';
  } else if (susulan.isNotEmpty) {
    status = 'Lunas (susulan)';
  }
  if (((d['koreksi'] as List?) ?? const []).isNotEmpty) status += ', dikoreksi';
  return {
    'tanggal': d['tanggal'],
    'pic': d['pic'],
    'seharusnya': seharusnya,
    'diterima': diterima,
    'selisih': selisih,
    'belum_selesai': belum,
    'status': status,
  };
}

class Minggu {
  final int nomor;
  final DateTime senin;
  final List<Map<String, dynamic>> isi;
  final List<Map<String, dynamic>> lapak;
  Minggu(this.nomor, this.senin, this.isi, this.lapak);

  int get selisihBelum =>
      lapak.fold(0, (a, r) => a + (r['belum_selesai'] as int));

  String get periode =>
      '${tanggalPendek(senin)} - ${tanggalPendek(senin.add(const Duration(days: 6)))}';

  int _total(String tipe, String kolom) => isi
      .where((r) => r['tipe'] == tipe)
      .fold(0, (a, r) => a + (r[kolom] as int));

  int get penjualan => _total('Pemasukan', 'nominal');
  int get hpp => _total('Pemasukan', 'total_hpp');
  int get labaKotor => penjualan - hpp;
  int get pengeluaran => _total('Pengeluaran', 'nominal');
  int get profitBersih => labaKotor - pengeluaran;
}

/// Kelompokkan per minggu (Senin-Minggu). Minggu tanpa transaksi dilewati.
List<Minggu> kelompokkanMingguan(List<Map<String, dynamic>> data,
    [List<Map<String, dynamic>> lapak = const []]) {
  final urut = [...data]..sort((a, b) {
      final t = (a['tanggal'] as String).compareTo(b['tanggal'] as String);
      if (t != 0) return t;
      final x = a['waktu_input'] as DateTime?;
      final y = b['waktu_input'] as DateTime?;
      return (x == null || y == null) ? 0 : x.compareTo(y);
    });
  DateTime seninDari(Map<String, dynamic> r) {
    final p = DateTime.parse(r['tanggal'] as String);
    final d = DateTime.utc(p.year, p.month, p.day);
    return d.subtract(Duration(days: d.weekday - 1));
  }

  final urutLapak = [...lapak]..sort(
      (a, b) => (a['tanggal'] as String).compareTo(b['tanggal'] as String));
  final semuaSenin = {...urut.map(seninDari), ...urutLapak.map(seninDari)}
      .toList()
    ..sort();
  var n = 0;
  return [
    for (final s in semuaSenin)
      Minggu(
          ++n,
          s,
          urut.where((r) => seninDari(r) == s).toList(),
          urutLapak.where((r) => seninDari(r) == s).toList())
  ];
}

// Nomor gaya sel, sesuai urutan di _styles.
const _judul = 1, _header = 2, _teks = 3, _angka = 4, _rp = 5, _tgl = 6;
const _labelTotal = 7, _rpTotal = 8;

const _styles = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="2"><numFmt numFmtId="164" formatCode="&quot;Rp&quot;#,##0;-&quot;Rp&quot;#,##0"/><numFmt numFmtId="165" formatCode="dd/mm/yyyy"/></numFmts>
<fonts count="4"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="14"/><color rgb="FF1F5C45"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>
<fills count="4"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF1F5C45"/></patternFill></fill><fill><patternFill patternType="solid"><fgColor rgb="FFFFF2CC"/></patternFill></fill></fills>
<borders count="2"><border/><border><left style="thin"/><right style="thin"/><top style="thin"/><bottom style="thin"/></border></borders>
<cellStyleXfs count="1"><xf/></cellStyleXfs>
<cellXfs count="9">
<xf/>
<xf fontId="1" applyFont="1"/>
<xf fontId="2" fillId="2" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
<xf borderId="1" applyBorder="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>
<xf numFmtId="1" borderId="1" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="top"/></xf>
<xf numFmtId="164" borderId="1" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment vertical="top"/></xf>
<xf numFmtId="165" borderId="1" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="top"/></xf>
<xf fontId="3" fillId="3" borderId="1" applyFont="1" applyFill="1" applyBorder="1"/>
<xf numFmtId="164" fontId="3" fillId="3" borderId="1" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1"/>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>''';

String _esc(String s) => s
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _kolom(int i) => String.fromCharCode(65 + i);

class _Sheet {
  final String nama;
  final List<int> lebar;
  final _baris = <int, List<String>>{};
  final gabung = <String>[];
  int? barisBeku;
  _Sheet(this.nama, this.lebar);

  void _sel(int r, int c, String atribut, String isi) => _baris
      .putIfAbsent(r, () => [])
      .add('<c r="${_kolom(c)}$r" $atribut>$isi</c>');

  void teks(int r, int c, String v, int s) => _sel(
      r, c, 's="$s" t="inlineStr"', '<is><t xml:space="preserve">${_esc(v)}</t></is>');

  void angka(int r, int c, num v, int s) => _sel(r, c, 's="$s"', '<v>$v</v>');

  void rumus(int r, int c, String f, num hasil, int s) =>
      _sel(r, c, 's="$s"', '<f>${_esc(f)}</f><v>$hasil</v>');

  String xml() {
    final b = StringBuffer(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>'
        '<sheetViews><sheetView workbookViewId="0">');
    if (barisBeku != null) {
      b.write('<pane ySplit="$barisBeku" topLeftCell="A${barisBeku! + 1}" '
          'activePane="bottomLeft" state="frozen"/>');
    }
    b.write('</sheetView></sheetViews><cols>');
    for (var i = 0; i < lebar.length; i++) {
      b.write('<col min="${i + 1}" max="${i + 1}" width="${lebar[i]}" customWidth="1"/>');
    }
    b.write('</cols><sheetData>');
    for (final r in _baris.keys.toList()..sort()) {
      b.write('<row r="$r">${_baris[r]!.join()}</row>');
    }
    b.write('</sheetData>');
    if (gabung.isNotEmpty) {
      b.write('<mergeCells count="${gabung.length}">'
          '${gabung.map((g) => '<mergeCell ref="$g"/>').join()}</mergeCells>');
    }
    b.write('<pageMargins left="0.4" right="0.4" top="0.5" bottom="0.5" header="0.2" footer="0.2"/>'
        '<pageSetup paperSize="9" orientation="landscape" fitToHeight="0"/></worksheet>');
    return b.toString();
  }
}

// Tanggal Excel = jumlah hari sejak 30 Des 1899.
int _serial(String tanggal) {
  final p = DateTime.parse(tanggal);
  return DateTime.utc(p.year, p.month, p.day)
      .difference(DateTime.utc(1899, 12, 30))
      .inDays;
}

_Sheet _sheetMinggu(Minggu m) {
  final s = _Sheet('Minggu ${m.nomor}', [5, 13, 16, 13, 32, 6, 15, 14, 14, 15, 18]);
  s.teks(1, 0, 'MINGGU ${m.nomor} (${m.periode})', _judul);
  s.gabung.add('A1:K1');
  const kepala = [
    'No', 'Tanggal', 'Jam Input', 'Tipe', 'Keterangan', 'Qty',
    'Nominal', 'HPP Satuan', 'Total HPP', 'Profit', 'Diinput Oleh'
  ];
  for (var c = 0; c < kepala.length; c++) {
    s.teks(3, c, kepala[c], _header);
  }
  s.barisBeku = 3;

  for (var i = 0; i < m.isi.length; i++) {
    final r = m.isi[i];
    final b = 4 + i;
    s.angka(b, 0, i + 1, _angka);
    s.angka(b, 1, _serial(r['tanggal'] as String), _tgl);
    s.teks(b, 2, labelJamInput(r), _teks);
    s.teks(b, 3, '${r['tipe']}', _teks);
    s.teks(b, 4, '${r['judul']}', _teks);
    s.angka(b, 5, r['qty'] as int, _angka);
    s.angka(b, 6, r['nominal'] as int, _rp);
    s.angka(b, 7, r['hpp_satuan'] as int, _rp);
    s.angka(b, 8, r['total_hpp'] as int, _rp);
    s.angka(b, 9, r['profit'] as int, _rp);
    s.teks(b, 10, '${r['penginput']}', _teks);
  }

  // Minimal satu baris data supaya rentang rumus tetap sah.
  final akhir = 3 + (m.isi.isEmpty ? 1 : m.isi.length);
  final a = akhir + 2; // baris pertama subtotal
  String jika(String tipe) =>
      'SUMIF(D4:D$akhir,"$tipe",G4:G$akhir)';
  final total = [
    ('Penjualan', jika('Pemasukan'), m.penjualan),
    ('HPP (modal terjual)', 'SUM(I4:I$akhir)', m.hpp),
    ('Laba Kotor', 'G$a-G${a + 1}', m.labaKotor),
    ('Pengeluaran', jika('Pengeluaran'), m.pengeluaran),
    ('Profit Bersih', 'G${a + 2}-G${a + 3}', m.profitBersih),
  ];
  for (var i = 0; i < total.length; i++) {
    final (label, f, hasil) = total[i];
    s.teks(a + i, 4, label, _labelTotal);
    s.teks(a + i, 5, '', _labelTotal);
    s.gabung.add('E${a + i}:F${a + i}');
    s.rumus(a + i, 6, f, hasil, _rpTotal);
  }

  if (m.lapak.isNotEmpty) {
    final j = a + total.length + 1;
    s.teks(j, 1, 'REKAP LAPAK', _judul);
    void baris(int b, List<String> teks, int gaya) {
      for (var c = 0; c < 3; c++) {
        s.teks(b, [1, 2, 3][c], teks[c], gaya);
      }
      s.teks(b, 4, '', gaya);
      s.teks(b, 5, '', gaya);
      s.gabung.add('D$b:F$b');
    }

    baris(j + 1, ['Tanggal', 'PIC', 'Status'], _header);
    s.teks(j + 1, 6, 'Seharusnya', _header);
    s.teks(j + 1, 7, 'Diterima', _header);
    s.teks(j + 1, 8, 'Selisih', _header);
    for (var i = 0; i < m.lapak.length; i++) {
      final r = m.lapak[i];
      final b = j + 2 + i;
      baris(b, ['${r['tanggal']}', '${r['pic']}', '${r['status']}'], _teks);
      s.angka(b, 6, r['seharusnya'] as int, _rp);
      s.angka(b, 7, r['diterima'] as int, _rp);
      s.rumus(b, 8, 'H$b-G$b', r['selisih'] as int, _rp);
    }
  }
  return s;
}

_Sheet _sheetRingkasan(List<Minggu> minggu, String periodeLabel) {
  final s = _Sheet('Ringkasan', [13, 28, 17, 17, 17, 17, 17, 22]);
  s.teks(1, 0, 'LAPORAN KEUANGAN DANUS ($periodeLabel)', _judul);
  s.gabung.add('A1:H1');
  const kepala = [
    'Minggu', 'Periode', 'Penjualan', 'HPP', 'Laba Kotor',
    'Pengeluaran', 'Profit Bersih', 'Selisih Belum Selesai'
  ];
  for (var c = 0; c < kepala.length; c++) {
    s.teks(3, c, kepala[c], _header);
  }
  s.barisBeku = 3;

  for (var i = 0; i < minggu.length; i++) {
    final m = minggu[i];
    final b = 4 + i;
    // baris subtotal di sheet minggu
    final a = 5 + (m.isi.isEmpty ? 1 : m.isi.length);
    s.teks(b, 0, 'Minggu ${m.nomor}', _teks);
    s.teks(b, 1, m.periode, _teks);
    final nilai = [m.penjualan, m.hpp, m.labaKotor, m.pengeluaran, m.profitBersih];
    for (var k = 0; k < 5; k++) {
      s.rumus(b, 2 + k, "'Minggu ${m.nomor}'!G${a + k}", nilai[k], _rp);
    }
    s.angka(b, 7, m.selisihBelum, _rp);
  }

  if (minggu.isEmpty) {
    s.teks(4, 0, 'Tidak ada transaksi.', 0);
    return s;
  }
  final akhir = 3 + minggu.length;
  final t = akhir + 1;
  s.teks(t, 0, 'TOTAL', _labelTotal);
  s.teks(t, 1, '', _labelTotal);
  final jumlah = [
    minggu.fold(0, (x, m) => x + m.penjualan),
    minggu.fold(0, (x, m) => x + m.hpp),
    minggu.fold(0, (x, m) => x + m.labaKotor),
    minggu.fold(0, (x, m) => x + m.pengeluaran),
    minggu.fold(0, (x, m) => x + m.profitBersih),
  ];
  for (var k = 0; k < 5; k++) {
    final h = _kolom(2 + k);
    s.rumus(t, 2 + k, 'SUM(${h}4:$h$akhir)', jumlah[k], _rpTotal);
  }
  s.rumus(t, 7, 'SUM(H4:H$akhir)',
      minggu.fold(0, (x, m) => x + m.selisihBelum), _rpTotal);
  return s;
}

Uint8List buatExcelMingguan(
    List<Map<String, dynamic>> data, String periodeLabel,
    [List<Map<String, dynamic>> lapak = const []]) {
  final minggu = kelompokkanMingguan(data, lapak);
  final sheets = [
    _sheetRingkasan(minggu, periodeLabel),
    for (final m in minggu) _sheetMinggu(m),
  ];
  const kepala = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const paket = 'http://schemas.openxmlformats.org/package/2006';
  const tipe = 'application/vnd.openxmlformats-officedocument.spreadsheetml';

  final file = <String, String>{
    '[Content_Types].xml': '$kepala<Types xmlns="$paket/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$tipe.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="$tipe.styles+xml"/>'
        '${[for (var i = 1; i <= sheets.length; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="$tipe.worksheet+xml"/>'].join()}'
        '</Types>',
    '_rels/.rels': '$kepala<Relationships xmlns="$paket/relationships">'
        '<Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/workbook.xml': '$kepala<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="$rel"><sheets>'
        '${[for (var i = 0; i < sheets.length; i++) '<sheet name="${sheets[i].nama}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
        '</sheets><calcPr fullCalcOnLoad="1"/></workbook>',
    'xl/_rels/workbook.xml.rels': '$kepala<Relationships xmlns="$paket/relationships">'
        '${[for (var i = 1; i <= sheets.length; i++) '<Relationship Id="rId$i" Type="$rel/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
        '<Relationship Id="rId${sheets.length + 1}" Type="$rel/styles" Target="styles.xml"/>'
        '</Relationships>',
    'xl/styles.xml': _styles,
    for (var i = 0; i < sheets.length; i++)
      'xl/worksheets/sheet${i + 1}.xml': sheets[i].xml(),
  };
  return _zip(file);
}

// ZIP tanpa kompresi (.xlsx adalah file ZIP).
int _crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (c >>> 1) ^ 0xEDB88320 : c >>> 1;
    }
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

List<int> _le(int v, int n) => [for (var i = 0; i < n; i++) (v >> (8 * i)) & 0xFF];

Uint8List _zip(Map<String, String> file) {
  final isi = <int>[], daftar = <int>[];
  for (final e in file.entries) {
    final nama = utf8.encode(e.key);
    final data = utf8.encode(e.value);
    final posisi = isi.length;
    final info = [
      ..._le(20, 2), ..._le(0x0800, 2), ..._le(0, 2), // versi, UTF-8, tanpa kompresi
      ..._le(0, 2), ..._le(0x21, 2), // jam, tanggal
      ..._le(_crc32(data), 4), ..._le(data.length, 4), ..._le(data.length, 4),
      ..._le(nama.length, 2), ..._le(0, 2),
    ];
    isi..addAll(_le(0x04034b50, 4))..addAll(info)..addAll(nama)..addAll(data);
    daftar
      ..addAll(_le(0x02014b50, 4))
      ..addAll(_le(20, 2))
      ..addAll(info)
      ..addAll(List.filled(10, 0))
      ..addAll(_le(posisi, 4))
      ..addAll(nama);
  }
  return Uint8List.fromList([
    ...isi,
    ...daftar,
    ..._le(0x06054b50, 4), ..._le(0, 4),
    ..._le(file.length, 2), ..._le(file.length, 2),
    ..._le(daftar.length, 4), ..._le(isi.length, 4), ..._le(0, 2),
  ]);
}
