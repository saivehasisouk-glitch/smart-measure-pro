import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../models/app_models.dart';
import '../services/database_service.dart';

class PriceLibraryScreen extends StatefulWidget {
  const PriceLibraryScreen({super.key});

  @override
  State<PriceLibraryScreen> createState() => _PriceLibraryScreenState();
}

class _PriceLibraryScreenState extends State<PriceLibraryScreen> {
  List<MaterialTemplate> _templates = [];
  final _shopCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tpls = await DatabaseService.instance.getMaterialTemplates();
    final shop = await DatabaseService.instance.getShopProfile();
    if (mounted) {
      setState(() {
        _templates = tpls;
        _shopCtrl.text = shop.shopName;
        _phoneCtrl.text = shop.phone;
        _bankCtrl.text = shop.bankInfo;
      });
    }
  }

  Future<void> _saveShop() async {
    final old = await DatabaseService.instance.getShopProfile();
    await DatabaseService.instance.saveShopProfile(
      ShopProfile(
        shopName: _shopCtrl.text.trim(),
        ownerName: old.ownerName,
        phone: _phoneCtrl.text.trim(),
        address: old.address,
        taxId: old.taxId,
        bankInfo: _bankCtrl.text.trim(),
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('บันทึกข้อมูลร้านค้าเรียบร้อย')),
      );
    }
  }

  Future<void> _addTemplateDialog() async {
    final nameCtrl = TextEditingController();
    final unitCtrl = TextEditingController(text: 'กล่อง');
    final covCtrl = TextEditingController(text: '1.44');
    final matPriceCtrl = TextEditingController(text: '350');
    final laborCtrl = TextEditingController(text: '250');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('เพิ่มรายการราคาวัสดุใหม่'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'ชื่องาน / วัสดุ')),
              TextField(controller: unitCtrl, decoration: const InputDecoration(labelText: 'หน่วย (กล่อง/ถัง/แผ่น)')),
              TextField(controller: covCtrl, decoration: const InputDecoration(labelText: 'ปู/ทาได้กี่ ตร.ม. ต่อหน่วย')),
              TextField(controller: matPriceCtrl, decoration: const InputDecoration(labelText: 'ราคาวัสดุต่อหน่วย (บาท)')),
              TextField(controller: laborCtrl, decoration: const InputDecoration(labelText: 'ค่าแรงต่อ ตร.ม. (บาท)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('บันทึก')),
        ],
      ),
    );

    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      await DatabaseService.instance.upsertMaterialTemplate(
        MaterialTemplate(
          id: const Uuid().v4(),
          name: nameCtrl.text.trim(),
          category: 'กำหนดเอง',
          unitName: unitCtrl.text.trim(),
          coveragePerUnitSqm: double.tryParse(covCtrl.text) ?? 1.0,
          defaultWastePercent: 10.0,
          materialPricePerUnit: double.tryParse(matPriceCtrl.text) ?? 0.0,
          laborPricePerSqm: double.tryParse(laborCtrl.text) ?? 0.0,
        ),
      );
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('คลังราคาวัสดุ & ข้อมูลร้าน')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ข้อมูลร้านบนใบเสนอราคา',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 10),
                  TextField(controller: _shopCtrl, decoration: const InputDecoration(labelText: 'ชื่อร้าน / บริษัท')),
                  TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'เบอร์โทร')),
                  TextField(controller: _bankCtrl, decoration: const InputDecoration(labelText: 'เลขบัญชีรับเงิน')),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _saveShop, child: const Text('บันทึกข้อมูลร้าน')),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('คลังราคาวัสดุและค่าแรง',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              TextButton.icon(
                onPressed: _addTemplateDialog,
                icon: const Icon(Icons.add),
                label: const Text('เพิ่มรายการ'),
              ),
            ],
          ),
          ..._templates.map(
            (t) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(t.name),
                subtitle: Text(
                  'วัสดุ ฿${t.materialPricePerUnit.toStringAsFixed(0)}/${t.unitName} (${t.coveragePerUnitSqm} ตร.ม.) • ค่าแรง ฿${t.laborPricePerSqm.toStringAsFixed(0)}/ตร.ม.',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
