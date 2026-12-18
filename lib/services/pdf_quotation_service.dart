import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/app_models.dart';
import 'boq_calculator_service.dart';

class PdfQuotationService {
  static Future<Uint8List> buildQuotationPdf({
    required ShopProfile shop,
    required Project project,
    required Quotation quotation,
    required List<MeasurementRecord> measurements,
    required List<BoqLineItem> boqItems,
    Uint8List? customerSignaturePng,
  }) async {
    final doc = pw.Document();

    pw.Font? regularFont;
    pw.Font? boldFont;
    try {
      final regData = await rootBundle.load('assets/fonts/Sarabun-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Sarabun-Bold.ttf');
      regularFont = pw.Font.ttf(regData);
      boldFont = pw.Font.ttf(boldData);
    } catch (_) {
      // Fallback to built-in Helvetica if Thai TTF assets have not been added yet.
      regularFont = pw.Font.helvetica();
      boldFont = pw.Font.helveticaBold();
    }

    final theme = pw.ThemeData.withFont(base: regularFont, bold: boldFont);
    final summary = BoqCalculatorService.summarize(
      items: boqItems,
      discount: quotation.discountAmount,
      includeVat: quotation.includeVat,
    );
    final fmt = NumberFormat('#,##0.00');
    final dateStr = DateFormat('dd/MM/yyyy').format(quotation.issuedDate);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        theme: theme,
        build: (context) => [
          // Header
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    shop.shopName,
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.blue900,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(shop.address, style: const pw.TextStyle(fontSize: 10)),
                  pw.Text('Tel: ${shop.phone}', style: const pw.TextStyle(fontSize: 10)),
                  if (shop.taxId.isNotEmpty)
                    pw.Text('Tax ID: ${shop.taxId}', style: const pw.TextStyle(fontSize: 10)),
                ],
              ),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: PdfColors.blue50,
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'QUOTATION / ใบเสนอราคา',
                      style: pw.TextStyle(
                        fontSize: 14,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.blue900,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text('No: ${quotation.quoteNumber}', style: const pw.TextStyle(fontSize: 10)),
                    pw.Text('Date: $dateStr', style: const pw.TextStyle(fontSize: 10)),
                    pw.Text('Valid: ${quotation.validityDays} days', style: const pw.TextStyle(fontSize: 10)),
                  ],
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Divider(color: PdfColors.grey300),
          pw.SizedBox(height: 8),

          // Customer Info
          pw.Text(
            'Project: ${project.name}',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text('Customer: ${quotation.customerName}  |  Tel: ${quotation.customerPhone}',
              style: const pw.TextStyle(fontSize: 10)),
          if (quotation.customerAddress.isNotEmpty)
            pw.Text('Site Address: ${quotation.customerAddress}',
                style: const pw.TextStyle(fontSize: 10)),
          pw.SizedBox(height: 14),

          // Measurement Summary
          if (quotation.includeDiagram && measurements.isNotEmpty) ...[
            pw.Text(
              'Site Measurement Summary',
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 9,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey700),
              cellStyle: const pw.TextStyle(fontSize: 9),
              headers: ['Zone / Room', 'Total Length (m)', 'Gross Area (sqm)', 'Deduction (sqm)', 'Net Area (sqm)'],
              data: measurements
                  .map((m) => [
                        m.roomName,
                        m.totalLengthMeters.toStringAsFixed(2),
                        m.grossAreaSqm.toStringAsFixed(2),
                        m.deductionAreaSqm.toStringAsFixed(2),
                        m.netAreaSqm.toStringAsFixed(2),
                      ])
                  .toList(),
            ),
            pw.SizedBox(height: 14),
          ],

          // BOQ Table
          pw.Text(
            'Bill of Quantities (BOQ)',
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.blue900),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerRight,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
            },
            headers: ['Description', 'Area (sqm)', 'Qty', 'Material (THB)', 'Labor (THB)', 'Total (THB)'],
            data: boqItems
                .map((b) => [
                      '${b.title} (+${b.wastePercent.toStringAsFixed(0)}%)',
                      b.areaSqm.toStringAsFixed(2),
                      '${b.requiredUnits} ${b.unitName}',
                      fmt.format(b.materialTotal),
                      fmt.format(b.laborTotal),
                      fmt.format(b.lineTotal),
                    ])
                .toList(),
          ),
          pw.SizedBox(height: 14),

          // Totals
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Container(
              width: 220,
              child: pw.Column(
                children: [
                  _totalRow('Subtotal', fmt.format(summary.subtotal)),
                  if (summary.discount > 0)
                    _totalRow('Discount', '-${fmt.format(summary.discount)}'),
                  if (quotation.includeVat)
                    _totalRow('VAT 7%', fmt.format(summary.vatAmount)),
                  pw.Divider(),
                  _totalRow('Grand Total (THB)', fmt.format(summary.grandTotal), bold: true),
                ],
              ),
            ),
          ),
          pw.SizedBox(height: 18),

          // Payment Terms & Bank Info
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey300),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Payment Terms:', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                pw.Text(quotation.paymentTerms, style: const pw.TextStyle(fontSize: 9)),
                pw.SizedBox(height: 4),
                pw.Text('Bank Account: ${shop.bankInfo}', style: const pw.TextStyle(fontSize: 9)),
              ],
            ),
          ),
          pw.SizedBox(height: 24),

          // Signature Area
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                children: [
                  pw.SizedBox(height: 44),
                  pw.Container(width: 160, height: 1, color: PdfColors.grey600),
                  pw.SizedBox(height: 4),
                  pw.Text(shop.ownerName, style: const pw.TextStyle(fontSize: 9)),
                  pw.Text('Authorized Signature', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
                ],
              ),
              pw.Column(
                children: [
                  if (customerSignaturePng != null)
                    pw.Image(pw.MemoryImage(customerSignaturePng), width: 140, height: 44)
                  else
                    pw.SizedBox(height: 44),
                  pw.Container(width: 160, height: 1, color: PdfColors.grey600),
                  pw.SizedBox(height: 4),
                  pw.Text(quotation.customerName, style: const pw.TextStyle(fontSize: 9)),
                  pw.Text('Customer Approval', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
                ],
              ),
            ],
          ),
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _totalRow(String label, String value, {bool bold = false}) {
    final style = pw.TextStyle(
      fontSize: bold ? 11 : 10,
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
