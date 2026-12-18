import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:signature/signature.dart';
import '../models/app_models.dart';
import '../services/cad_export_service.dart';
import '../services/database_service.dart';
import '../services/pdf_quotation_service.dart';

class PdfPreviewScreen extends StatefulWidget {
  final ShopProfile shop;
  final Project project;
  final Quotation quotation;
  final List<MeasurementRecord> measurements;
  final List<BoqLineItem> boqItems;

  const PdfPreviewScreen({
    super.key,
    required this.shop,
    required this.project,
    required this.quotation,
    required this.measurements,
    required this.boqItems,
  });

  @override
  State<PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends State<PdfPreviewScreen> {
  Uint8List? _signaturePng;

  Future<void> _openSignaturePad() async {
    final sigCtrl = SignatureController(
      penStrokeWidth: 3,
      penColor: Colors.black,
      exportBackgroundColor: Colors.white,
    );

    final signed = await showModalBottomSheet<Uint8List>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('ให้ลูกค้าเซ็นอนุมัติใบเสนอราคา',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Container(
              height: 200,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey.shade400),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Signature(controller: sigCtrl, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(onPressed: sigCtrl.clear, child: const Text('ล้างลายเซ็น')),
                FilledButton(
                  onPressed: () async {
                    final bytes = await sigCtrl.toPngBytes();
                    if (ctx.mounted) Navigator.pop(ctx, bytes);
                  },
                  child: const Text('ยืนยันลายเซ็น'),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    sigCtrl.dispose();
    if (signed != null) {
      setState(() => _signaturePng = signed);
      await DatabaseService.instance.upsertProject(
        widget.project.copyWith(status: ProjectStatus.approved),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('บันทึกลายเซ็นอนุมัติเรียบร้อยแล้ว')),
        );
      }
    }
  }

  Future<void> _exportCsv() async {
    final file = await CadExportService.exportBoqToCsv(widget.project, widget.boqItems);
    await Share.shareXFiles([XFile(file.path)], text: 'ตาราง BOQ (.CSV) — ${widget.project.name}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ใบเสนอราคา PDF'),
        actions: [
          IconButton(
            tooltip: 'Export BOQ (.CSV)',
            onPressed: _exportCsv,
            icon: const Icon(Icons.table_chart_outlined),
          ),
          IconButton(
            tooltip: 'ให้ลูกค้าเซ็นอนุมัติ',
            onPressed: _openSignaturePad,
            icon: const Icon(Icons.draw_outlined),
          ),
        ],
      ),
      body: PdfPreview(
        key: ValueKey(_signaturePng?.length ?? 0),
        canChangeOrientation: false,
        canChangePageFormat: false,
        pdfFileName: '${widget.quotation.quoteNumber}.pdf',
        build: (_) => PdfQuotationService.buildQuotationPdf(
          shop: widget.shop,
          project: widget.project,
          quotation: widget.quotation,
          measurements: widget.measurements,
          boqItems: widget.boqItems,
          customerSignaturePng: _signaturePng,
        ),
      ),
    );
  }
}
