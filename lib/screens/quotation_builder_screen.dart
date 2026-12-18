import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../models/app_models.dart';
import '../services/database_service.dart';
import 'pdf_preview_screen.dart';

class QuotationBuilderScreen extends StatefulWidget {
  final Project project;
  final List<BoqLineItem> boqItems;

  const QuotationBuilderScreen({
    super.key,
    required this.project,
    required this.boqItems,
  });

  @override
  State<QuotationBuilderScreen> createState() => _QuotationBuilderScreenState();
}

class _QuotationBuilderScreenState extends State<QuotationBuilderScreen> {
  late TextEditingController _custNameCtrl;
  late TextEditingController _custPhoneCtrl;
  late TextEditingController _custAddrCtrl;
  late TextEditingController _discountCtrl;
  late TextEditingController _termsCtrl;
  bool _includeVat = true;
  bool _includeDiagram = true;
  int _validityDays = 15;

  @override
  void initState() {
    super.initState();
    _custNameCtrl = TextEditingController(text: widget.project.customerName);
    _custPhoneCtrl = TextEditingController(text: widget.project.customerPhone);
    _custAddrCtrl = TextEditingController(text: widget.project.address);
    _discountCtrl = TextEditingController(text: '0');
    _termsCtrl = TextEditingController(
      text: 'มัดจำ 40% ก่อนเริ่มงาน และชำระส่วนที่เหลือ 60% เมื่อส่งมอบงาน',
    );
  }

  Future<void> _goToPreview() async {
    final shop = await DatabaseService.instance.getShopProfile();
    final measurements = await DatabaseService.instance.getMeasurements(widget.project.id);
    final now = DateTime.now();
    final quote = Quotation(
      id: const Uuid().v4(),
      projectId: widget.project.id,
      quoteNumber: 'QT-${DateFormat('yyyyMMdd-HHmm').format(now)}',
      customerName: _custNameCtrl.text.trim(),
      customerPhone: _custPhoneCtrl.text.trim(),
      customerAddress: _custAddrCtrl.text.trim(),
      discountAmount: double.tryParse(_discountCtrl.text) ?? 0.0,
      includeVat: _includeVat,
      validityDays: _validityDays,
      paymentTerms: _termsCtrl.text.trim(),
      includeDiagram: _includeDiagram,
      issuedDate: now,
    );

    final updatedProject = widget.project.copyWith(
      customerName: quote.customerName,
      customerPhone: quote.customerPhone,
      address: quote.customerAddress,
      status: ProjectStatus.quoted,
    );
    await DatabaseService.instance.upsertProject(updatedProject);

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PdfPreviewScreen(
          shop: shop,
          project: updatedProject,
          quotation: quote,
          measurements: measurements,
          boqItems: widget.boqItems,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ตั้งค่าใบเสนอราคา')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _custNameCtrl,
            decoration: const InputDecoration(labelText: 'ชื่อลูกค้า / บริษัท', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _custPhoneCtrl,
            decoration: const InputDecoration(labelText: 'เบอร์โทรลูกค้า', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _custAddrCtrl,
            decoration: const InputDecoration(labelText: 'ที่อยู่หน้างาน', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _discountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'ส่วนลดพิเศษ (บาท)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _termsCtrl,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'เงื่อนไขการชำระเงิน', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            title: const Text('คิดภาษีมูลค่าเพิ่ม (VAT 7%)'),
            value: _includeVat,
            onChanged: (v) => setState(() => _includeVat = v),
          ),
          SwitchListTile(
            title: const Text('แนบตารางสรุปค่าวัดหน้างานในเอกสาร'),
            value: _includeDiagram,
            onChanged: (v) => setState(() => _includeDiagram = v),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: _goToPreview,
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('ดูตัวอย่างใบเสนอราคา PDF'),
          ),
        ),
      ),
    );
  }
}
