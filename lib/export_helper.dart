import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'excel_mingguan.dart';

class ExportHelper {
  static String _rp(int n) =>
      '${n < 0 ? '-' : ''}Rp${n.abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')}';

  static String _namaFile(String periodeLabel, String ekstensi) =>
      'Laporan_Danus_${periodeLabel.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.$ekstensi';

  static Future<void> exportExcel({
    required List<Map<String, dynamic>> transaksiList,
    required String periodeLabel,
    required List<Map<String, dynamic>> lapakList,
  }) async {
    // sharePdf hanya meneruskan byte dan nama file, jadi bisa untuk .xlsx.
    await Printing.sharePdf(
      bytes: buatExcelMingguan(transaksiList, periodeLabel, lapakList),
      filename: _namaFile(periodeLabel, 'xlsx'),
    );
  }

  static Future<void> exportPdf({
    required List<Map<String, dynamic>> transaksiList,
    required String periodeLabel,
    required int totalPenjualan,
    required int totalHpp,
    required int labaKotor,
    required int bebanOperasional,
    required int profitBersih,
    required List<Map<String, dynamic>> lapakList,
  }) async {
    final pdf = pw.Document();
    final minggu = kelompokkanMingguan(transaksiList, lapakList);
    final tebal = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(28),
        maxPages: 500,
        build: (context) => [
          pw.Text('LAPORAN LABA RUGI & TRANSAKSI DANUS',
              style:
                  pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Text('Periode: $periodeLabel',
              style: const pw.TextStyle(fontSize: 11)),
          pw.SizedBox(height: 16),
          _baris('Penjualan Bersih', totalPenjualan),
          _baris('Harga Pokok Penjualan (HPP)', totalHpp),
          _baris('Laba Kotor', labaKotor, bold: true),
          _baris('Beban / Pengeluaran Operasional', bebanOperasional),
          pw.Divider(),
          _baris('PROFIT BERSIH', profitBersih, bold: true),
          for (final m in minggu) ...[
            pw.NewPage(),
            pw.Text('Minggu ${m.nomor} (${m.periode})',
                style:
                    pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            pw.TableHelper.fromTextArray(
              headerStyle: tebal,
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfColors.grey300),
              headers: [
                'No', 'Tanggal', 'Jam Input', 'Tipe', 'Keterangan',
                'Qty', 'Nominal', 'HPP', 'Profit', 'Oleh'
              ],
              data: [
                for (var i = 0; i < m.isi.length; i++)
                  [
                    '${i + 1}',
                    tanggalPendek(DateTime.parse(m.isi[i]['tanggal'])),
                    labelJamInput(m.isi[i]),
                    m.isi[i]['tipe'],
                    m.isi[i]['judul'],
                    '${m.isi[i]['qty']}',
                    _rp(m.isi[i]['nominal'] as int),
                    _rp(m.isi[i]['total_hpp'] as int),
                    _rp(m.isi[i]['profit'] as int),
                    '${m.isi[i]['penginput']}',
                  ],
              ],
            ),
            pw.SizedBox(height: 10),
            _baris('Penjualan', m.penjualan),
            _baris('HPP', m.hpp),
            _baris('Laba Kotor', m.labaKotor),
            _baris('Pengeluaran', m.pengeluaran),
            _baris('Profit Bersih Minggu ${m.nomor}', m.profitBersih,
                bold: true),
            if (m.lapak.isNotEmpty) ...[
              pw.SizedBox(height: 14),
              pw.Text('Rekap Lapak', style: tebal),
              pw.SizedBox(height: 6),
              pw.TableHelper.fromTextArray(
                headerStyle: tebal,
                cellStyle: const pw.TextStyle(fontSize: 8.5),
                headerDecoration:
                    const pw.BoxDecoration(color: PdfColors.grey300),
                headers: [
                  'Tanggal', 'PIC', 'Seharusnya', 'Diterima', 'Selisih',
                  'Status'
                ],
                data: [
                  for (final r in m.lapak)
                    [
                      tanggalPendek(DateTime.parse(r['tanggal'] as String)),
                      '${r['pic']}',
                      _rp(r['seharusnya'] as int),
                      _rp(r['diterima'] as int),
                      _rp(r['selisih'] as int),
                      '${r['status']}',
                    ],
                ],
              ),
            ],
          ],
        ],
      ),
    );

    await Printing.layoutPdf(
      name: _namaFile(periodeLabel, 'pdf'),
      onLayout: (format) async => pdf.save(),
    );
  }

  static pw.Widget _baris(String label, int nilai, {bool bold = false}) {
    final gaya = pw.TextStyle(
      fontSize: 10.5,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: gaya),
          pw.Text(_rp(nilai), style: gaya),
        ],
      ),
    );
  }
}
