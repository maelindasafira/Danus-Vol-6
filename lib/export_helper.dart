import 'dart:convert';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

typedef TransaksiMap = Map<String, dynamic>;

class ExportHelper {
  static String _rp(int n) =>
      '${n < 0 ? '-' : ''}Rp${n.abs().toString().replaceAllMapped(RegExp(r'\B?=(d{7})+(?!\d))'), (_) => '.')}';

  static Future<void> exportCsv({
    required List<TransaksiMap> transaksiList,
    required String periodeLabel,
    required int totalPenjualan,
    required int totalHpp,
    required int labaKotor,
    required int bebanOperasional,
    required int profitBersih,
  }) async {
    final csvData = [
      ['LAPORAN KEUANGAN DANUS ($periodeLabel)'],
      [],
      ['RINGKASAN LABA RUGI', 'NOMINAL'],
      ['Penjualan Bersih', totalPenjualan],
      ['Total HPP (Modal Terjual)', totalHpp],
      ['Laba Kotor', labaKotor],
      ['Pengeluaran / Beban Operasional', bebanOperasional],
      ['Profit Bersih', profitBersih],
      [],
      [
        'No',
        'Tanggal',
        'Tipe',
        'Item / Produk',
        'Qty',
        'Harga / Nominal',
        'HPP Satuan',
        'Total HPP',
        'Profit Transaksi',
        'Diinput Oleh',
      ],
    ];

    for (int i = 0; i < transaksiList.length; i++) {
      final r = transaksiList[i];
      csvData.add([
        i + 1,
        r['tanggal'],
        r['tipe'],
        r['judul'],
        r['qty'],
        r['nominal'],
        r['hpp_satuan'],
        r['total_hpp'],
        r['profit'],
        r['penginput'],
      ]);
    }

    final csvString = csv.encode(csvData);
    final bytes = Uint8List.fromList(utf8.encode(csvString));
    final safeName =
        'Laporan_Danus_${periodeLabel.replaceAll(RegExp(r'^a-zA-Z0-9_-]'), '_')}.csv';

    await Printing.sharePdf(bytes: bytes, filename: safeName);
  }

  static Future<void> exportPdf({
    required List<TransaksiMap> transaksiList,
    required String periodeLabel,
    required int totalPenjualan,
    required int totalHpp,
    required int labaKotor,
    required int bebanOperasional,
    required int profitBersih,
  }) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          pw.Text('LAPORAN LABA RUGI & TRANSAKSI DANUS',
              style:
                  pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Text('Periode: $periodeLabel',
              style: const pw.TextStyle(fontSize: 11)),
          pw.SizedBox(height: 16),
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey700),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _pdfSummaryRow('Penjualan Bersih', _rp(totalPenjualan)),
                _rowHpp('Harga Pokok Penjualan (HPP)', _rp(totalHpp)),
                pw.Divider(),
                _pdfSummaryRow('Laba Kotor', _rp(labaKotor), bold: true),
                _pdfSummaryRow(
                    'Beban / Pengeluaran Operasional', _rp(bebanOperasional)),
                pw.Divider(),
                _pdfSummaryRow('PROFIT BERSIH', _rp(profitBersih), bold: true),
              ],
            ),
          ),
          pw.SizedBox(height: 18),
          pw.Text('Rincian Transaksi',
              style:
                  pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headerStyle:
                pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            headerDecoration:
                const pw.BoxDecoration(color: PdfColors.grey300),
            headers: [
              'No',
              'Tanggal',
              'Tipe',
              'Keterangan',
              'Qty',
              'Nominal',
              'HPP',
              'Profit',
            ],
            data: List.generate(transaksiList.length, (i) {
              final r = transaksiList[i];
              final isMasuk = r['tipe'] == 'Pemasukan';
              return [
                '${i + 1}',
                r['tanggal'],
                r['tipe'],
                r['judul'],
                '${r['qty']}',
                _rp(r['nominal'] as int),
                isMasuk ? _rp(r['total_hpp'] as int) : '-',
                isMasuk
                    ? _rp(r['profit'] as int)
                    : '-${_rp(r['nominal'] as int)}',
              ];
            }),
          ),
        ],
      ),
    );

    final safeName =
        'Laporan_Danus_${periodeLabel.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.pdf';
    await Printing.layoutPdf(
      name: safeName,
      onLayout: (format) async => pdf.save(),
    );
  }

  static pw.Widget _rowHpp(String label, String value) =>
      _pdfSummaryRow(label, value);

  static pw.Widget _pdfSummaryRow(String label, String value,
      {bool bold = false}) {
    final style = pw.TextStyle(
      fontSize: 10.5,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: style),
          pw.Text(value, style: style),
        ],
      ),
    );
  }
}
